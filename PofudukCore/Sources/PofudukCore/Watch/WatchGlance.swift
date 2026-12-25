import Foundation

/// How current a `WatchGlance` is at the moment the watch shows it.
public enum WatchFreshness: String, Codable, Sendable {
    /// Inside the forecast's freshness window (same rule as `WeatherSnapshot.isStale`).
    case fresh
    /// Past the window but not too old: shown with the time it is from.
    case stale
    /// Too old (6 hours, like the iPhone's cache limit) or from another day: no weather is shown.
    case expired
}

/// Apple Weather mark + legal page, as `WeatherKit.WeatherAttribution` gives them on the iPhone.
/// The watch has no WeatherKit entitlement, so the iPhone passes these on.
public struct WatchAppleAttribution: Codable, Equatable, Sendable {
    public var serviceName: String
    public var markLightURL: URL?
    public var markDarkURL: URL?
    public var legalPageURL: URL

    public init(serviceName: String, markLightURL: URL?, markDarkURL: URL?, legalPageURL: URL) {
        self.serviceName = serviceName
        self.markLightURL = markLightURL
        self.markDarkURL = markDarkURL
        self.legalPageURL = legalPageURL
    }
}

/// One line of the watch's "Kaynaklar" screen.
public struct WatchSourceCredit: Equatable, Sendable {
    public enum Kind: String, Sendable { case appleWeather, openMeteo, weatherAPI, demo }
    public var kind: Kind
    public var text: String
    public var url: URL?
}

public enum WatchGlanceError: Error, Equatable, Sendable {
    /// Sent by an iPhone app of another version; the watch keeps what it has.
    case unsupportedSchema(Int)
}

/// What the Apple Watch app shows: a small, self-contained summary the iPhone builds from its last
/// `WeatherSnapshot` and sends over WatchConnectivity. It carries provenance (`retrievedAt`, `expiresAt`,
/// sources), so the watch can say when the data is old without asking any weather service itself.
public struct WatchGlance: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    /// Key of the value in the WatchConnectivity application context.
    public static let contextKey = "pofuduk.watchGlance"
    /// Key of the "Verilerimi sil" message: the watch forgets the glance it stored.
    public static let clearKey = "pofuduk.watchGlance.clear"
    /// Older than this → nothing is shown (the iPhone's `CachedWeatherRepository.maxStaleAge`).
    public static let maxStaleAge: TimeInterval = 6 * 3600
    public static let appleLegalPage = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!
    public static let disclaimer = "Tahminler bilgilendirme amaçlıdır ve kesinlik garanti edilmez."
    /// Nothing has been stored yet (the watch fetches by itself when it is opened).
    public static let noDataMessage = "Pofuduk'u aç."
    public static let expiredMessage = "Güncel veri yok. Pofuduk'u aç."

    public var schemaVersion: Int
    public var placeName: String
    /// "Yaklaşık konum" / "Son bilinen konum" when the place isn't a GPS or chosen one.
    public var locationNote: String?
    public var timeZoneIdentifier: String

    public var temperature: Double
    public var condition: WeatherCondition
    public var isDay: Bool
    public var theme: WeatherTheme
    public var mood: CharacterMood
    public var low: Double?
    public var high: Double?
    /// Short Turkish text: today's range and the precipitation outlook. Wording of the iPhone briefing.
    public var summary: String

    /// When the summary was written (decides "today").
    public var generatedAt: Date
    public var retrievedAt: Date
    public var expiresAt: Date

    public var source: WeatherDataSource
    public var crossCheckSource: WeatherDataSource?
    /// Only set when Apple Weather data is shown (forecast or cross-check).
    public var attribution: WatchAppleAttribution?

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? .current }
    public var isDemo: Bool { source == .demo }

    // MARK: - Freshness

    /// Fresh = inside the forecast's window on the same local day. Stale = older, up to 6 hours, same day.
    /// Expired = over 6 hours old or a new day started (the summary says "bugün").
    public func freshness(at now: Date) -> WatchFreshness {
        if now.timeIntervalSince(retrievedAt) >= Self.maxStaleAge { return .expired }
        if MorningBriefingEngine.dayKey(now, timeZone: timeZone) != MorningBriefingEngine.dayKey(generatedAt, timeZone: timeZone) {
            return .expired
        }
        return now < expiresAt ? .fresh : .stale
    }

    /// Temperature, condition and summary are shown (fresh or stale, never expired).
    public func showsWeather(at now: Date) -> Bool { freshness(at: now) != .expired }

    /// "Güncelleme: 14.30" · "Eski veri · 11.40 itibarıyla" · "Güncel veri yok"
    public func freshnessLine(at now: Date) -> String {
        let clock = TurkishFormatting.clockTime(retrievedAt, timeZone: timeZone)
        switch freshness(at: now) {
        case .fresh: return "Güncelleme: \(clock)"
        case .stale: return "Eski veri · \(clock) itibarıyla"
        case .expired: return "Güncel veri yok"
        }
    }

    // MARK: - Texts

    /// "Güneşli", "Parçalı bulutlu", "Çisentili"
    public var conditionTitle: String {
        let name = TurkishFormatting.conditionName(condition, isDay: isDay)
        return name.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + name.dropFirst()
    }

    /// One reading for VoiceOver. Says when the data is old, and never presents it as live.
    public func accessibilityLabel(at now: Date) -> String {
        let clock = TurkishFormatting.clockTime(retrievedAt, timeZone: timeZone)
        let demo = isDemo ? "Örnek veri. " : ""
        let place = placeName + (locationNote.map { ". \($0)" } ?? "")
        let temp = TurkishFormatting.temperature(temperature)
        let name = TurkishFormatting.conditionName(condition, isDay: isDay)
        switch freshness(at: now) {
        case .expired:
            return "\(place). \(Self.expiredMessage)"
        case .fresh:
            return "\(demo)\(place). Şu an \(temp), hava \(name). \(summary) Güncelleme saati \(clock)."
        case .stale:
            return "\(demo)\(place). Eski veri, saat \(clock) itibarıyla. O saatte \(temp), hava \(name). \(summary)"
        }
    }

    // MARK: - Sources

    /// Same attribution rules as the iPhone's source footer: the forecast source, then the cross-check.
    public func sourceCredits() -> [WatchSourceCredit] {
        var credits: [WatchSourceCredit] = []
        switch source {
        case .appleWeather:
            credits.append(WatchSourceCredit(kind: .appleWeather, text: "Hava verisi: Apple Weather", url: appleURL))
        case .weatherAPI:
            credits.append(WatchSourceCredit(kind: .weatherAPI, text: "Powered by WeatherAPI.com",
                                             url: URL(string: "https://www.weatherapi.com/")))
        case .openMeteo:
            credits.append(WatchSourceCredit(kind: .openMeteo, text: "Hava verisi: Open-Meteo.com (CC BY 4.0)", url: Self.openMeteoURL))
        case .demo:
            credits.append(WatchSourceCredit(kind: .demo, text: "Kaynak: \(source.attribution)", url: nil))
        }
        if let cross = crossCheckSource, cross != source {
            switch cross {
            case .appleWeather:
                credits.append(WatchSourceCredit(kind: .appleWeather, text: "Anlık durum doğrulaması: Apple Weather", url: appleURL))
            case .openMeteo:
                credits.append(WatchSourceCredit(kind: .openMeteo, text: "Yağış kontrolü: Open-Meteo.com (CC BY 4.0)", url: Self.openMeteoURL))
            default: break
            }
        }
        return credits
    }

    private static let openMeteoURL = URL(string: "https://open-meteo.com/")
    private var appleURL: URL { attribution?.legalPageURL ?? Self.appleLegalPage }

    // MARK: - Transport

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> WatchGlance {
        struct Header: Decodable { var schemaVersion: Int }
        let header = try JSONDecoder().decode(Header.self, from: data)
        guard header.schemaVersion == currentSchemaVersion else { throw WatchGlanceError.unsupportedSchema(header.schemaVersion) }
        return try JSONDecoder().decode(WatchGlance.self, from: data)
    }
}

/// Builds a `WatchGlance` from a snapshot. All numbers and statements come from the same engines as the iPhone
/// briefing, so the watch never says anything the phone would not.
public enum WatchGlanceBuilder {
    public static func make(snapshot: WeatherSnapshot, now: Date,
                            engine: WeatherSummaryEngine = WeatherSummaryEngine(),
                            attribution: WatchAppleAttribution? = nil) -> WatchGlance {
        let analysis = engine.analyze(snapshot, now: now)
        let personality = CharacterPersonalityEngine()
        let usesApple = snapshot.source == .appleWeather || snapshot.crossCheckSource == .appleWeather
        // Same rule as the briefing: a likely thunderstorm later today makes the look serious.
        let mood: CharacterMood = analysis.outlookTheme == .stormy ? .warning : personality.restingMood(for: analysis.theme)

        return WatchGlance(
            schemaVersion: WatchGlance.currentSchemaVersion,
            placeName: snapshot.place.displayName,
            locationNote: locationNote(snapshot.place.source),
            timeZoneIdentifier: snapshot.place.timeZoneIdentifier,
            temperature: snapshot.current.temperature,
            condition: snapshot.current.condition,
            isDay: snapshot.current.isDay,
            theme: analysis.theme,
            mood: mood,
            low: analysis.minTemperature,
            high: analysis.maxTemperature,
            summary: summary(for: analysis, personality: personality),
            generatedAt: now,
            retrievedAt: snapshot.retrievedAt,
            expiresAt: snapshot.expiresAt,
            source: snapshot.source,
            crossCheckSource: snapshot.crossCheckSource,
            attribution: usesApple ? attribution : nil
        )
    }

    static func locationNote(_ source: LocationSource) -> String? {
        switch source {
        case .ipApproximate: return "Yaklaşık konum"
        case .lastKnown: return "Son bilinen konum"
        case .gps, .manual, .demo: return nil
        }
    }

    /// Range of the day (as the briefing tells it for this part of the day) + the first precipitation sentence.
    static func summary(for a: WeatherAnalysis, personality: CharacterPersonalityEngine) -> String {
        var parts: [String] = []
        if let range = personality.rangeSentence(a) { parts.append(range) }
        if let rain = precipitationSentence(a, personality: personality) { parts.append(rain) }
        return parts.joined(separator: " ")
    }

    private static func precipitationSentence(_ a: WeatherAnalysis, personality: CharacterPersonalityEngine) -> String? {
        // "Possible" precipitation: the briefing adds a second sentence ("Kesin değil…"); the watch keeps the first part.
        // While something is falling the briefing says that first, and so does the watch.
        if let p = a.precipitation, !p.isLikely,
           CharacterPersonalityEngine.precipitationNoun(a.current.condition) == nil {
            let noun: String
            switch p.kind {
            case .rain: noun = "yağmur"
            case .snow: noun = "kar"
            case .sleet: noun = "karla karışık yağmur"
            case .thunderstorm: noun = "gök gürültülü sağanak"
            case .hail: noun = "dolu"
            }
            let probability = p.maxProbability.map { " yüzde \($0) civarında" } ?? ""
            let when = p.start <= a.analyzedAt
                ? "Önümüzdeki saatlerde"
                : "Saat \(TurkishFormatting.clockTime(p.start, timeZone: a.place.timeZone)) sonrasında"
            return "\(when) \(noun) ihtimali\(probability)."
        }
        return personality.precipitationSentences(a, umbrellaFollows: false).first
    }
}
