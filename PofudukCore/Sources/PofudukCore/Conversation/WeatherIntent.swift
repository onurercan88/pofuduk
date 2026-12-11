import Foundation

public enum DateReference: Equatable, Sendable {
    case today, tomorrow
    case inDays(Int)
    case weekend
    /// Calendar weekday (1 = Sunday … 7 = Saturday); the next occurrence, today included.
    case weekday(Int)
    /// "26 Aralık", or "ayın 26'sı" (no month): the next such day, today included.
    case calendarDay(month: Int?, day: Int)
}

public enum DayPart: Equatable, Sendable {
    case morning, noon, afternoon, evening, night
    case hour(Int)

    /// Local hours covered (inclusive).
    public var hours: ClosedRange<Int> {
        switch self {
        case .morning: return 6...11
        case .noon: return 11...14
        case .afternoon: return 12...17
        case .evening: return 18...22
        case .night: return 21...23
        case .hour(let h): return h...h
        }
    }
}

public enum WeatherTopic: String, Equatable, Sendable {
    case overview, rain, rainTiming, umbrella, temperature, wind, uv, clothing, goingOut, travel
    /// "Detaylı hava analizini anlat.": the long-range report, told in sections.
    case longRange
    /// Answered from data the forecast already has: "Hava kaç gibi hissettirecek?", "Nem kaç?", "Gün batımı kaçta?", "Sis var mı?".
    case feelsLike, humidity, sun, fog
    /// Not about the weather: answered without a forecast and never kept as conversation context.
    case greeting, thanks
    /// Nothing in the question could be matched: said so, never answered with a guessed overview.
    case unknown

    public var isSmallTalk: Bool { self == .greeting || self == .thanks || self == .unknown }
}

/// Parsed from one utterance. `nil` fields mean "not mentioned" (may be inherited from context).
public struct WeatherIntent: Equatable, Sendable {
    public var topic: WeatherTopic
    public var date: DateReference?
    public var dayPart: DayPart?
    /// Province mentioned in the query (resolved against the offline province list).
    public var province: TurkishProvinces.Province?
    public var isFollowUp: Bool
    /// False for a bare "Peki akşam?" / "Peki Ankara?": no topic word, so a follow-up keeps the previous topic.
    public var hasTopic: Bool

    public init(topic: WeatherTopic, date: DateReference? = nil, dayPart: DayPart? = nil,
                province: TurkishProvinces.Province? = nil, isFollowUp: Bool = false, hasTopic: Bool = true) {
        self.hasTopic = hasTopic
        self.topic = topic
        self.date = date
        self.dayPart = dayPart
        self.province = province
        self.isFollowUp = isFollowUp
    }
}

/// Intent after merging with conversation context; ready to be answered.
public struct ResolvedQuery: Equatable, Sendable {
    public var topic: WeatherTopic
    public var date: DateReference
    public var dayPart: DayPart?
    /// nil = the user's current place.
    public var province: TurkishProvinces.Province?
}
