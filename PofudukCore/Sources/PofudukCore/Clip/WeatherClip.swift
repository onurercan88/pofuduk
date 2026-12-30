import Foundation

/// Whom Pofuduk greets in a clip. Fixed choices on purpose: with free text anybody could make him say anything. All that can be typed
/// is a name (`ClipName`).
public enum ClipRecipient: String, CaseIterable, Sendable {
    case everyone, mother, father, lovedOne, friend

    public var title: String {
        switch self {
        case .everyone: return "Herkese"
        case .mother: return "Anneme"
        case .father: return "Babama"
        case .lovedOne: return "Sevdiğime"
        case .friend: return "Arkadaşıma"
        }
    }

    /// Nobody calls his mother by her name.
    public var takesName: Bool { self != .mother && self != .father }

    /// The names stand in it without an ending: it would have to follow their vowels.
    func greeting(_ name: ClipName?) -> String {
        let name = name.map { " " + $0.text } ?? ""
        switch self {
        case .everyone: return "Merhaba\(name), ben Pofuduk!"
        case .mother: return "Anneciğim, merhaba!"
        case .father: return "Babacığım, merhaba!"
        case .lovedOne: return "Canım\(name), merhaba!"
        case .friend: return "Canım arkadaşım\(name), merhaba!"
        }
    }

    func regards(from sender: ClipName) -> String {
        self == .everyone ? "\(sender.text) selam gönderdi!" : "\(sender.text) sana selam gönderdi!"
    }

    /// Who sends his regards by name also loves by name: "Seni çok seviyorum!" would be Pofuduk himself then.
    func farewell(from sender: ClipName?) -> String? {
        switch self {
        case .everyone: return nil
        case .mother, .father, .lovedOne: return sender.map { "\($0.text) seni çok seviyor!" } ?? "Seni çok seviyorum!"
        case .friend: return "Kendine iyi bak!"
        }
    }

    /// The last sentence, for whoever receives the video, on whatever phone. It names no platform: App Review Guideline 2.3.10 does
    /// not want others in the app. His name is in it where the greeting has not told it.
    public var invitation: String {
        self == .everyone ? "Beni telefonuna ücretsiz yükleyebilirsin!" : "Beni telefonuna ücretsiz yükleyebilirsin, adım Pofuduk!"
    }
}

/// What a clip to share says and shows: tomorrow's weather, told by Pofuduk.
public struct WeatherClip: Equatable, Sendable {
    public let theme: WeatherTheme
    /// The city only: a clip may end up anywhere, and the district would say where its sender lives.
    public let place: String
    /// "25 Aralık Cuma": a clip is still around when "yarın" is over.
    public let date: String
    /// "Yağmurlu", "Sabah yağmurlu", "Akşam kar ihtimali"
    public let condition: String
    /// "10° / 15°"
    public let temperatures: String
    /// Spoken, and shown as they are. The last one is the recipient's `invitation`.
    public let sentences: [String]
}

/// Fixed words of the clips and their screen.
public enum WeatherClipTexts {
    public static let cardTitle = "Pofuduk'tan Video Gönder"
    public static let cardSubtitle = "Yarının havasını sevdiklerine Pofuduk anlatsın"
    public static let brand = "Pofuduk · Konuşan Hava Durumu"
    public static let outroTitle = "Pofuduk"
    /// In every picture. Clips always tell Open-Meteo's forecast: its licence lets everybody pass it on when it is named.
    public static let credit = "Hava verisi: Open-Meteo.com (CC BY 4.0) · Ses: yapay zekâ"
    /// Goes along as a message, where the app that receives the clip takes one.
    public static let message = "Pofuduk'tan sana hava durumu ☁️ (Hava verisi: https://open-meteo.com)"

    public static let who = "Kime?"
    /// The two names, and what stands in their empty fields.
    public static let receiverName = "Kimin adını söylesin?"
    public static let senderName = "Kimden?"
    public static let optional = "İsteğe bağlı"
    public static let make = "Videoyu hazırla"
    public static let share = "Paylaş"
    public static let again = "Yenisini yap"
    public static let cancel = "Vazgeç"
    public static let fetching = "Yarının havasına bakıyorum…"
    public static let noForecast = "Yarının tahminine şu an ulaşamadım. İnternetini kontrol edip tekrar dener misin?"
    public static let failed = "Videoyu bu sefer hazırlayamadım. Tekrar dener misin?"
    public static let interrupted = "Video hazırlanırken uygulamadan çıkıldı. Tekrar dener misin?"
    public static let note = "Video telefonunda hazırlanır ve sen paylaşmadan hiçbir yere gitmez. İçinde yalnızca şehrin adı ve "
        + "yazdığın isimler geçer; isimler kaydedilmez. Tahmini Open-Meteo.com verir; ana ekrandakinden biraz farklı olabilir."

    /// - Parameter done: 0...1
    public static func progress(_ done: Double) -> String {
        "Pofuduk videonu hazırlıyor… %\(min(max(Int(done * 100), 0), 99))"
    }
}

/// The forecast a clip tells: always Open-Meteo's, which every picture names (`WeatherClipTexts.credit`).
public struct ClipForecast: Sendable {
    private let openMeteo: any WeatherProvider

    public init(openMeteo: any WeatherProvider) {
        self.openMeteo = openMeteo
    }

    /// - Parameter home: what the home screen shows, taken as it is when nobody else had a part in it.
    public func snapshot(for home: WeatherSnapshot, now: Date) async throws -> WeatherSnapshot {
        if home.source == .openMeteo, home.crossCheckSource == nil, !home.isStale(at: now) { return home }
        return try await openMeteo.fetchSnapshot(for: home.place)
    }
}

/// Writes the clip about tomorrow. Facts only: what is merely possible is called possible, as on the "Yarın" card.
public struct WeatherClipEngine: Sendable {
    private struct Falling {
        let condition: WeatherCondition
        let noun: String
        let isLikely: Bool
        /// "sabah ve akşam"; nil when no hour says when.
        var time: String?
        var isInEveryPart = false

        /// "sabah yağmur", "akşam kar yağışı ihtimali"
        var said: String { [time, noun, isLikely ? nil : "ihtimali"].compactMap { $0 }.joined(separator: " ") }
    }

    private let outlook: DayOutlookEngine

    public init(outlook: DayOutlookEngine = DayOutlookEngine()) {
        self.outlook = outlook
    }

    /// nil when the forecast does not reach tomorrow.
    /// - Parameters:
    ///   - receiver: whom he greets by name, where the recipient `takesName`.
    ///   - sender: who sends his regards.
    public func clip(of snapshot: WeatherSnapshot, for recipient: ClipRecipient, now: Date,
                     receiver: ClipName? = nil, sender: ClipName? = nil) -> WeatherClip? {
        guard let day = outlook.tomorrow(in: snapshot, now: now) else { return nil }
        // The card's night begins at the midnight that ends the day, so it has another date than the clip.
        let parts = day.parts.filter { $0.slot != .night }
        let falling = falling(on: day, parts, hourly: snapshot.hourly)
        // One foggy hour before dawn does not make a foggy day: dry days are named after most of their parts.
        let sky = parts.isEmpty ? day.condition : DayOutlookEngine.condition(of: parts.map(\.condition))
        // Snow that is only possible must not hide the rain that is likely.
        let likely = falling.filter(\.isLikely), notable = likely.isEmpty ? falling : likely
        let condition = notable.isEmpty ? sky : DayOutlookEngine.condition(of: notable.map(\.condition))
        let theme = theme(condition, wind: day.wind)
        var shown: String
        if falling.isEmpty {
            shown = Self.sentenceCased(TurkishFormatting.conditionName(sky))
        } else {
            shown = !likely.isEmpty ? DayQuarter.shortName(condition, isDay: true) : condition == .snow ? "Kar ihtimali" : "Yağış ihtimali"
        }
        // One word cannot tell two things apart, and the whole day needs no time.
        if falling.count == 1, let time = falling[0].time, !falling[0].isInEveryPart {
            shown = Self.sentenceCased("\(time) \(shown.lowercased(with: Locale(identifier: "tr_TR")))")
        }
        return WeatherClip(
            theme: theme,
            place: snapshot.place.name,
            date: TurkishFormatting.longDate(day.date, timeZone: day.timeZone),
            condition: shown,
            temperatures: "\(minus(day.low)) / \(minus(day.high))",
            sentences: [recipient.greeting(receiver), sender.map(recipient.regards), weather(at: snapshot.place.name, day, falling, sky),
                        advice(theme, condition, high: day.high), recipient.farewell(from: sender), recipient.invitation].compactMap { $0 })
    }

    private func minus(_ value: Double) -> String {
        TurkishFormatting.shortTemperature(value).replacingOccurrences(of: "-", with: "−")
    }

    private static func sentenceCased(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: Locale(identifier: "tr_TR")) + text.dropFirst()
    }

    /// What the day brings and when, each thing once and in the order of the day; empty = nothing worth a warning.
    private func falling(on day: DayOutlook, _ parts: [DayQuarter], hourly: [HourlyForecast]) -> [Falling] {
        let wet = parts.filter(\.condition.isPrecipitation).map { (condition: $0.likelyCondition ?? $0.condition, isLikely: $0.isLikely, slot: $0.slot) }
        if !wet.isEmpty {
            var kinds: [(condition: WeatherCondition, isLikely: Bool, times: [String])] = []
            for part in wet {
                // Drizzle before or after rain is the same rain to whoever listens.
                let isRain = part.condition == .drizzle && wet.contains { $0.condition == .rain && $0.isLikely == part.isLikely }
                let condition = isRain ? .rain : part.condition
                if let same = kinds.firstIndex(where: { $0.condition == condition && $0.isLikely == part.isLikely }) {
                    kinds[same].times.append(part.slot.adverb)
                } else {
                    kinds.append((condition, part.isLikely, [part.slot.adverb]))
                }
            }
            return kinds.map {
                let isInEveryPart = $0.times.count == parts.count
                let time = !isInEveryPart ? $0.times.joined(separator: " ve ") : isWetAllDay(day, hourly, isLikely: $0.isLikely) ? "gün boyu" : "sabah, öğlen ve akşam"
                return Falling(condition: $0.condition, noun: noun($0.condition), isLikely: $0.isLikely, time: time, isInEveryPart: isInEveryPart)
            }
        }
        // No hour says when it falls: only a chance. Without hours the day as a whole decides.
        if day.condition.isPrecipitation, !day.parts.contains(where: { $0.condition.isPrecipitation }) {
            return [Falling(condition: day.condition, noun: noun(day.condition), isLikely: day.parts.isEmpty && day.rain == .likely)]
        }
        return day.parts.isEmpty && day.rain != .none ? [Falling(condition: .rain, noun: "yağış", isLikely: false)] : []
    }

    /// One wet hour in the morning, one at noon and one in the evening are not rain all day long: at least half of the hours must be wet.
    /// What is told as certain needs hours that are.
    private func isWetAllDay(_ day: DayOutlook, _ hourly: [HourlyForecast], isLikely: Bool) -> Bool {
        let rain = WeatherSummaryEngine(thresholds: outlook.thresholds)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = day.timeZone
        let midnight = calendar.startOfDay(for: day.date)
        let from = midnight.addingTimeInterval(Double(DayQuarter.Slot.morning.startHour) * 3600)
        let to = midnight.addingTimeInterval(Double(DayQuarter.Slot.night.startHour) * 3600)
        let hours = hourly.filter { $0.time >= from && $0.time < to }
        let wet = hours.filter {
            $0.condition.isPrecipitation && (!isLikely || rain.effectiveProbability($0) >= outlook.thresholds.likelyPrecipitationProbability)
        }
        return wet.count * 2 >= hours.count
    }

    /// "Kar" alone is easily misheard, so it comes with its "yağışı" (the voice says it so anyway).
    private func noun(_ condition: WeatherCondition) -> String {
        switch condition {
        case .snow: return "kar yağışı"
        case .hail: return "dolu yağışı"
        default: return CharacterPersonalityEngine.precipitationNoun(condition) ?? "yağış"
        }
    }

    private func weather(at place: String, _ day: DayOutlook, _ falling: [Falling], _ sky: WeatherCondition) -> String {
        let place = "Yarın \(TurkishGrammar.locative(place))"
        let high = "en fazla \(TurkishFormatting.temperature(day.high))"
        if falling.isEmpty { return "\(place) hava \(TurkishFormatting.conditionName(sky)), \(high)." }
        return "\(place) \(falling.map(\.said).joined(separator: ", ")) var, hava \(high)."
    }

    private func theme(_ condition: WeatherCondition, wind: WindLevel?) -> WeatherTheme {
        switch condition {
        case .thunderstorm, .hail: return .stormy
        case .snow, .sleet: return .snowy
        case .drizzle, .rain, .heavyRain: return .rainy
        case .windy: return .windy
        case .clear, .partlyCloudy, .cloudy, .fog:
            if let wind, wind >= .strong { return .windy }
            return condition == .clear || condition == .partlyCloudy ? .sunny : .cloudy
        }
    }

    private func advice(_ theme: WeatherTheme, _ condition: WeatherCondition, high: Double) -> String {
        let high = Int(high.rounded())
        switch (theme, condition) {
        case (_, .hail): return "Dolu yağarken dışarıda kalma!"
        case (.stormy, _): return "Gök gürlerken dışarıda dikkatli ol!"
        case (_, .sleet): return "Şemsiyeni al, sıkı da giyin!"
        case (.snowy, _): return "Atkını ve bereni takmayı unutma!"
        case (.rainy, _): return "Şemsiyeni yanına almayı unutma!"
        case (.windy, _): return "Rüzgâra dikkat et, şapkan uçmasın!"
        case (_, .fog): return "Yolda dikkatli ol!"
        case _ where high >= 30: return "Bol bol su içmeyi unutma!"
        case _ where high <= 10: return "Sıkı giyinmeyi unutma!"
        case (_, .clear) where high >= 18: return "Güneş gözlüğünü takmayı unutma!"
        default: return "Güzel bir gün seni bekliyor!"
        }
    }
}
