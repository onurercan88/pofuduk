import Foundation

/// The plain Turkish report, in sections that can be shown or spoken one by one.
public struct LongRangeSummary: Equatable, Sendable {
    public struct Section: Equatable, Sendable, Identifiable {
        public enum Kind: String, Sendable, CaseIterable {
            case overview, firstDays, midRange, longRange, wind, atmosphere, advice, reliability, sources
        }

        public var kind: Kind
        public var title: String
        public var sentences: [String]
        public var id: String { kind.rawValue }
        public var text: String { sentences.joined(separator: " ") }
    }

    public var sections: [Section]
    public func section(_ kind: Section.Kind) -> Section? { sections.first { $0.kind == kind } }
}

/// Turns the structured interpretation and confidence results into everyday Turkish. Deterministic:
/// it adds no value, no warning and no comparison that the data doesn't contain.
public struct LongRangeWeatherSummaryEngine: Sendable {
    public var interpreter: MeteorologicalInterpretationEngine
    public var confidenceEngine: ForecastConfidenceEngine
    private let clothing = ClothingRecommendationEngine()
    private static let turkish = Locale(identifier: "tr_TR")

    public init(interpreter: MeteorologicalInterpretationEngine = .init(),
                confidenceEngine: ForecastConfidenceEngine = .init()) {
        self.interpreter = interpreter
        self.confidenceEngine = confidenceEngine
    }

    /// `warningSource`: whose official warnings the sources point to.
    public func summarize(_ report: EnsembleReport, placeName: String,
                          warningSource: OfficialWarningSource = .mgm) -> LongRangeSummary {
        let meaning = interpreter.interpret(report)
        let confidence = confidenceEngine.assess(report)
        let zone = report.timeZone
        var sections: [LongRangeSummary.Section] = []
        func add(_ kind: LongRangeSummary.Section.Kind, _ title: String, _ sentences: [String]) {
            if !sentences.isEmpty { sections.append(.init(kind: kind, title: title, sentences: sentences)) }
        }

        if meaning.hasData {
            add(.overview, "Genel hava görünümü", overview(report, meaning, placeName, zone))
            add(.firstDays, "İlk üç gün",
                (meaning.period(.detailed)?.days ?? []).flatMap { detail($0, zone) })
            add(.midRange, "4–7. gün", meaning.period(.midRange).map { midRange($0, confidence, zone) } ?? [])
            add(.longRange, "Uzun Vadeli Hava Eğilimi",
                meaning.period(.longRange).map { longRange($0, confidence, zone) } ?? [])
            add(.wind, "Rüzgâr", wind(meaning, zone))
            add(.atmosphere, "Önemli atmosferik değişimler", atmosphere(meaning, zone))
            add(.advice, "Öneriler", advice(meaning, zone))
        } else {
            add(.overview, "Genel hava görünümü",
                ["\(placeName) için güvenilir bir değerlendirme yapacak kadar veri yok."])
        }
        add(.reliability, "Tahmin güvenilirliği", reliability(report, meaning, confidence))
        add(.sources, "Veri kaynağı", sources(report, warningSource))
        return LongRangeSummary(sections: sections)
    }

    // MARK: - Sections

    private func overview(_ report: EnsembleReport, _ meaning: MeteorologicalInterpretation,
                          _ placeName: String, _ zone: TimeZone) -> [String] {
        var lines = ["\(placeName) için önümüzdeki \(meaning.days.count) günü inceledim."]
        if report.isStale || report.isCachedFallback { lines.append("Dikkat: bu rapor güncel olmayan veriye dayanıyor.") }

        let highs = meaning.days.filter { !$0.isPartial }.compactMap(\.high)
        if let low = highs.min(), let high = highs.max() {
            let start = meaning.startHigh.map(number) ?? "", end = meaning.endHigh.map(number) ?? ""
            switch meaning.temperatureTrend {
            case .rising:
                lines.append("Sıcaklıklar yükselme eğiliminde: gündüz en yüksek değer \(start) dereceden \(end) dereceye doğru çıkıyor.")
            case .falling:
                lines.append("Sıcaklıklar düşme eğiliminde: gündüz en yüksek değer \(start) dereceden \(end) dereceye doğru iniyor.")
            case .variable:
                lines.append("Sıcaklıklar dalgalı: gündüz en yüksek değer \(degrees(low, high)) değişiyor.")
            case .steady:
                lines.append("Gündüz sıcaklığı genel olarak \(degrees(low, high)); belirgin bir değişim görünmüyor.")
            case .unknown:
                lines.append("Gündüz sıcaklığı \(degrees(low, high)).")
            }
        } else {
            lines.append("Sıcaklık verisi yetersiz.")
        }
        for change in meaning.sharpChanges.prefix(2) {
            let when = capitalized(dayList([(change.toDayNumber, change.to)], zone))
            lines.append("\(when) sıcaklık bir önceki güne göre yaklaşık \(Int(abs(change.degrees).rounded())) derece \(change.degrees < 0 ? "düşüyor" : "yükseliyor").")
        }

        let week = meaning.days.filter { $0.dayNumber <= ForecastPeriod.midRange.dayNumbers.upperBound }
        let known = week.filter { $0.rain != .unknown }
        let likely = known.filter { $0.rain == .likely }
        if known.isEmpty {
            lines.append("Yağış verisi yetersiz.")
        } else if !likely.isEmpty {
            if likely.count >= 4 && likely.count * 10 >= known.count * 7 {
                lines.append("İlk bir haftada günlerin çoğunda yağış sinyali var.")
            } else {
                lines.append("Yağış sinyalinin güçlü olduğu günler: \(join(likely.map { name($0.dayNumber, $0.date, zone) })).")
            }
        } else if known.contains(where: { $0.rain == .possible }) {
            lines.append("İlk bir haftada yağış ihtimali var ama net bir yağışlı gün görünmüyor.")
        } else {
            lines.append("İlk bir haftada kayda değer bir yağış sinyali yok.")
        }
        if let wettest = likely.max(by: { ($0.medianMm ?? 0) < ($1.medianMm ?? 0) }),
           let amount = wettest.medianMm, amount >= interpreter.settings.moderateAmountMm {
            lines.append("En yağışlı gün \(name(wettest.dayNumber, wettest.date, zone)) olabilir: \(millimetres(amount)).")
        }
        if meaning.rainTrend == .rising { lines.append("Yağış ihtimali dördüncü günden itibaren artıyor.") }
        if meaning.rainTrend == .falling { lines.append("Yağış ihtimali dördüncü günden itibaren azalıyor.") }

        if let change = meaning.airMassChanges.first {
            let when = dayList([(change.toDayNumber, change.to)], zone)
            lines.append("Yaklaşık 1,5 kilometre yukarıdaki hava \(when) belirgin biçimde \(change.degrees < 0 ? "soğuyor; daha soğuk" : "ısınıyor; daha ılık") bir hava kütlesine işaret ediyor.")
        }
        // Snow: only said when the model gave it. Without it, cold rain can't be told from snow.
        if meaning.unavailable.contains(.snow) {
            if week.contains(where: { ($0.rain == .likely || $0.rain == .possible) && isFreezing($0) }) {
                lines.append("Hava çok soğuk; yağışın yağmur mu kar mı olacağını bu veriyle söyleyemiyorum.")
            }
        } else {
            let snowy = week.filter { $0.snow == .likely }
            if !snowy.isEmpty {
                lines.append("Kar yağışı beklenen günler: \(join(snowy.map { name($0.dayNumber, $0.date, zone) })).")
            } else if week.contains(where: { $0.snow == .possible }) {
                lines.append("Kar ihtimali var ama net bir karlı gün görünmüyor.")
            }
        }
        return lines
    }

    private func detail(_ day: DayInterpretation, _ zone: TimeZone) -> [String] {
        let label: String
        switch day.dayNumber {
        case 1: label = day.isPartial ? "Bugünün kalanında" : "Bugün"
        default: label = capitalized(dayList([(day.dayNumber, day.date)], zone))
        }
        let temperature: String
        if let high = day.high, let low = day.low {
            temperature = "en yüksek \(number(high)), en düşük \(number(low)) derece"
        } else {
            temperature = "sıcaklık verisi yetersiz"
        }
        let rain: String
        switch day.rain {
        case .likely:
            if day.snow == .likely && day.snowMostly {
                // An amount of water would read as an amount of snow, so none is given.
                rain = "kar yağışı bekleniyor" + timing(day.wetParts)
            } else {
                let amount = day.medianMm.map { " (\(millimetres($0)))" } ?? ""
                rain = (day.amount == .heavy ? "bol yağış bekleniyor" : "yağış bekleniyor") + amount + timing(day.wetParts)
            }
        case .possible:
            rain = "yağış ihtimali var ama kesin değil"
        case .unlikely:
            switch day.snow {
            case .likely: rain = "hafif kar yağışı bekleniyor"
            case .possible: rain = "yağış beklenmiyor, ama hafif kar olabilir"
            default:
                rain = day.traceOnly ? "kayda değer yağış beklenmiyor, en fazla hafif bir çisenti olabilir" : "yağış beklenmiyor"
            }
        case .unknown:
            rain = "yağış verisi yetersiz"
        }
        var lines = ["\(label) \(temperature); \(rain)."]
        // Snow on top of the rain sentence. Days without rain were told in that sentence already.
        switch (day.rain, day.snow) {
        case (.likely, .likely):
            if !day.snowMostly { lines.append("Yağışın bir kısmı kar olarak görünüyor.") }
        case (.possible, .likely): lines.append("Yağış olursa kar olarak gelmesi bekleniyor.")
        case (.likely, .possible), (.possible, .possible): lines.append("Yağışın bir kısmı kar olabilir.")
        default: break
        }
        if let depth = day.snowDepthCm, depth >= interpreter.settings.notableSnowDepthCm {
            lines.append("O günün sonunda model yerde yaklaşık \(Int(depth.rounded())) santimetre kar gösteriyor.")
        }
        if let heavy = day.heavyScenarioMm {
            lines.append("Bazı senaryolar o gün \(Int(heavy.rounded())) milimetreyi bulan yağış gösteriyor.")
        }
        if day.temperatureDiverges { lines.append("O günün sıcaklığı konusunda senaryolar ayrışıyor.") }
        return lines
    }

    private func midRange(_ period: PeriodInterpretation, _ confidence: ForecastConfidence, _ zone: TimeZone) -> [String] {
        var lines: [String] = []
        if let highs = period.highs {
            let tail: String
            switch period.trend {
            case .rising: tail = ", giderek yükseliyor"
            case .falling: tail = ", giderek düşüyor"
            case .variable: tail = ", inişli çıkışlı"
            case .steady: tail = ", belirgin bir değişim yok"
            case .unknown: tail = ""
            }
            lines.append("Gündüz en yüksek sıcaklık \(degrees(highs.lowerBound, highs.upperBound))\(tail).")
        } else {
            lines.append("Bu günlerin sıcaklık verisi yetersiz.")
        }
        func list(_ rain: RainSignal) -> String? {
            let days = period.days(with: rain)
            return days.isEmpty ? nil : capitalized(dayList(days.map { ($0.dayNumber, $0.date) }, zone))
        }
        if let days = list(.likely) { lines.append("\(days) yağış bekleniyor.") }
        let wet = period.days(with: .likely)
        if !wet.isEmpty && wet.allSatisfy({ $0.amount == .light || $0.amount == RainAmount.none }) {
            lines.append("Beklenen miktarlar az.")
        }
        if let days = list(.possible) { lines.append("\(days) yağış ihtimali var ama kesin değil.") }
        func snowList(_ signal: SnowSignal) -> String? {
            let days = period.days.filter { $0.snow == signal }
            return days.isEmpty ? nil : capitalized(dayList(days.map { ($0.dayNumber, $0.date) }, zone))
        }
        if let days = snowList(.likely) { lines.append("\(days) kar yağışı bekleniyor.") }
        if let days = snowList(.possible) { lines.append("\(days) kar ihtimali var ama kesin değil.") }
        let unknown = period.days(with: .unknown)
        if unknown.count == period.days.count {
            lines.append("Yağış verisi yetersiz.")
        } else {
            if period.days(with: .likely).isEmpty && period.days(with: .possible).isEmpty {
                lines.append(unknown.isEmpty ? "Bu günlerde kayda değer yağış sinyali yok."
                    : "Verisi olan günlerde kayda değer yağış sinyali yok.")
            }
            if let days = list(.unknown) { lines.append("\(days) için yağış verisi yetersiz.") }
        }
        if let agreement = confidence.agreement(period.period), agreement != .insufficient {
            lines.append("Bu dönemde \(phrase(agreement)).")
        }
        return lines
    }

    /// Days 8–16 are told as a tendency, never day by day.
    private func longRange(_ period: PeriodInterpretation, _ confidence: ForecastConfidence, _ zone: TimeZone) -> [String] {
        guard let first = period.days.first, let last = period.days.last,
              period.days.contains(where: { $0.high != nil || $0.rain != .unknown }) else {
            return ["Bu dönem için yeterli veri yok."]
        }
        var lines = ["Bu bölüm kesin günlük tahmin değil, yalnızca genel eğilim."]
        let span = "\(dayAndMonth(first.date, zone)) ile \(dayAndMonth(last.date, zone)) arasında"
        if let highs = period.highs {
            lines.append("\(span) gündüz sıcaklığı çoğunlukla \(degrees(highs.lowerBound, highs.upperBound)) görünüyor.")
        } else {
            lines.append("\(span) sıcaklık verisi yetersiz.")
        }
        if period.trend == .rising { lines.append("Dönem içinde yükselme eğilimi var.") }
        if period.trend == .falling { lines.append("Dönem içinde düşme eğilimi var.") }
        if let scenarios = period.scenarioHighs {
            lines.append("Alternatif senaryolarda gündüz sıcaklığı \(number(scenarios.lowerBound)) ile \(number(scenarios.upperBound)) derece arasında değişiyor.")
        }

        let known = period.days.filter { $0.rain != .unknown }
        let likely = period.days(with: .likely).count
        if known.isEmpty {
            lines.append("Bu dönem için yağış verisi yetersiz.")
        } else {
            if likely * 2 >= known.count {
                lines.append("Dönemin büyük bölümünde yağış sinyali var.")
            } else if likely > 0 {
                lines.append("Dönem içinde zaman zaman yağış sinyali var.")
            } else if period.days(with: .possible).count * 2 >= known.count {
                lines.append("Dönemin çoğunda yağış ihtimali var ama net bir sinyal yok.")
            } else if !period.days(with: .possible).isEmpty {
                lines.append("Zayıf bir yağış sinyali var; netleşmesi için erken.")
            } else {
                lines.append("Belirgin bir yağış sinyali görünmüyor.")
            }
            if known.count < period.days.count { lines.append("Bazı günlerin yağış verisi eksik.") }
        }
        if period.days.contains(where: { $0.snow == .likely || $0.snow == .possible }) {
            lines.append("Bazı günlerde kar ihtimali görünüyor; netleşmesi için erken.")
        }
        if let agreement = confidence.agreement(period.period), agreement != .insufficient {
            lines.append("Bu dönemde \(phrase(agreement)); tarih uzaklaştıkça belirsizlik artar.")
        }
        return lines
    }

    /// Days 1–7 with a wind value, strongest first told as a sentence of its own. Six-hourly values: no gusts.
    private func wind(_ meaning: MeteorologicalInterpretation, _ zone: TimeZone) -> [String] {
        let week = meaning.days.filter { $0.dayNumber <= ForecastPeriod.midRange.dayNumbers.upperBound && $0.windKmh != nil }
        guard let strongest = week.max(by: { ($0.windKmh ?? 0) < ($1.windKmh ?? 0) }), let peak = strongest.windKmh else { return [] }
        let speed = "saatte yaklaşık \(max(5, Int((peak / 5).rounded()) * 5)) kilometre"
        let when = dayList([(strongest.dayNumber, strongest.date)], zone)
        var lines: [String]
        switch strongest.wind ?? .light {
        case .veryStrong:
            lines = ["Rüzgâr \(when) çok kuvvetli: \(speed) hıza çıkabilir."]
        case .strong:
            lines = ["Rüzgâr \(when) kuvvetli: \(speed) hıza çıkabilir."]
        case .moderate:
            lines = ["Rüzgâr çoğunlukla orta şiddette; en kuvvetli \(when), \(speed) hızla."]
        case .light:
            lines = ["Rüzgâr hafif görünüyor; en kuvvetli \(when), \(speed) hızla."]
        }
        let strong = week.filter { $0.wind == .strong || $0.wind == .veryStrong }
        if strong.count >= 2 {
            lines.append("Rüzgârın kuvvetli olduğu günler: \(join(strong.map { name($0.dayNumber, $0.date, zone) })).")
        }
        // The direction most days agree on, when most days have one.
        let directions = week.compactMap(\.windFrom)
        if directions.count >= 3, let usual = CompassPoint.allCases.max(by: { a, b in
            directions.filter { $0 == a }.count < directions.filter { $0 == b }.count
        }), directions.filter({ $0 == usual }).count * 2 >= directions.count {
            lines.append("Rüzgâr ağırlıklı olarak \(from(usual)) esiyor.")
        }
        lines.append("Rüzgâr hamlesi bilgisi yok; ani sert esintiler bu değerlerde görünmeyebilir.")
        return lines
    }

    /// Pressure and humidity. Pressure alone says nothing about rain or storms, and the text says so.
    private func atmosphere(_ meaning: MeteorologicalInterpretation, _ zone: TimeZone) -> [String] {
        var lines: [String] = []
        if let change = meaning.pressureChanges.first {
            let when = dayList([(change.toDayNumber, change.to)], zone)
            lines.append("Basınç \(when) kadar yaklaşık \(Int(abs(change.degrees).rounded())) hektopaskal \(change.degrees < 0 ? "düşüyor" : "yükseliyor").")
            lines.append("Bu değişim tek başına yağış ya da rüzgâr anlamına gelmez.")
        }
        let humidities = (meaning.period(.detailed)?.days ?? []).compactMap(\.humidity)
        if !humidities.isEmpty {
            let mean = humidities.reduce(0, +) / Double(humidities.count)
            let percent = Int(mean.rounded())
            if mean >= interpreter.settings.humidHumidity {
                lines.append("İlk günlerde hava nemli, bağıl nem yüzde \(percent) civarında.")
            } else if mean <= interpreter.settings.dryHumidity {
                lines.append("İlk günlerde hava kuru, bağıl nem yüzde \(percent) civarında.")
            }
        }
        return lines
    }

    private func advice(_ meaning: MeteorologicalInterpretation, _ zone: TimeZone) -> [String] {
        var lines: [String] = []
        let first = meaning.period(.detailed)?.days ?? []
        if let coldest = first.compactMap(\.low).min() {
            lines.append("İlk günlerde \(clothing.coreAdvice(coldest)).")
            if coldest < clothing.rules.cool {
                if meaning.unavailable.contains(.wind) {
                    lines.append("Rüzgâr verisi olmadığı için hissedilen sıcaklık daha düşük olabilir.")
                } else if first.contains(where: { $0.wind == .strong || $0.wind == .veryStrong }) {
                    lines.append("Rüzgârlı günlerde hissedilen sıcaklık daha düşük olabilir.")
                }
            }
        }
        let largeSwing = first.contains { day in
            guard let high = day.high, let low = day.low else { return false }
            return high - low >= interpreter.settings.largeDayNightDifference
        }
        if largeSwing { lines.append("Gündüzle gece arasındaki fark büyük; katmanlı giyinmek iyi olur.") }
        let wet = first.filter { $0.rain == .likely }
        // Days the model calls snowy get their own advice; the umbrella is for the other wet days.
        if first.contains(where: { $0.snow == .likely }) {
            lines.append("Kar beklenen günlerde su geçirmeyen bot, eldiven ve bere iyi olur; yollar kayganlaşabilir.")
        }
        let rainOnly = wet.filter { $0.snow != .likely }
        if !rainOnly.isEmpty {
            lines.append(rainOnly.allSatisfy(isFreezing)
                ? "Yağış beklenen günlerde su geçirmeyen bot ve dış giysi iyi olur."
                : "Yağış beklenen günlerde şemsiyen yanında olsun.")
        } else if wet.isEmpty && first.contains(where: { $0.rain == .possible }) {
            lines.append("Yağış ihtimaline karşı yanına küçük bir şemsiye alabilirsin.")
        }

        let week = meaning.days.filter { $0.dayNumber <= ForecastPeriod.midRange.dayNumbers.upperBound && !$0.isPartial }
        if week.contains(where: { $0.rain == .likely }) {
            let dry = week.filter { $0.rain == .unlikely }
            lines.append(dry.isEmpty
                ? "Net bir kuru gün görünmüyor; açık hava planların için kapalı bir alternatif düşünmek iyi olur."
                : "Açık hava planı için \(dayList(dry.map { ($0.dayNumber, $0.date) }, zone)) daha uygun görünüyor.")
        }
        lines.append("Birkaç gün sonrası için plan yapıyorsan tarih yaklaşınca tahmine tekrar bak.")
        return lines
    }

    private func reliability(_ report: EnsembleReport, _ meaning: MeteorologicalInterpretation,
                             _ confidence: ForecastConfidence) -> [String] {
        var lines = confidence.periods.map { period -> String in
            let title: String
            switch period.period {
            case .detailed: title = "İlk üç gün"
            case .midRange: title = "4–7. gün"
            case .longRange: title = "8–16. gün"
            }
            return "\(title): \(phrase(period.agreement))."
        }
        if meaning.hasData {
            lines.append("Senaryoların uyuşması tahminin kesin doğru olacağı anlamına gelmez.")
            if !report.otherModels.isEmpty {
                lines += severalModels(report)
                lines += comparison(report)
            } else if let second = report.secondModel {
                let compared = report.comparison != nil ? "ikisini sıcaklık ve yağışta karşılaştırdım" : "ikisini birbiriyle karşılaştıramadım"
                if second.providesSnow {
                    lines.append("Bu değerlendirme iki modele dayanıyor: sıcaklık, yağış, rüzgâr ve basınç NOAA'nın \(report.availableMembers) senaryoluk, kar ise ECMWF'nin \(second.members) senaryoluk topluluk tahminine; \(compared).")
                } else {
                    lines.append("Bu değerlendirme NOAA'nın \(report.availableMembers) senaryoluk topluluk tahminine dayanıyor; ECMWF'nin \(second.members) senaryoluk tahminiyle \(report.comparison != nil ? "sıcaklık ve yağışta karşılaştırdım" : "karşılaştıramadım").")
                }
                lines += comparison(report)
            } else {
                lines.append("Bu değerlendirme tek modele, NOAA'nın \(report.availableMembers) senaryoluk topluluk tahminine dayanıyor; başka modellerle henüz karşılaştırmadım.")
            }
        }
        for caveat in confidence.caveats {
            switch caveat {
            case .staleData: lines.append("Elimdeki veri eski; güncel olmayabilir.")
            case .cachedData: lines.append("Yeni veri alınamadığı için son başarılı veriyi kullandım.")
            case .incompleteMembers(let count): lines.append("\(count) senaryonun verisi eksik.")
            case .newerRunIncomplete:
                lines.append("Daha yeni model çalıştırması henüz tamamlanmadığı için bir öncekini kullandım.")
            }
        }
        let topics = meaning.unavailable.compactMap { topic -> String? in
            switch topic {
            case .wind: return "rüzgâr"
            case .humidity: return "nem"
            case .pressure: return "basınç"
            case .snow: return "kar"
            case .climateNormals: return nil
            }
        }
        if !topics.isEmpty { lines.append("Bu raporda henüz \(join(topics)) bilgisi yok.") }
        // The other model's snow reaches as far as its run does: the later days of the report may have none.
        if report.secondModel?.providesSnow == true, let last = report.days.filter({ $0.snow != nil }).map(\.dayNumber).max(),
           let end = report.days.map(\.dayNumber).max(), last < end {
            lines.append("Kar bilgisi yalnızca \(last). güne kadar var.")
        }
        if let snow = report.secondModel, snow.providesSnow, !meaning.unavailable.contains(.snow) {
            var grids = ["Kar değerleri yaklaşık \(Int((snow.gridSpacingDegrees * 111).rounded())) kilometrelik"]
            if !meaning.unavailable.contains(.wind) {
                grids.append("rüzgâr değerleri yaklaşık \(Int((report.gridSpacingDegrees * 111).rounded())) kilometrelik")
            }
            lines.append("\(grids.joined(separator: ", ")) bir ızgaraya dayanıyor; dağlık yerlerde ve şehir ölçeğinde farklı olabilir.")
        } else if !meaning.unavailable.contains(.snow) || !meaning.unavailable.contains(.wind) {
            let kilometres = Int((report.gridSpacingDegrees * 111).rounded())
            lines.append("Kar ve rüzgâr değerleri yaklaşık \(kilometres) kilometrelik bir ızgaraya dayanıyor; dağlık yerlerde ve şehir ölçeğinde farklı olabilir.")
        }
        if meaning.unavailable.contains(.climateNormals) {
            lines.append("Sıcaklıkları mevsim normalleriyle de karşılaştıramıyorum.")
        }
        return lines
    }

    /// What the two models say about each other, in everyday Turkish: the highest temperature by period, and the days
    /// on which one sees rain and the other doesn't. It says nothing about which one is right. Empty without a
    /// comparison.
    public func comparison(_ report: EnsembleReport) -> [String] {
        let comparisons = report.allComparisons
        guard let comparison = comparisons.first else { return [] }
        if comparisons.count > 1 { return severalComparisons(comparisons, report) }
        let engine = ModelComparisonEngine()
        var lines: [String] = []
        for period in ForecastPeriod.allCases {
            let days = comparison.days.filter { period.dayNumbers.contains($0.dayNumber) && $0.highDifference != nil }
            guard let first = days.map(\.dayNumber).min(), let last = days.map(\.dayNumber).max() else { continue }
            let differences = days.compactMap(\.highDifference).map { abs($0) }
            let mean = differences.reduce(0, +) / Double(differences.count)
            lines.append("\(comparedDays(period, first, last)): iki model en yüksek sıcaklıkta \(agreementPhrase(engine.agreement(meanDifference: mean))) (ortalama fark \(degrees(mean)) derece).")
        }
        let clashes = comparison.days.filter { engine.rainClash($0) }
        if !clashes.isEmpty {
            let days = dayList(clashes.map { ($0.dayNumber, $0.date) }, report.timeZone)
            lines.append("\(capitalized(days)) için iki model yağış konusunda ayrışıyor: biri yağış bekliyor, diğeri beklemiyor.")
        } else if comparison.days.filter({ $0.mainRainChance != nil && $0.secondRainChance != nil }).count >= engine.settings.minimumDays {
            lines.append("Yağışlı ve kuru günlerde iki model genel olarak aynı yönde.")
        }
        return lines
    }

    /// The title of a period in a comparison: the days that were really compared (today is only partly ahead of the
    /// model, and a model may end before the last day), the usual name only when every day of the period was.
    private func comparedDays(_ period: ForecastPeriod, _ first: Int, _ last: Int) -> String {
        if first == period.dayNumbers.lowerBound && last == period.dayNumbers.upperBound {
            switch period {
            case .detailed: return "İlk üç gün"
            case .midRange: return "4–7. gün"
            case .longRange: return "8–16. gün"
            }
        }
        return first == last ? "\(first). gün" : "\(first)–\(last). gün"
    }

    private func agreementPhrase(_ agreement: ModelAgreement) -> String {
        switch agreement {
        case .agree: return "uyumlu"
        case .differ: return "biraz ayrışıyor"
        case .disagree: return "belirgin biçimde ayrışıyor"
        }
    }

    private func degrees(_ value: Double) -> String { String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",") }

    /// The models of a report that has further ones besides the main model: how many it rests on and which of them
    /// were compared.
    private func severalModels(_ report: EnsembleReport) -> [String] {
        var lines: [String] = []
        let second = report.secondModel
        let comparesSecond = second != nil && report.comparison != nil
        let count = 1 + (comparesSecond || second?.providesSnow == true ? 1 : 0) + report.otherModels.count
        let counts = ["", "bir", "iki", "üç", "dört", "beş", "altı", "yedi"]
        if let second, second.providesSnow {
            lines.append("Bu değerlendirme \(count < counts.count ? counts[count] : String(count)) modele dayanıyor: sıcaklık, yağış, rüzgâr ve basınç NOAA'nın \(report.availableMembers) senaryoluk, kar ise ECMWF'nin \(second.members) senaryoluk topluluk tahminine.")
        } else {
            lines.append("Bu değerlendirme NOAA'nın \(report.availableMembers) senaryoluk topluluk tahminine dayanıyor.")
        }
        var compared: [String] = []
        if comparesSecond { compared.append(ForecastModelID.ecmwfEnsemble.turkishName) }
        compared += report.otherModels.map { $0.model.turkishName }
        lines.append("Sıcaklık ve yağışı ayrıca \(join(compared)) ile karşılaştırdım.")
        if second != nil && !comparesSecond {
            lines.append("ECMWF ile ortak gün yetersiz olduğu için karşılaştıramadım.")
        }
        return lines
    }

    /// Several models, kept short because it is also read aloud: per period one sentence on the highs against the main
    /// model's (everyone agrees: one figure; otherwise only the models that differ are named), one on the days on which
    /// a model sees rain where the main one doesn't, and whether the models agree on the whole.
    private func severalComparisons(_ comparisons: [ModelComparison], _ report: EnsembleReport) -> [String] {
        let engine = ModelComparisonEngine()
        var lines: [String] = []
        var allAgree = true
        for period in ForecastPeriod.allCases {
            var entries: [(name: String, agreement: ModelAgreement, mean: Double)] = []
            var firsts: [Int] = [], lasts: [Int] = []
            for comparison in comparisons {
                let days = comparison.days.filter { period.dayNumbers.contains($0.dayNumber) && $0.highDifference != nil }
                guard let first = days.map(\.dayNumber).min(), let last = days.map(\.dayNumber).max() else { continue }
                let differences = days.compactMap(\.highDifference).map { abs($0) }
                let mean = differences.reduce(0, +) / Double(differences.count)
                firsts.append(first)
                lasts.append(last)
                entries.append((comparison.second.turkishName, engine.agreement(meanDifference: mean), mean))
            }
            guard let first = firsts.min(), let last = lasts.max() else { continue }
            let title = comparedDays(period, first, last)
            let apart = entries.filter { $0.agreement != .agree }
            if !apart.isEmpty { allAgree = false }
            if apart.isEmpty && entries.count > 1 {
                let widest = entries.map(\.mean).max() ?? 0
                lines.append("\(title): en yüksek sıcaklıkta tüm modeller NOAA ile uyumlu (ortalama fark en çok \(degrees(widest)) derece).")
            } else {
                let parts = (apart.isEmpty ? entries : apart).map {
                    "\($0.name) \(agreementPhrase($0.agreement)) (ortalama fark \(degrees($0.mean)) derece)"
                }
                let rest = !apart.isEmpty && entries.count > apart.count ? ", diğerleri uyumlu" : ""
                lines.append("\(title): en yüksek sıcaklıkta NOAA'ya göre \(join(parts))\(rest).")
            }
        }
        var clashes: [String] = []
        for comparison in comparisons {
            let days = comparison.days.filter { engine.rainClash($0) }
            guard !days.isEmpty else { continue }
            clashes.append("\(comparison.second.turkishName) (\(dayList(days.map { ($0.dayNumber, $0.date) }, report.timeZone)))")
        }
        if !clashes.isEmpty {
            lines.append("Yağışta NOAA'dan ayrışanlar: \(join(clashes)); biri yağış beklerken öteki beklemiyor.")
            allAgree = false
        } else if comparisons.contains(where: { $0.days.filter { $0.mainRainChance != nil && $0.secondRainChance != nil }.count >= engine.settings.minimumDays }) {
            lines.append("Yağışlı ve kuru günlerde modeller genel olarak aynı yönde.")
        }
        if !lines.isEmpty {
            let counts = ["", "Bir", "İki", "Üç", "Dört", "Beş", "Altı", "Yedi"]
            let count = comparisons.count + 1
            lines.append(allAgree
                ? "\(count < counts.count ? counts[count] : String(count)) model birbirine yakın tahminler veriyor."
                : "Modellerin ayrıştığı günlerde tahmine daha temkinli yaklaşmak iyi olur.")
        }
        return lines
    }

    private func sources(_ report: EnsembleReport, _ warningSource: OfficialWarningSource) -> [String] {
        let zone = report.timeZone
        let kilometres = Int((report.gridSpacingDegrees * 111).rounded())
        var lines: [String] = [report.attribution]
        lines.append("Model çalıştırması: \(TurkishFormatting.longDate(report.run.referenceTime, timeZone: zone)), yerel saatle \(TurkishFormatting.clockTime(report.run.referenceTime, timeZone: zone)).")
        // The second model has its own credit and run.
        if let source = report.secondModel {
            lines.append(source.attribution)
            lines.append("İkinci modelin çalıştırması: \(TurkishFormatting.longDate(source.run.referenceTime, timeZone: zone)), yerel saatle \(TurkishFormatting.clockTime(source.run.referenceTime, timeZone: zone)).")
        }
        // The further models each have a credit and a run, too.
        for source in report.otherModels where !source.attribution.isEmpty {
            lines.append(source.attribution)
            lines.append("\(source.model.turkishName) çalıştırması: \(TurkishFormatting.longDate(source.run.referenceTime, timeZone: zone)), yerel saatle \(TurkishFormatting.clockTime(source.run.referenceTime, timeZone: zone)).")
        }
        lines.append("Tahmin yaklaşık \(kilometres) kilometrelik bir ızgara için; mahalle hassasiyetinde değil.")
        if report.provenance == .openMeteo {
            lines.append("Sıcaklıklar, Open-Meteo'nun yükseklik düzeltmesiyle geldi; dağlık yerlerde ve kıyılarda yine de birkaç derece sapabilir.")
        } else {
            lines += height(report.elevationCorrection)
        }
        let authority = warningSource == .mgm ? "MGM'yi" : "bu ülkenin meteoroloji kurumunu"
        lines.append("Bu bir model tahminidir, resmî uyarı değildir. Resmî uyarılar için \(authority) takip et.")
        return lines.filter { !$0.isEmpty }
    }

    /// What was done about the difference between the model's terrain and the real one.
    private func height(_ correction: ElevationCorrection?) -> [String] {
        guard let correction else {
            return ["Yükseklik düzeltmesi yapılamadı. Dağlık yerlerde ve arkası dağ olan kıyılarda sıcaklık birkaç derece farklı olabilir."]
        }
        var lines: [String] = []
        let offset = correction.temperatureOffset
        if abs(offset) >= 0.5 {
            let metres = Int((abs(correction.modelElevation - correction.place.metres) / 10).rounded()) * 10
            lines.append("Modelin kullandığı yükseklik burada gerçeğinden yaklaşık \(metres) metre \(offset > 0 ? "fazla" : "az"); "
                + "sıcaklıkları yaklaşık \(max(1, Int(abs(offset).rounded()))) derece \(offset > 0 ? "yukarı" : "aşağı") düzelttim.")
        }
        lines.append("Sıcaklık yine de dağlık yerlerde ve kıyılarda birkaç derece sapabilir.")
        lines.append(correction.place.attribution)
        return lines
    }

    // MARK: - Words

    private func isFreezing(_ day: DayInterpretation) -> Bool { day.isFreezing }

    /// "kuzeydoğudan": the direction the wind comes from.
    private func from(_ point: CompassPoint) -> String {
        switch point {
        case .north: return "kuzeyden"
        case .northEast: return "kuzeydoğudan"
        case .east: return "doğudan"
        case .southEast: return "güneydoğudan"
        case .south: return "güneyden"
        case .southWest: return "güneybatıdan"
        case .west: return "batıdan"
        case .northWest: return "kuzeybatıdan"
        }
    }

    private func phrase(_ agreement: ForecastAgreement) -> String {
        switch agreement {
        case .high: return "senaryolar büyük ölçüde uyumlu"
        case .partial: return "senaryolar arasında kısmi farklılık var"
        case .low: return "senaryolar arasında önemli farklılık var"
        case .insufficient: return "veri yetersiz, güvenilir bir değerlendirme yapamıyorum"
        }
    }

    private func timing(_ parts: [ForecastDayPart]) -> String {
        var names: [String] = []
        for part in parts {
            let name: String
            switch part {
            case .morning: name = "sabah"
            case .midday: name = "öğle"
            case .evening: name = "akşam"
            case .night: name = "gece"
            }
            if !names.contains(name) { names.append(name) }
        }
        if names.isEmpty { return ", saati henüz net değil" }
        if names.count == 4 { return ", gün boyunca sürebilir" }
        return ", özellikle \(join(names)) saatlerinde"
    }

    /// "bugün", "yarın", the date with its weekday within the week ("13 Aralık Pazar": a bare "pazar" read on a
    /// Monday sounds like yesterday), the date alone after it.
    private func name(_ dayNumber: Int, _ date: Date, _ zone: TimeZone) -> String {
        switch dayNumber {
        case 1: return "bugün"
        case 2: return "yarın"
        case 3...7:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let weekday = TurkishFormatting.weekdayNames[calendar.component(.weekday, from: date) - 1]
            return "\(dayAndMonth(date, zone)) \(weekday)"
        default: return dayAndMonth(date, zone)
        }
    }

    /// "yarın", "10 Aralık Perşembe günü", "bugün, yarın ve 10 Aralık Perşembe günü".
    private func dayList(_ days: [(number: Int, date: Date)], _ zone: TimeZone) -> String {
        let text = join(days.map { name($0.number, $0.date, zone) })
        switch days.filter({ $0.number > 2 }).count {
        case 0: return text
        case 1: return text + " günü"
        default: return text + " günleri"
        }
    }

    private func dayAndMonth(_ date: Date, _ zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.day, .month], from: date)
        return "\(parts.day ?? 1) \(TurkishFormatting.monthNames[(parts.month ?? 1) - 1])"
    }

    private func join(_ words: [String]) -> String {
        guard words.count > 1 else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " ve " + words[words.count - 1]
    }

    private func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased(with: Self.turkish) + text.dropFirst()
    }

    private func number(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded < 0 ? "eksi \(-rounded)" : "\(rounded)"
    }

    private func degrees(_ low: Double, _ high: Double) -> String {
        number(low) == number(high) ? "\(number(low)) derece civarında" : "\(number(low)) ile \(number(high)) derece arasında"
    }

    private func millimetres(_ value: Double) -> String {
        value < 1 ? "1 milimetreden az" : "yaklaşık \(Int(value.rounded())) milimetre"
    }
}
