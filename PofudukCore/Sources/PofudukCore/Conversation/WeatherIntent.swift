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
    case morning, noon, afternoon, evening
    /// Goes on after midnight, until the `smallHours` of the next day are over.
    case night
    case hour(Int)
    /// "Gece saat 2'de": one of the `smallHours` of the night that begins on the day.
    case nightHour(Int)

    /// After midnight, before morning.
    static let smallHours = 0...5

    /// Local hours covered (inclusive).
    public var hours: ClosedRange<Int> {
        switch self {
        case .morning: return 6...11
        case .noon: return 11...14
        case .afternoon: return 12...17
        case .evening: return 18...22
        case .night: return 21...23
        case .hour(let h), .nightHour(let h): return h...h
        }
    }
}

public enum WeatherTopic: String, Equatable, Sendable {
    case overview, rain, rainTiming, umbrella, temperature, wind, uv, clothing, goingOut, travel
    /// "Kar var mı?", "Kar ne zaman yağacak?": about snow, never answered with the rain talk. Without a day named it
    /// looks at the coming days (`ResolvedQuery.looksAhead`).
    case snow
    /// "Ne zaman güneşli günler olacak?", "Yarın hava güneşli mi?": sun and clear sky (not sunrise: that is `sun`).
    case sunny
    /// "Dolu ne zaman yağacak?", "Dolu var mı?": looks for hail in the forecast first (`WeatherCondition.hail`, Apple
    /// Weather only); where it shows none, it is answered from the thunderstorms hail comes with and says so. Never
    /// answered with the rain talk. Without a day named it looks at the coming days.
    case hail
    /// "Gök gürültüsü olacak mı?", "Yıldırım düşer mi?": the thunderstorms of the forecast, with the same look ahead.
    case thunder
    /// "Detaylı hava analizini anlat.": the long-range report, told in sections.
    case longRange
    /// Answered from data the forecast already has: "Hava kaç gibi hissettirecek?", "Nem kaç?", "Gün batımı kaçta?", "Sis var mı?".
    case feelsLike, humidity, sun, fog
    /// Not about the weather: answered without a forecast and never kept as conversation context.
    case greeting, thanks
    /// Nothing in the question could be matched: said so, never answered with a guessed overview.
    case unknown

    public var isSmallTalk: Bool { self == .greeting || self == .thanks || self == .unknown }

    /// Questions about when something will happen: with no day named they look at the coming days, and "ne zaman" does
    /// not keep the day of the conversation ("Yarın hava nasıl?" → "Kar ne zaman yağacak?").
    var looksAheadWhenUndated: Bool { self == .snow || self == .sunny || self == .hail || self == .thunder }
}

/// What a time without a day stands for once it is over today; the engine knows the clock, the parser does not.
public enum LaterTime: Equatable, Sendable {
    /// "Bugün saat 8'de": the evening's eight.
    case evening
    /// "Saat 8'de": the evening's, and after that tomorrow morning's.
    case eveningOrTomorrow
    /// "Sabah", "sabah 9'dan akşam 6'ya kadar": tomorrow's when it is asked in the evening.
    case tomorrow
    /// "Sabah 6'ya kadar": the night when it is asked in the evening.
    case tonight
}

/// Parsed from one utterance. `nil` fields mean "not mentioned" (may be inherited from context).
public struct WeatherIntent: Equatable, Sendable {
    public var topic: WeatherTopic
    public var date: DateReference?
    public var dayPart: DayPart?
    /// Province mentioned in the query (resolved against the offline province list).
    public var province: TurkishProvinces.Province?
    /// A place outside the provinces, found in the offline city list ("Düsseldorf'ta hava nasıl?").
    public var namedPlace: Place?
    /// A name that looks like a place but is in no offline list ("Kadıköy'de hava nasıl?"): the app looks it up.
    public var placeMention: String?
    /// The mention is written without an apostrophe ("piknik için"): it may be no place at all.
    public var placeMentionIsGuess: Bool
    /// The question says "ne zaman".
    public var asksWhen: Bool
    /// The question says from when or until when ("akşama kadar"): the part of the day asked about before is not kept.
    public var namesSpan: Bool
    /// What is meant instead when the time asked about is over.
    public var later: LaterTime?
    public var isFollowUp: Bool
    /// False for a bare "Peki akşam?" / "Peki Ankara?": no topic word, so a follow-up keeps the previous topic.
    public var hasTopic: Bool

    public init(topic: WeatherTopic, date: DateReference? = nil, dayPart: DayPart? = nil,
                province: TurkishProvinces.Province? = nil, namedPlace: Place? = nil, placeMention: String? = nil,
                placeMentionIsGuess: Bool = false, asksWhen: Bool = false, namesSpan: Bool = false,
                later: LaterTime? = nil, isFollowUp: Bool = false, hasTopic: Bool = true) {
        self.hasTopic = hasTopic
        self.topic = topic
        self.date = date
        self.dayPart = dayPart
        self.province = province
        self.namedPlace = namedPlace
        self.placeMention = placeMention
        self.placeMentionIsGuess = placeMentionIsGuess
        self.asksWhen = asksWhen
        self.namesSpan = namesSpan
        self.later = later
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
    /// A place outside the provinces: from the city list, or found by the app for `placeMention`.
    public var namedPlace: Place?
    /// A name still to be looked up: the app answers with `namedPlace` once it is found. When it is not: a sure name is
    /// said not to be found; a guess (`placeMentionIsGuess`) is dropped and `province`/`namedPlace` (those of the
    /// conversation) stay in effect.
    public var placeMention: String?
    public var placeMentionIsGuess: Bool = false
    /// The question (or the one it follows up) named a day ("yarın", "bugün", "26 Aralık"). False: `date` is only
    /// the default, today.
    public var datePhrased: Bool = false
    /// `dayPart` comes from the question before, not from this one.
    public var dayPartInherited: Bool = false
    /// As in `WeatherIntent`, for the time in effect.
    public var later: LaterTime?

    /// No day and no hours were named ("Kar ne zaman yağacak?"): the answer looks at the coming days.
    public var looksAhead: Bool { !datePhrased && dayPart == nil }
}
