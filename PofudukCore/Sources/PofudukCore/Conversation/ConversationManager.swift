import Foundation

/// Merges a parsed intent with conversation context (spec: WeatherIntentResolver).
/// "Yarın hava nasıl?" → "Peki yağmur var mı?" keeps "yarın"; a new date or city replaces context.
public struct WeatherIntentResolver: Sendable {
    public init() {}

    public func resolve(_ intent: WeatherIntent, context: ResolvedQuery?) -> ResolvedQuery {
        let inherit = intent.isFollowUp && context != nil
        // "Yağmur var mı?" → "Peki akşam?": the evening is asked about the rain, not about the weather in general.
        let topic = inherit && !intent.hasTopic ? context!.topic : intent.topic
        // "Yarın hava nasıl?" → "Kar ne zaman yağacak?": asking when is not asking about tomorrow.
        let keepsDay = inherit && !(intent.asksWhen && topic.looksAheadWhenUndated)
        let date = intent.date ?? (keepsDay ? context!.date : .today)
        let inheritsTime = keepsDay && intent.date == nil && intent.dayPart == nil && !intent.namesSpan
        let dayPart = inheritsTime ? context!.dayPart : intent.dayPart
        // A place named in the question replaces the one of the conversation. A name that is only a guess does not:
        // until the app finds it, the conversation's place stays.
        let namesPlace = intent.province != nil || intent.namedPlace != nil
            || (intent.placeMention != nil && !intent.placeMentionIsGuess)
        let province = namesPlace ? intent.province : (inherit ? context!.province : nil)
        let namedPlace = namesPlace ? intent.namedPlace : (inherit ? context!.namedPlace : nil)
        let datePhrased = intent.date != nil || (keepsDay && context!.datePhrased)
        return ResolvedQuery(topic: topic, date: date, dayPart: dayPart, province: province, namedPlace: namedPlace,
                             placeMention: intent.placeMention, placeMentionIsGuess: intent.placeMentionIsGuess,
                             datePhrased: datePhrased, dayPartInherited: inheritsTime && dayPart != nil,
                             later: inheritsTime ? context!.later : intent.later)
    }
}

/// Holds the short-term conversation context. Context expires after `contextLifetime`.
public struct ConversationManager: Sendable {
    public private(set) var context: ResolvedQuery?
    private var contextTime: Date?
    private let parser = WeatherQueryParser()
    private let resolver = WeatherIntentResolver()
    public var contextLifetime: TimeInterval = 10 * 60

    public init() {}

    public mutating func interpret(_ text: String, now: Date) -> ResolvedQuery {
        if let t = contextTime, now.timeIntervalSince(t) > contextLifetime { context = nil }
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
