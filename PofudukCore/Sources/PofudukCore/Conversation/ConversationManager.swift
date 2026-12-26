import Foundation

/// Merges a parsed intent with conversation context (spec: WeatherIntentResolver).
/// "Yarın hava nasıl?" → "Peki yağmur var mı?" keeps "yarın"; a new date or city replaces context.
public struct WeatherIntentResolver: Sendable {
    public init() {}

    public func resolve(_ intent: WeatherIntent, context: ResolvedQuery?) -> ResolvedQuery {
        let inherit = intent.isFollowUp && context != nil
        var intent = intent
        // "Yarın pikniğe gideceğiz, hava nasıl?" → "3 saat boyunca dışarıdayız, yağar mı?": tomorrow, not the next 3 hours.
        if inherit, intent.isLength, let context, context.namesOtherTime {
            intent.date = nil
            intent.dayPart = nil
            intent.later = nil
        }
        // "Yağmur var mı?" → "Peki akşam?": the evening is asked about the rain, not about the weather in general.
        var topic = inherit && !intent.hasTopic ? context!.topic : intent.topic
        if !intent.hasTopic, intent.topic == .rainTiming {
            // "Kaçta?" asks about the rain just told; alone it asks about nothing.
            topic = !inherit ? .unknown : [.rain, .umbrella].contains(topic) ? .rainTiming : topic
        }
        // "Yarın hava nasıl?" → "Kar ne zaman yağacak?": asking when is not asking about tomorrow.
        let keepsDay = inherit && !(intent.asksWhen && topic.looksAheadWhenUndated)
        var date = intent.date ?? (keepsDay ? context!.date : .today)
        // "Cumaya kadar hava nasıl?" → "Peki akşam?": this evening. Several days are told without their hours.
        if intent.date == nil, intent.dayPart != nil, case .days = date { date = .today }
        let inheritsTime = keepsDay && intent.date == nil && intent.dayPart == nil
        var dayPart = inheritsTime ? context!.dayPart : intent.dayPart
        var later = inheritsTime ? context!.later : intent.later
        // "Yarın akşam yağmur var mı?" → "Peki 9'da?": still the evening.
        if keepsDay, intent.date == nil, case .next(every: 12, let minute)? = intent.later, let before = context!.dayPart,
           let part = intent.dayPart?.inTheEvening(of: before) {
            dayPart = part
            later = part.span.lowerBound < 24 ? .next(every: 24, minute: minute) : nil
        }
        // A place named in the question replaces the one of the conversation. A name that is only a guess does not:
        // until the app finds it, the conversation's place stays.
        let namesPlace = intent.province != nil || intent.namedPlace != nil
            || (intent.placeMention != nil && !intent.placeMentionIsGuess)
        let province = namesPlace ? intent.province : (inherit ? context!.province : nil)
        let namedPlace = namesPlace ? intent.namedPlace : (inherit ? context!.namedPlace : nil)
        let datePhrased = intent.date != nil || (keepsDay && context!.datePhrased)
        var earlier = keepsDay && intent.date == nil ? context!.earlier : []
        if keepsDay, intent.date == nil, !inheritsTime, let part = context!.dayPart {
            earlier.append(EarlierTime(part: part, later: context!.later))
        }
        return ResolvedQuery(topic: topic, date: date, dayPart: dayPart, province: province, namedPlace: namedPlace,
                             placeMention: intent.placeMention, placeMentionIsGuess: intent.placeMentionIsGuess,
                             datePhrased: datePhrased, dayPartInherited: inheritsTime && dayPart != nil,
                             later: later, earlier: earlier)
    }
}

/// Holds the short-term conversation context. Context expires after `contextLifetime`.
public struct ConversationManager: Sendable {
    public private(set) var context: ResolvedQuery?
    private var contextTime: Date?
    private let resolver = WeatherIntentResolver()
    public var contextLifetime: TimeInterval = 10 * 60

    public init() {}

    /// `timeZone`: which day of the week it is, for "yarın akşam ve pazar sabah".
    public mutating func interpret(_ text: String, now: Date, timeZone: TimeZone = .current) -> ResolvedQuery {
        if let t = contextTime, now.timeIntervalSince(t) > contextLifetime { context = nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parser = WeatherQueryParser(weekday: calendar.component(.weekday, from: now), hour: calendar.component(.hour, from: now))
        let query = resolver.resolve(parser.parse(text), context: context)
        // A greeting or an unmatched question must not wipe out what "Peki akşam?" would refer to.
        if !query.topic.isSmallTalk {
            context = query
            contextTime = now
        }
        return query
    }

    /// The app looked up the name a question mentioned: the conversation goes on with that place ("Peki yarın?").
    /// When none was found, what was in effect stays (nothing for a sure name, the earlier place for a guess).
    public mutating func resolveMention(with place: Place?) {
        guard var current = context, current.placeMention != nil else { return }
        current.placeMention = nil
        current.placeMentionIsGuess = false
        if let place {
            current.namedPlace = place
            current.province = nil
        }
        context = current
    }

    public mutating func reset() {
        context = nil
        contextTime = nil
    }
}
