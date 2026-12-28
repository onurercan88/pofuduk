import Foundation

/// Whom Pofuduk greets in a clip. Fixed choices on purpose: with free text anybody could make him say anything.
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

    var greeting: String {
        switch self {
        case .everyone: return "Merhaba, ben Pofuduk!"
        case .mother: return "Anneciğim, merhaba!"
        case .father: return "Babacığım, merhaba!"
        case .lovedOne: return "Canım, merhaba!"
        case .friend: return "Canım arkadaşım, merhaba!"
        }
    }

    var farewell: String? {
        switch self {
        case .everyone: return nil
        case .mother, .father, .lovedOne: return "Seni çok seviyorum!"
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
    /// "Yağmurlu", "Kar ihtimali"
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
    public static let make = "Videoyu hazırla"
    public static let share = "Paylaş"
    public static let again = "Yenisini yap"
    public static let cancel = "Vazgeç"
    public static let fetching = "Yarının havasına bakıyorum…"
    public static let noForecast = "Yarının tahminine şu an ulaşamadım. İnternetini kontrol edip tekrar dener misin?"
    public static let failed = "Videoyu bu sefer hazırlayamadım. Tekrar dener misin?"
    public static let interrupted = "Video hazırlanırken uygulamadan çıkıldı. Tekrar dener misin?"
    public static let note = "Video telefonunda hazırlanır ve sen paylaşmadan hiçbir yere gitmez. İçinde yalnızca şehrin adı geçer. "
        + "Tahmini Open-Meteo.com verir; ana ekrandakinden biraz farklı olabilir."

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
    }

    private let outlook: DayOutlookEngine

    public init(outlook: DayOutlookEngine = DayOutlookEngine()) {
        self.outlook = outlook
    }

    /// nil when the forecast does not reach tomorrow.
    public func clip(of snapshot: WeatherSnapshot, for recipient: ClipRecipient, now: Date) -> WeatherClip? {
        guard let day = outlook.tomorrow(in: snapshot, now: now) else { return nil }
        // The card's night begins at the midnight that ends the day, so it has another date than the clip.
        let parts = day.parts.filter { $0.slot != .night }
        let falling = falling(on: day, parts)
        // One foggy hour before dawn does not make a foggy day: dry days are named after most of their parts.
        let sky = parts.isEmpty ? day.condition : DayOutlookEngine.condition(of: parts.map(\.condition))
        let condition = falling?.condition ?? sky
        let theme = theme(condition, wind: day.wind)
        let shown: String
        if let falling {
            shown = falling.isLikely ? DayQuarter.shortName(falling.condition, isDay: true)
                : falling.condition == .snow ? "Kar ihtimali" : "Yağış ihtimali"
        } else {
            shown = Self.sentenceCased(TurkishFormatting.conditionName(sky))
        }
        return WeatherClip(
            theme: theme,
            place: snapshot.place.name,
            date: TurkishFormatting.longDate(day.date, timeZone: day.timeZone),
            condition: shown,
            temperatures: "\(minus(day.low)) / \(minus(day.high))",
            sentences: [recipient.greeting, weather(at: snapshot.place.name, day, falling, sky), advice(theme, condition, high: day.high),
                        recipient.farewell, recipient.invitation].compactMap { $0 })
    }

    private func minus(_ value: Double) -> String {
        TurkishFormatting.shortTemperature(value).replacingOccurrences(of: "-", with: "−")
    }

    private static func sentenceCased(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: Locale(identifier: "tr_TR")) + text.dropFirst()
    }

    /// What the day brings, chosen the way the "Yarın" card words its headline; nil = nothing worth a warning.
    private func falling(on day: DayOutlook, _ parts: [DayQuarter]) -> Falling? {
        let wet = parts.map(\.condition).filter(\.isPrecipitation)
        if !wet.isEmpty {
            // Snow that is only possible must not hide the rain that is likely.
            let likely = parts.compactMap(\.likelyCondition)
            let condition = DayOutlookEngine.condition(of: likely.isEmpty ? wet : likely)
            return Falling(condition: condition, noun: noun(condition), isLikely: !likely.isEmpty)
        }
        // No hour says when it falls: only a chance. Without hours the day as a whole decides.
        if day.condition.isPrecipitation, !day.parts.contains(where: { $0.condition.isPrecipitation }) {
            return Falling(condition: day.condition, noun: noun(day.condition), isLikely: day.parts.isEmpty && day.rain == .likely)
        }
        return day.parts.isEmpty && day.rain != .none ? Falling(condition: .rain, noun: "yağış", isLikely: false) : nil
    }

    /// "Kar" alone is easily misheard, so it comes with its "yağışı" (the voice says it so anyway).
    private func noun(_ condition: WeatherCondition) -> String {
        switch condition {
        case .snow: return "kar yağışı"
        case .hail: return "dolu yağışı"
        default: return CharacterPersonalityEngine.precipitationNoun(condition) ?? "yağış"
        }
    }

    private func weather(at place: String, _ day: DayOutlook, _ falling: Falling?, _ sky: WeatherCondition) -> String {
        let place = "Yarın \(TurkishGrammar.locative(place))"
        let high = "en fazla \(TurkishFormatting.temperature(day.high))"
        guard let falling else { return "\(place) hava \(TurkishFormatting.conditionName(sky)), \(high)." }
        return "\(place) \(falling.noun) \(falling.isLikely ? "" : "ihtimali ")var, hava \(high)."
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
