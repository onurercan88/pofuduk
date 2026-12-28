import Foundation

public enum DateReference: Equatable, Sendable {
    case today, tomorrow
    case inDays(Int)
    case weekend
    /// Calendar weekday (1 = Sunday … 7 = Saturday); the next occurrence, today included.
    case weekday(Int)
    /// "Haftaya cuma", "bir sonraki cuma": the one of next week.
    case weekdayNextWeek(Int)
    /// "26 Aralık", or "ayın 26'sı" (no month): the next such day, today included.
    case calendarDay(month: Int?, day: Int)
    /// "Pazara kadar", "perşembeden sonra", "cumadan pazara kadar"; nil: from today, as far as the forecast goes.
    indirect case days(from: DayBound?, to: DayBound?)
    /// "Cuma mı cumartesi mi?", "bugün ve yarın": two days, told one after the other.
    indirect case both(DateReference, DateReference)
}

/// Where the days asked about begin or end: "cumaya kadar" has the Friday in it, "cumadan önce" has not.
public struct DayBound: Equatable, Sendable {
    public var day: DateReference
    public var isIncluded: Bool

    public init(_ day: DateReference, isIncluded: Bool = true) {
        self.day = day
        self.isIncluded = isIncluded
    }
}

public enum DayPart: Equatable, Sendable {
    case morning, noon, afternoon, evening
    /// Goes on after midnight, until the `smallHours` of the next day are over.
    case night
    case hour(Int)
    /// "Gece saat 2'de": one of the `smallHours` of the night that begins on the day.
    case nightHour(Int)
    /// "13 ile 16 arası", counted as in `span`. From 0 it is an "until" ("akşama kadar"), up to 24 or 30 an "after"
    /// ("saat 14'ten sonra").
    case span(Int, Int)

    /// After midnight, before morning.
    static let smallHours = 0...5

    /// Past midnight "yarın" may be either day: an answer calls the next day by its name then ("Pazar").
    static func namesTomorrow(at now: Date, calendar: Calendar) -> Bool {
        smallHours.contains(calendar.component(.hour, from: now))
    }

    /// "Bugün", "Yarın", "Cumartesi", "Haftaya Pazar": what an answer calls the day so many days from now.
    static func nameOfDay(_ offset: Int, from now: Date, calendar: Calendar) -> String {
        if offset == 0 { return "Bugün" }
        if offset == 1, !namesTomorrow(at: now, calendar: calendar) { return "Yarın" }
        let today = calendar.component(.weekday, from: now)
        let name = TurkishFormatting.weekdayNames[((today - 1 + offset) % 7 + 7) % 7]
        guard offset >= 7, let day = calendar.date(byAdding: .day, value: offset, to: now) else { return name }
        // The week begins on Monday: on a Sunday "haftaya pazartesi" is the next day, not the Monday after.
        let endOfNextWeek = 13 - (today + 5) % 7
        return offset <= endOfNextWeek ? "Haftaya " + name : TurkishFormatting.longDate(day, timeZone: calendar.timeZone)
    }

    /// `span`, by the name of the part when it is the night.
    static func hours(_ from: Int, _ to: Int) -> DayPart { from..<to == night.span ? .night : .span(from, to) }

    /// An hour said without its half of the day, after a question about the evening or the night: "Peki 9'da?" is 21.00,
    /// and after "bu gece" "peki 2'de?" is two at night. Nil when it does not fall into it.
    func inTheEvening(of before: DayPart) -> DayPart? {
        let earlier = before.span, own = span, night = DayPart.night.span
        guard earlier.lowerBound >= LaterTime.eveningHour else { return nil }
        let evening = earlier.upperBound <= 24 ? LaterTime.eveningHour..<25
            : min(earlier.lowerBound, night.lowerBound)..<night.upperBound
        // "9'a kadar"
        if own.lowerBound == 0, own.count > 1 { return evening.contains(own.upperBound + 11) ? .span(0, own.upperBound + 12) : nil }
        let from = own.lowerBound + 12
        guard evening.contains(from) else { return nil }
        if own.count == 1 { return from < 24 ? .hour(from) : .nightHour(from - 24) }
        // "9'dan sonra" goes on to midnight, or through the night.
        if own.upperBound == 24 { return .span(from, from < night.lowerBound ? 24 : night.upperBound) }
        return .hours(from, own.upperBound + 12)
    }

    /// The local hours covered, counted from the day's midnight: those of the next day go on from 24.
    public var span: Range<Int> {
        switch self {
        case .morning: return 6..<12
        case .noon: return 11..<15
        case .afternoon: return 12..<18
        case .evening: return 18..<23
        case .night: return 21..<30
        case .hour(let h): return h..<(h + 1)
        case .nightHour(let h): return (h + 24)..<(h + 25)
        case .span(let from, let to): return from..<to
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
    /// "Bugün saat 8'de": the evening's eight. `minute`: "8 buçukta" is still to come at twenty past.
    case evening(minute: Int = 0)
    /// "Saat 8'de": the next time the clock shows it (12 hours on); "akşama kadar": until the next evening (24).
    case next(every: Int, minute: Int = 0)
    /// "Sabah": tomorrow's when it is asked at this hour or later.
    case tomorrow(from: Int)
    /// "3 saat sonra": whatever the hour then is.
    case fromNow(minutes: Int)

    /// From 18.00 on nobody asks about this morning.
    static let eveningHour = 18
}

/// A time asked about since the day was last named.
public struct EarlierTime: Equatable, Sendable {
    public var part: DayPart
    public var later: LaterTime?

    /// "3 saat sonra"; nil for "3 saat içinde" and for times that are not counted from now.
    var minutesToTheHour: Int? {
        guard part.span.count == 1, case .fromNow(let minutes)? = later else { return nil }
        return minutes
    }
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
    /// What is meant instead when the time asked about is over.
    public var later: LaterTime?
    /// "3 saat boyunca dışarıdayız": how long it takes; the hours from now on only when no other time is talked about.
    public var isLength: Bool
    public var isFollowUp: Bool
    /// False for a bare "Peki akşam?" / "Peki Ankara?": no topic word, so a follow-up keeps the previous topic.
    public var hasTopic: Bool

    public init(topic: WeatherTopic, date: DateReference? = nil, dayPart: DayPart? = nil,
                province: TurkishProvinces.Province? = nil, namedPlace: Place? = nil, placeMention: String? = nil,
                placeMentionIsGuess: Bool = false, asksWhen: Bool = false, later: LaterTime? = nil,
                isLength: Bool = false, isFollowUp: Bool = false, hasTopic: Bool = true) {
        self.hasTopic = hasTopic
        self.topic = topic
        self.date = date
        self.dayPart = dayPart
        self.province = province
        self.namedPlace = namedPlace
        self.placeMention = placeMention
        self.placeMentionIsGuess = placeMentionIsGuess
        self.asksWhen = asksWhen
        self.later = later
        self.isLength = isLength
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
    /// "Sabah yağmur var mı?" → "Peki öğlen?" in the evening: both are tomorrow's.
    public var earlier: [EarlierTime] = []

    /// The day of a trip: "48 saat sonra Ankara'ya gidiyorum" is the day after tomorrow's, and so is "Peki akşam?" after it.
    public func tripDate(now: Date, timeZone: TimeZone) -> DateReference {
        let times = earlier + (dayPart.map { [EarlierTime(part: $0, later: later)] } ?? [])
        guard date == .today, let minutes = times.compactMap(\.minutesToTheHour).last else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = calendar.days(from: now, to: now.addingTimeInterval(Double(minutes) * 60))
        return days == 0 ? .today : .inDays(days)
    }

    /// Another day than today, or a time of it that is not just "the next hours".
    var namesOtherTime: Bool {
        guard date == .today, let dayPart else { return date != .today }
        if case .fromNow? = later { return dayPart.span.count == 1 }
        return true
    }

    /// No day and no hours were named ("Kar ne zaman yağacak?"): the answer looks at the coming days.
    public var looksAhead: Bool { !datePhrased && dayPart == nil }

    /// Cannot be answered without the user's current place: none is named. A trip only compares with it.
    public var needsCurrentPlace: Bool { province == nil && namedPlace == nil && topic != .travel && !topic.isSmallTalk }
}
