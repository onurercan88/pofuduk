import Foundation

/// Turns factual analysis into Pofuduk's voice. Every number and event comes from `WeatherAnalysis`
/// or verified `OfficialWarning`s; style only changes greeting/closing tone, never facts.
public struct CharacterPersonalityEngine: Sendable {
    public var style: PersonalityStyle
    public var length: BriefingLength

    public init(style: PersonalityStyle = .friendly, length: BriefingLength = .detailed) {
        self.style = style
        self.length = length
    }

    // MARK: - Briefing

    /// `introducing`: he says who he is, once (`IntroductionStore`).
    public func briefing(for analysis: WeatherAnalysis, warnings: [OfficialWarning] = [],
                         clothing: ClothingRecommendation? = nil, introducing: Bool = false) -> Briefing {
        let tz = analysis.place.timeZone
        let activeWarnings = warnings
            .filter { $0.isActive(at: analysis.analyzedAt) }
            .sorted { $0.level > $1.level }
        // A likely thunderstorm later today makes the message serious even before it shows on the character.
        let serious = (activeWarnings.first?.level ?? .green) >= .orange || analysis.outlookTheme == .stormy
        var s: [String] = []

        s.append(greeting(at: analysis.analyzedAt, timeZone: tz, serious: serious, introducing: introducing))

        if analysis.source == .demo {
            s.append("Şu an örnek verilerle konuşuyorum, bu gerçek bir tahmin değil.")
        }
        if analysis.isStale {
            let t = TurkishFormatting.clockTime(analysis.retrievedAt, timeZone: tz)
            s.append("Bu bilgiler saat \(t) itibarıyla alındı, güncel olmayabilir.")
        }

        // Official warnings always come first and are never softened.
        for warning in activeWarnings.prefix(2) where warning.level > .green {
            s.append("Dikkat! Bulunduğun bölge için MGM tarafından \(warning.level.turkishName) seviyede meteorolojik uyarı yayımlanmış.")
            s.append("\(warning.hazard) bekleniyor. Lütfen resmi uyarının detaylarını incelemeyi unutma.")
        }

        s.append(currentSentence(analysis))

        if length == .detailed, analysis.feelsLikeIsNotable {
            s.append("Hissedilen sıcaklık ise \(TurkishFormatting.temperature(analysis.current.feelsLike)).")
        }
        if let rangeSentence = rangeSentence(analysis) {
            s.append(rangeSentence)
        }
        s.append(contentsOf: precipitationSentences(analysis))
        // Right after the rain it is about: when the umbrella is needed, and that the other hours are dry.
        s.append(contentsOf: analysis.umbrellaSentences)
        if analysis.briefingTime.looksAhead, let tomorrow = tomorrowSentence(analysis) {
            s.append(tomorrow)
        }

        if let wind = analysis.wind, wind.isStrong {
            s.append(windSentence(wind))
        }
        if length == .detailed, analysis.isHighUV, let uv = analysis.uvMax {
            s.append("UV indeksi \(Int(uv.rounded())) seviyesine kadar çıkıyor, güneşten korunmayı unutma.")
        }

        let wear = length == .detailed && clothing?.isNoteworthy == true ? clothing?.briefingSentence : nil
        if !serious, !analysis.briefingTime.looksAhead,
           let outing = outing(analysis, feelsLike: clothing?.feelsLikeRange) {
            // "Wear gloves and a beanie." followed by "A great day to go out!" did not fit
            // together: say both at once, then what to wear.
            if let wear {
                s.append("\(outing.lead).")
                s.append(wear)
            } else {
                s.append("\(outing.lead); \(outing.tip).")
            }
        } else {
            if let wear { s.append(wear) }
            s.append(closing(theme: analysis.outlookTheme, serious: serious, precipitation: analysis.precipitation,
                             briefingTime: analysis.briefingTime))
        }

        let mood: CharacterMood = serious ? .warning : restingMood(for: analysis.theme)
        return Briefing(sentences: s, restingMood: mood, theme: analysis.theme, advice: advice(for: analysis),
                        greetingOnceKnown: introducing ? greeting(at: analysis.analyzedAt, timeZone: tz, serious: serious) : nil)
    }

    /// Shown while no location is available. Contains no weather claims.
    public func locationNeededBriefing(introducing: Bool = false) -> Briefing {
        Briefing(
            sentences: [introducing ? "Merhaba! Ben Pofuduk." : "Merhaba!", "Havayı anlatabilmem için önce nerede olduğunu bilmem gerekiyor."],
            restingMood: .idle,
            theme: .cloudy,
            greetingOnceKnown: introducing ? "Merhaba!" : nil
        )
    }

    /// Spoken when no data could be obtained. Never invents values.
    public func unavailableBriefing(reason: String) -> Briefing {
        Briefing(
            sentences: ["Üzgünüm, şu an hava durumu bilgisine ulaşamadım.", reason, "Biraz sonra tekrar deneyelim mi?"],
            restingMood: .error,
            theme: .cloudy
        )
    }

    // MARK: - Pieces

    func greeting(at date: Date, timeZone: TimeZone, serious: Bool, introducing: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        let base: String
        switch hour {
        case 5..<11: base = "Günaydın"
        case 11..<17: base = "İyi günler"
        case 17..<22: base = "İyi akşamlar"
        default: base = "Merhaba"
        }
        if serious { return introducing ? "\(base). Ben Pofuduk." : "\(base)." }
        switch style {
        case .friendly: return introducing ? "\(base)! Ben Pofuduk, havayı senin için kontrol ettim."
                                           : "\(base)! Senin için hava durumunu inceledim."
        case .playful: return introducing ? "\(base)! Ben Pofuduk, bulutlarla konuştum bile."
                                          : "\(base)! Bulutlarla konuştum bile."
        case .calm:
            let look = hour >= 17 ? "Bu akşamın ve yarının havasına birlikte bakalım." : "Bugünün havasına birlikte bakalım."
            return introducing ? "\(base). Ben Pofuduk. \(look)" : "\(base). \(look)"
        }
    }

    func currentSentence(_ a: WeatherAnalysis) -> String {
        let place = TurkishGrammar.locative(a.place.name)
        let temp = TurkishFormatting.temperature(a.current.temperature)
        let condition = TurkishFormatting.conditionName(a.current.condition, isDay: a.current.isDay)
        return "\(place) şu an \(temp), hava \(condition)."
    }

    /// Only the hours still ahead are worth telling: the whole day in the morning,
    /// the rest of the day in the afternoon, tonight's low in the evening.
    func rangeSentence(_ a: WeatherAnalysis) -> String? {
        let now = a.current.temperature
        switch a.briefingTime {
        case .morning:
            return fullDayRangeSentence(a)
        case .afternoon:
            guard let lo = a.restOfDayLow, let hi = a.restOfDayHigh else { return nil }
            if hi >= now + 2 {
                return "Günün geri kalanında sıcaklık \(TurkishFormatting.temperature(hi)) kadar çıkabilir."
            }
            if lo <= now - 2 {
                return "Akşama doğru sıcaklık \(TurkishFormatting.temperature(lo)) civarına düşecek."
            }
            return "Günün geri kalanında sıcaklık pek değişmeyecek."
        case .evening, .night:
            guard let lo = a.tonightLow else { return nil }
            let when = a.briefingTime == .evening ? "Bu gece" : "Sabaha karşı"
            if lo <= now - 2 {
                return "\(when) sıcaklık \(TurkishFormatting.temperature(lo)) civarına düşecek."
            }
            return "\(when) sıcaklık \(TurkishFormatting.temperature(lo)) civarında olacak."
        }
    }

    func tomorrowSentence(_ a: WeatherAnalysis) -> String? {
        guard let t = a.tomorrow else { return nil }
        let lo = TurkishFormatting.temperature(t.low).replacingOccurrences(of: " derece", with: "")
        var sentence = Int(t.low.rounded()) == Int(t.high.rounded())
            ? "Yarın sıcaklık \(TurkishFormatting.temperature(t.high)) civarında"
            : "Yarın sıcaklık \(lo) ile \(TurkishFormatting.temperature(t.high)) arasında"
        let noun: String
        switch t.condition {
        case .thunderstorm: noun = "gök gürültülü sağanak"
        case .snow: noun = "kar"
        case .sleet: noun = "karla karışık yağmur"
        case .hail: noun = "dolu"
        default: noun = "yağış"
        }
        let percent = t.precipitationProbability.map { ", ihtimali yüzde \($0)" } ?? ""
        if t.precipitationLikely {
            sentence += "; \(noun) bekleniyor\(percent)."
        } else if t.precipitationPossible {
            sentence += "; \(noun) ihtimali var ama kesin değil\(percent)."
        } else {
            sentence += ", yağış beklenmiyor."
        }
        return sentence
    }

    func fullDayRangeSentence(_ a: WeatherAnalysis) -> String? {
        guard let minT = a.minTemperature, let maxT = a.maxTemperature else { return nil }
        let lo = Int(minT.rounded()), hi = Int(maxT.rounded())
        if lo == hi { return "Gün boyunca sıcaklık \(TurkishFormatting.temperature(maxT)) civarında." }
        var sentence = "Bugün sıcaklık \(TurkishFormatting.temperature(minT).replacingOccurrences(of: " derece", with: "")) ile \(TurkishFormatting.temperature(maxT)) arasında olacak."
        if a.temperatureSwingIsNotable {
            sentence += " Sabahla akşam arasındaki farka dikkat."
        }
        return sentence
    }

    /// `umbrellaFollows`: the umbrella sentences come next and may tell when the rain under way ends.
    func precipitationSentences(_ a: WeatherAnalysis, umbrellaFollows: Bool = true) -> [String] {
        let tz = a.place.timeZone
        guard let p = a.precipitation else {
            guard a.hasHourlyCoverage else { return [] }
            // It is precipitating now but the coming hours are dry: never say "no precipitation"
            // right after "hava yağmurlu / gök gürültülü sağanaklı".
            if a.current.condition.isPrecipitation {
                switch a.briefingTime {
                case .morning: return ["Şu anki yağışın ardından bugün başka yağış beklenmiyor."]
                case .afternoon: return ["Şu anki yağışın ardından günün geri kalanında yağış beklenmiyor."]
                case .evening: return ["Şu anki yağışın ardından bu akşam başka yağış beklenmiyor."]
                case .night: return ["Şu anki yağışın ardından bu gece başka yağış beklenmiyor."]
                }
            }
            switch a.briefingTime {
            case .morning: return ["Bugün için yağış beklenmiyor."]
            case .afternoon: return ["Günün geri kalanında yağış beklenmiyor."]
            case .evening: return ["Bu akşam için yağış beklenmiyor."]
            case .night: return ["Bu gece için yağış beklenmiyor."]
            }
        }
        let start = TurkishFormatting.clockTime(p.start, timeZone: tz)
        let startsNow = p.start <= a.analyzedAt
        let noun: String
        switch p.kind {
        case .rain: noun = "yağmur"
        case .snow: noun = "kar"
        case .sleet: noun = "karla karışık yağmur"
        case .thunderstorm: noun = "gök gürültülü sağanak"
        case .hail: noun = "dolu"
        }

        // Precipitating now while the forecast's period starts later (the forecast missed this shower).
        let nowNoun = Self.precipitationNoun(a.current.condition)
        let change = PrecipitationWords.change(from: a.current.condition, to: p, underWay: startsNow)

        guard p.isLikely else {
            let probabilityText = p.maxProbability.map { " yüzde \($0) civarında" } ?? ""
            if a.laterPrecipitation != nil, let nowNoun {
                let also = change == .same ? " da" : ""
                return ["Şu sıralar \(nowNoun) var. Saat \(start) sonrasında\(also) \(noun) ihtimali\(probabilityText)."]
            }
            if startsNow, let nowNoun, change == .other {
                return ["Şu sıralar \(nowNoun) var. Önümüzdeki saatlerde \(noun) ihtimali\(probabilityText)."]
            }
            if startsNow, let nowNoun {
                let chance = probabilityText.isEmpty ? "" : ", yağış ihtimali\(probabilityText)"
                return ["Şu sıralar \(nowNoun) var; sürüp sürmeyeceği kesin değil\(chance)."]
            }
            let when = startsNow ? "Önümüzdeki saatlerde" : "Saat \(start) sonrasında"
            return ["\(when) \(noun) ihtimali\(probabilityText). Kesin değil ama hazırlıklı olmakta fayda var."]
        }

        var result: [String] = []
        // The umbrella sentence tells how long the possible hours after the likely ones go on: one end, not two.
        let endIsToldLater = umbrellaFollows && a.umbrella.tellsLaterEnd(than: p.end)
        func lasting(_ hours: Int, _ words: String) -> String? {
            if endIsToldLater { return nil }
            return p.lastsUntilEndOfDay ? "gün sonuna kadar sürebilir" : (hours >= 2 ? "yaklaşık \(hours) \(words)" : nil)
        }
        let duration = lasting(p.durationHours, "saat sürebilir")
        let durationText = duration.map { " ve \($0)" } ?? ""
        switch (a.laterPrecipitation, nowNoun) {
        case (.continues?, let nowNoun?) where change != .other:
            // Same precipitation going on: no new "start" time, just how long it may last.
            let hoursLeft = max(1, Int((p.end.timeIntervalSince(a.analyzedAt) / 3600).rounded()))
            result += PrecipitationWords.goingOn("Şu sıralar \(nowNoun) var", change, p.kind,
                                                 lasting: lasting(hoursLeft, "saat daha sürebilir"))
        case (.continues?, let nowNoun?), (.intensifies?, let nowNoun?):
            let becoming = change == .other ? PrecipitationWords.turning(into: p.kind) : "kuvvetlenmesi"
            result.append("Şu sıralar \(nowNoun) var; saat \(start) civarında \(becoming) bekleniyor\(durationText).")
        case (.resumes?, let nowNoun?):
            let next = change == .same ? "yeniden başlaması" : PrecipitationWords.noun(p.kind)
            result.append("Şu anki \(nowNoun) ara verebilir; saat \(start) civarında \(next) bekleniyor\(durationText).")
        case (nil, let nowNoun?) where startsNow:
            result += PrecipitationWords.goingOn("Şu sıralar \(nowNoun) var", change, p.kind, lasting: duration)
        default:
            if startsNow {
                result.append("Şu sıralar \(noun) var\(durationText).")
            } else {
                result.append("Saat \(start) civarında \(noun) başlaması bekleniyor\(durationText).")
            }
        }

        let isToldAsNow = startsNow || a.laterPrecipitation == .continues
        switch (p.kind, p.intensity) {
        case (.thunderstorm, _): result.append("Gök gürültüsü sırasında açık alanlarda bulunmamaya özen göster.")
        case (.hail, _): result.append("Dolu sırasında açık alanlarda bulunmamaya özen göster.")
        case (_, .heavy): result.append("Yağışın yer yer kuvvetli olması bekleniyor.")
        case (_, let intensity) where isToldAsNow && PrecipitationWords.contradicts(intensity, now: a.current.condition): break
        case (_, .moderate): result.append("Orta şiddette bir yağış bekleniyor.")
        case (_, .light): result.append("Hafif bir yağış bekleniyor.")
        case (_, .unknown): break
        }
        if p.kind != .snow, let total = WeatherSummaryEngine.totalSentence(a.restOfDayPrecipitationMm) {
            result.append(total)
        }
        return result
    }

    /// What is falling right now, as a noun ("Şu sıralar yağmur var"); nil when dry.
    static func precipitationNoun(_ condition: WeatherCondition) -> String? {
        switch condition {
        case .drizzle: return "çisenti"
        case .rain: return "yağmur"
        case .heavyRain: return "kuvvetli yağmur"
        case .thunderstorm: return "gök gürültülü sağanak"
        case .snow: return "kar"
        case .sleet: return "karla karışık yağmur"
        case .hail: return "dolu"
        default: return nil
        }
    }

    func windSentence(_ wind: WindOutlook) -> String {
        let speed = Int(wind.maxSpeedKmh.rounded())
        var sentence = "Rüzgâr saatte \(speed) kilometreye kadar çıkabilir"
        if let gust = wind.maxGustKmh, gust > wind.maxSpeedKmh + 5 {
            sentence += ", ani esintiler \(Int(gust.rounded())) kilometreyi bulabilir"
        }
        return sentence + ". Açık alanlarda dikkatli ol."
    }

    /// For a sky that invites you out while the air does not; nil when the usual closing fits.
    /// `feelsLike` is the range the clothing advice was built on, so the two cannot disagree.
    func outing(_ a: WeatherAnalysis, feelsLike: ClosedRange<Double>?) -> (lead: String, tip: String)? {
        let sunny = a.outlookTheme == .sunny
        guard sunny || (a.outlookTheme == .cloudy && a.precipitation == nil) else { return nil }
        let rules = ClothingRules.default
        let lowest = feelsLike?.lowerBound ?? a.current.feelsLike
        let highest = feelsLike?.upperBound ?? a.current.feelsLike

        let air: String, tip: String
        if highest < rules.cool {
            (air, tip) = ("soğuk", "sıkı giyin")
        } else if lowest < rules.cool, highest < rules.mild {
            (air, tip) = ("serin", "üzerine bir şey al")
        } else if highest >= 32 {
            (air, tip) = ("çok sıcak", "gölgede kalmaya ve su içmeye özen göster")
        } else {
            return nil
        }

        let lead: String
        switch (sunny, style) {
        case (true, .playful): lead = "Güneş bizimle, yürüyüş de olur; ama hava \(air)"
        case (true, .calm): lead = "Dışarı çıkmak için uygun bir gün, ancak hava \(air)"
        case (true, _): lead = "Dışarı çıkmak için güzel bir gün, ama hava \(air)"
        case (false, .calm): lead = "Dışarı çıkabilirsin, ancak hava \(air)"
        case (false, _): lead = "Dışarı çıkabilirsin, ama hava \(air)"
        }
        return (lead, tip)
    }

    func closing(theme: WeatherTheme, serious: Bool, precipitation: PrecipitationOutlook?,
                 briefingTime: BriefingTime = .morning) -> String {
        if serious {
            return "Şakayı bir kenara bırakalım; lütfen dikkatli ol ve gereksiz yere dışarı çıkma."
        }
        // "Great day to go out" makes no sense once the day is over.
        if briefingTime.looksAhead, theme == .sunny || theme == .cloudy {
            switch style {
            case .playful: return "Akşamın tadını çıkar, yarın yine bulutlarla konuşurum!"
            case .calm: return "Keyifli bir akşam geçirmeni dilerim."
            case .friendly: return "İyi akşamlar dilerim, yarın yine buradayım."
            }
        }
        switch (theme, style) {
        // The umbrella is not a matter of the character's look: it is said with its hours (see UmbrellaAdvisor).
        case (.rainy, .playful): return "Ben uyardım, ıslanırsan beni suçlama!"
        case (.rainy, .calm): return "İyi bir gün geçirmeni dilerim."
        case (.rainy, _): return "Islanmadan, güzel bir gün geçirmeni dilerim!"
        case (.snowy, .calm): return "Atkını ve montunu hazırlamanı öneririm."
        case (.snowy, _): return "Ortalık beyaza bürünebilir. Atkını ve montunu hazırlamayı unutma!"
        case (.windy, .playful): return "Saçlarımız biraz dağılabilir, rüzgâr bugün oldukça hareketli!"
        case (.windy, .calm): return "Dışarıdayken rüzgârı hesaba katmanı öneririm."
        case (.windy, _): return "Bugün biraz rüzgârımız var, sıkı giyinmeyi unutma!"
        case (.sunny, .playful): return "Güneş bizimle! Bence güzel bir yürüyüş için harika bir gün."
        case (.sunny, .calm): return "Dışarıda vakit geçirmek için uygun bir gün."
        case (.sunny, _): return "Harika bir gün! Dışarı çıkmak için güzel bir fırsat."
        case (.night, _): return "İyi dinlenmeler, yarın yine buradayım."
        case (.cloudy, .playful): return "Bulutlar bugün bana benziyor, ama güzel bir gün geçirmek senin elinde!"
        case (.cloudy, _): return precipitation == nil
            ? "Sakin ve bulutlu bir gün. Güzel bir gün geçirmek yine de senin elinde!"
            : "Gün içinde gökyüzüne bir göz atmayı unutma."
        case (.stormy, _): return "Lütfen dikkatli ol."
        }
    }

    func restingMood(for theme: WeatherTheme) -> CharacterMood {
        switch theme {
        case .sunny: return .happy
        case .snowy: return .celebrating
        case .stormy: return .warning
        case .night: return .sleeping
        case .rainy, .cloudy, .windy: return .idle
        }
    }

    func advice(for a: WeatherAnalysis) -> [String] {
        var items: [String] = []
        if let umbrella = a.umbrella.note(timeZone: a.place.timeZone) { items.append(umbrella) }
        if a.wind?.isStrong == true { items.append("Rüzgâra karşı dikkatli ol") }
        if a.isHighUV { items.append("Güneş kremi ve şapka iyi fikir") }
        if a.temperatureSwingIsNotable, a.briefingTime == .morning { items.append("Katmanlı giyin, gün içinde sıcaklık çok değişiyor") }
        if a.feelsLikeIsNotable, a.current.feelsLike < a.current.temperature {
            items.append("Olduğundan serin hissedilebilir")
        }
        return items
    }
}
