import Foundation

/// Points of the quiz. A right answer adds the level's points at once; a wrong answer or running out of time
/// takes the whole round's points away. The joker changes nothing here.
public enum QuizScoringEngine {
    public static func points(for level: QuizDifficulty) -> Int {
        switch level {
        case .veryEasy: return 100
        case .easy: return 200
        case .medium: return 400
        case .hard: return 800
        case .final: return 2000
        }
    }

    /// 7.100: every question of a game answered right.
    public static let maximumScore = QuizDifficulty.allCases.reduce(0) { $0 + points(for: $1) * $1.questionsPerGame }

    public static func score(_ current: Int, afterCorrect level: QuizDifficulty) -> Int {
        current + points(for: level)
    }

    /// The round's score after a wrong answer or a timeout.
    public static let scoreAfterFailure = 0

    /// Right answers out of the 15 of a game, as a whole percent.
    public static func percentage(correct: Int) -> Int {
        Int((Double(correct) / Double(QuizDifficulty.questionsInGame) * 100).rounded())
    }
}
