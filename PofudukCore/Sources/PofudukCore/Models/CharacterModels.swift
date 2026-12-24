import Foundation

/// Behavioural state of the character. Independent from rendering technology.
public enum CharacterMood: String, Codable, Sendable, CaseIterable {
    case idle, speaking, listening, thinking, happy, surprised, warning, sad, sleeping, celebrating, error
}

/// Weather-driven look (accessories + ambient effects).
public enum WeatherTheme: String, Codable, Sendable, CaseIterable {
    case sunny, rainy, stormy, snowy, cloudy, windy, night

    public var accessibilityDescription: String {
        switch self {
        case .sunny: return "Güneş gözlüklü, mutlu Pofuduk"
        case .rainy: return "Küçük şemsiyesiyle Pofuduk"
        case .stormy: return "Başında minik şemsiyesiyle, biraz ürkek Pofuduk"
        case .snowy: return "Atkı takmış Pofuduk"
        case .cloudy: return "Sakin Pofuduk"
        case .windy: return "Rüzgârda uçurtma uçuran Pofuduk"
        case .night: return "Gece modunda Pofuduk"
        }
    }
}

/// Everything a renderer needs. Rendering (SwiftUI today, Rive later) consumes only this value.
public struct CharacterAppearance: Equatable, Sendable {
    public var mood: CharacterMood
    public var theme: WeatherTheme
    public var isMorningGreeting: Bool
    /// Word being spoken right now (drives the mouth while speaking; nil = generic talking motion).
    public var speechCue: SpokenWordCue?
    /// Fun reaction to a tap (glasses toss, umbrella play, dance + giggle).
    public var tapReaction: TapReactionPlayback?

    public init(mood: CharacterMood, theme: WeatherTheme, isMorningGreeting: Bool = false,
                speechCue: SpokenWordCue? = nil, tapReaction: TapReactionPlayback? = nil) {
        self.mood = mood
        self.theme = theme
        self.isMorningGreeting = isMorningGreeting
        self.speechCue = speechCue
        self.tapReaction = tapReaction
    }

    /// Sunny look wears sunglasses, except while asleep or showing an error.
    public static func wearsSunglasses(theme: WeatherTheme, mood: CharacterMood) -> Bool {
        theme == .sunny && mood != .sleeping && mood != .error
    }

    public var wearsSunglasses: Bool { Self.wearsSunglasses(theme: theme, mood: mood) }
}

public enum PersonalityStyle: String, Codable, Sendable, CaseIterable {
    case friendly, playful, calm
}

public enum BriefingLength: String, Codable, Sendable, CaseIterable {
    case short, detailed
}

/// What the button under an answer does.
public enum BriefingAction: Equatable, Sendable {
    /// Opens "Önümüzdeki Günlerde Hava Nasıl?" for this place (nil = the place on the home screen).
    case openLongRange(Place?)

    public var title: String {
        switch self {
        case .openLongRange: return "Önümüzdeki Günlerde Hava Nasıl?"
        }
    }
}

/// A spoken message. `sentences` are exactly what is spoken and exactly what subtitles show.
public struct Briefing: Equatable, Sendable {
    public var sentences: [String]
    /// Mood the character should show when not actively speaking.
    public var restingMood: CharacterMood
    public var theme: WeatherTheme
    /// Short advice bullets for the advice section (all derived from data).
    public var advice: [String]
    /// Parts told after this one, in order: a long report is read in sections, not in one go.
    public var followUps: [Briefing]
    /// A button shown with the answer ("Önümüzdeki Günlerde Hava Nasıl?"); nil for most answers.
    public var action: BriefingAction?
    /// Set while the first sentence says who he is ("Ben Pofuduk"): what it says once he is known (`IntroductionStore`).
    public var greetingOnceKnown: String?

    public init(sentences: [String], restingMood: CharacterMood, theme: WeatherTheme, advice: [String] = [],
                followUps: [Briefing] = [], action: BriefingAction? = nil, greetingOnceKnown: String? = nil) {
        self.sentences = sentences
        self.restingMood = restingMood
        self.theme = theme
        self.advice = advice
        self.followUps = followUps
        self.action = action
        self.greetingOnceKnown = greetingOnceKnown
    }

    public var introduces: Bool { greetingOnceKnown != nil }

    /// The same message for someone who knows him.
    public var onceKnown: Briefing {
        guard let greetingOnceKnown, !sentences.isEmpty else { return self }
        var known = self
        known.sentences[0] = greetingOnceKnown
        known.greetingOnceKnown = nil
        return known
    }

    /// Everything that will be said, follow-ups included, so the whole text can be read again.
    public var fullText: String { ([sentences] + followUps.map(\.sentences)).flatMap { $0 }.joined(separator: " ") }
}
