import Foundation

/// How a game ended.
public struct QuizResult: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case success, wrongAnswer, timedOut
    }

    public let outcome: Outcome
    /// 7.100 after a success, 0 otherwise.
    public let score: Int
    public let correctCount: Int
    /// From the first question appearing to the last answer.
    public let duration: TimeInterval
    public let jokerUsed: Bool
    /// The question the game ended on (1–15).
    public let questionNumber: Int

    public init(outcome: Outcome, score: Int, correctCount: Int, duration: TimeInterval, jokerUsed: Bool,
                questionNumber: Int) {
        self.outcome = outcome
        self.score = score
        self.correctCount = correctCount
        self.duration = duration
        self.jokerUsed = jokerUsed
        self.questionNumber = questionNumber
    }

    public var isSuccess: Bool { outcome == .success }
    public var percentage: Int { QuizScoringEngine.percentage(correct: correctCount) }
}

/// What the result screen says.
public struct QuizResultViewModel: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let title: String
        public let value: String
        public var id: String { title }

        public init(title: String, value: String) {
            self.title = title
            self.value = value
        }
    }

    public let result: QuizResult

    public init(result: QuizResult) { self.result = result }

    public var title: String {
        switch result.outcome {
        case .success: return QuizTexts.championTitle
        case .wrongAnswer: return "Tur bitti"
        case .timedOut: return "Zaman doldu"
        }
    }

    public var message: String {
        switch result.outcome {
        case .success: return QuizTexts.successMessage
        case .wrongAnswer: return QuizTexts.wrongMessage
        case .timedOut: return QuizTexts.timeoutMessage
        }
    }

    public var scoreText: String { QuizTexts.number(result.score) }

    public var rows: [Row] {
        [
            Row(title: "Toplam puan", value: "\(scoreText) / \(QuizTexts.number(QuizScoringEngine.maximumScore))"),
            Row(title: "Doğru cevap", value: "\(result.correctCount) / \(QuizDifficulty.questionsInGame)"),
            Row(title: "Başarı", value: "%\(result.percentage)"),
            Row(title: "Oyun süresi", value: QuizTexts.duration(result.duration)),
            Row(title: "50/50 Joker", value: result.jokerUsed ? "Kullanıldı" : "Kullanılmadı"),
        ]
    }
}
