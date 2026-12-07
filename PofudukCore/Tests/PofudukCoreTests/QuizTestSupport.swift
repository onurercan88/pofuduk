import Foundation
import XCTest
@testable import PofudukCore

enum QuizFixtures {
    /// A bank with the real pool sizes and made-up questions; option "b" is always the right one.
    static func bank() -> MeteorologyQuestionBank {
        let questions = QuizDifficulty.allCases.flatMap { level in
            (1...level.poolSize).map { question(level, $0) }
        }
        return try! MeteorologyQuestionBank(questions: questions)
    }

    static func question(_ level: QuizDifficulty, _ n: Int) -> QuizQuestion {
        QuizQuestion(id: "\(level.rawValue)-\(n)", difficultyLevel: level, topic: "Konu", question: "Soru \(n)?",
                     options: ["a", "b", "c", "d"].map { QuizAnswer(id: $0, text: "Seçenek \($0)") },
                     correctOptionId: "b", explanation: "Açıklama.", sourceName: "Kaynak",
                     sourceURL: "https://example.org/\(n)")
    }

    static func session(seed: UInt64 = 1, seen: [String] = []) -> QuizSession {
        var random = QuizRandom(seed: seed)
        return QuizSession(questions: MeteorologyQuizEngine(bank: bank()).makeGame(seen: seen, using: &random).questions)
    }

    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    /// Answers the first `count` questions right; the next question is on screen with its countdown running.
    /// - Returns: the game and the time it is at.
    static func session(answered count: Int, seed: UInt64 = 1) -> (QuizSession, TimeInterval) {
        var session = session(seed: seed)
        var time: TimeInterval = 0
        _ = session.questionAppeared(at: at(time))
        for _ in 0..<count {
            time += 1
            _ = session.answer(session.current.correctOptionId, at: at(time))
            session.advance()
            _ = session.questionAppeared(at: at(time))
        }
        return (session, time)
    }

    static func wrongOption(in session: QuizSession) -> String {
        session.visibleOptions.first { $0.id != session.current.correctOptionId }!.id
    }
}

final class InMemoryQuizHistoryStore: QuizHistoryStore, @unchecked Sendable {
    private var history = QuizHistory()
    func load() -> QuizHistory { history }
    func save(_ history: QuizHistory) { self.history = history }
    func clear() { history = QuizHistory() }
}
