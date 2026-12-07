import Foundation

/// "Pofuduk Meteoroloji Bilgi Yarışması": the five levels, in the fixed order of a game.
public enum QuizDifficulty: String, Codable, CaseIterable, Sendable {
    case veryEasy, easy, medium, hard, final

    /// Which questions of a game (1–15) come from this level.
    public var questionNumbers: ClosedRange<Int> {
        switch self {
        case .veryEasy: return 1...3
        case .easy: return 4...7
        case .medium: return 8...11
        case .hard: return 12...14
        case .final: return 15...15
        }
    }

    public var questionsPerGame: Int { questionNumbers.count }

    /// How many questions the level's file holds.
    public var poolSize: Int {
        switch self {
        case .veryEasy: return 50
        case .easy: return 40
        case .medium: return 35
        case .hard: return 25
        case .final: return 15
        }
    }

    /// Seconds to answer.
    public var timeLimit: TimeInterval {
        switch self {
        case .veryEasy: return 30
        case .easy: return 45
        case .medium: return 70
        case .hard: return 90
        case .final: return 120
        }
    }

    public var turkishName: String {
        switch self {
        case .veryEasy: return "Çok basit"
        case .easy: return "Basit"
        case .medium: return "Biraz zor"
        case .hard: return "Zor"
        case .final: return "Final"
        }
    }

    /// The JSON file of the level, without ".json".
    public var resourceName: String {
        switch self {
        case .veryEasy: return "quiz_very_easy"
        case .easy: return "quiz_easy"
        case .medium: return "quiz_medium"
        case .hard: return "quiz_hard"
        case .final: return "quiz_final"
        }
    }

    public static let questionsInGame = allCases.reduce(0) { $0 + $1.questionsPerGame }
    public static let bankSize = allCases.reduce(0) { $0 + $1.poolSize }
}

/// One of the four options of a question. `id` stays with the text when the options are shuffled.
public struct QuizAnswer: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

public struct QuizQuestion: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let difficultyLevel: QuizDifficulty
    public let topic: String
    public let question: String
    public var options: [QuizAnswer]
    public let correctOptionId: String
    public let explanation: String
    public let sourceName: String
    public let sourceURL: String

    public init(id: String, difficultyLevel: QuizDifficulty, topic: String, question: String, options: [QuizAnswer],
                correctOptionId: String, explanation: String, sourceName: String, sourceURL: String) {
        self.id = id
        self.difficultyLevel = difficultyLevel
        self.topic = topic
        self.question = question
        self.options = options
        self.correctOptionId = correctOptionId
        self.explanation = explanation
        self.sourceName = sourceName
        self.sourceURL = sourceURL
    }

    public var correctAnswer: QuizAnswer? { options.first { $0.id == correctOptionId } }
    /// nil for anything that is not a web address.
    public var sourceLink: URL? {
        guard let url = URL(string: sourceURL), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}

/// Random numbers for choosing questions: the system's by default, repeatable with a seed (tests).
public struct QuizRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64?

    public init(seed: UInt64? = nil) { state = seed }

    public mutating func next() -> UInt64 {
        guard var s = state else {
            var system = SystemRandomNumberGenerator()
            return system.next()
        }
        // SplitMix64.
        s &+= 0x9E37_79B9_7F4A_7C15
        state = s
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
