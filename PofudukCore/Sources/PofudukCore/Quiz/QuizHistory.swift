import Foundation

/// What is remembered about past games, on this device only.
public struct QuizHistory: Codable, Equatable, Sendable {
    /// Games that reached an end: successful ones and reset ones.
    public var completedGames = 0
    public var successfulGames = 0
    /// Ended by a wrong answer or a timeout, score back to 0.
    public var resetGames = 0
    /// Best score of a successful game.
    public var bestScore = 0
    public var totalCorrect = 0
    public var totalWrong = 0
    public var timedOutQuestions = 0
    public var jokersUsed = 0
    public var bestPercentage = 0
    public var lastPlayedAt: Date?
    /// Questions answered wrong or not in time, newest first.
    public var missedQuestionIds: [String] = []
    /// Questions already asked, oldest first (used to ask new ones first).
    public var seenQuestionIds: [String] = []

    public init() {}

    public mutating func apply(_ event: QuizEvent, at now: Date) {
        switch event {
        case .questionShown(let id):
            seenQuestionIds.removeAll { $0 == id }
            seenQuestionIds.append(id)
            lastPlayedAt = now
        case .jokerUsed:
            jokersUsed += 1
        case .answeredCorrectly:
            totalCorrect += 1
        case .answeredWrongly(let id):
            totalWrong += 1
            miss(id)
        case .timedOut(let id):
            timedOutQuestions += 1
            miss(id)
        case .finished(let result):
            completedGames += 1
            if result.isSuccess {
                successfulGames += 1
                bestScore = max(bestScore, result.score)
            } else {
                resetGames += 1
            }
            bestPercentage = max(bestPercentage, result.percentage)
            lastPlayedAt = now
        }
    }

    public mutating func forget(_ ids: Set<String>) {
        seenQuestionIds.removeAll { ids.contains($0) }
    }

    private mutating func miss(_ id: String) {
        missedQuestionIds.removeAll { $0 == id }
        missedQuestionIds.insert(id, at: 0)
    }
}

public protocol QuizHistoryStore: Sendable {
    func load() -> QuizHistory
    func save(_ history: QuizHistory)
    func clear()
}

public final class UserDefaultsQuizHistoryStore: QuizHistoryStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "pofuduk.quizHistory"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> QuizHistory {
        guard let data = defaults.data(forKey: key),
              let history = try? JSONDecoder().decode(QuizHistory.self, from: data) else { return QuizHistory() }
        return history
    }

    public func save(_ history: QuizHistory) {
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
    }

    public func clear() { defaults.removeObject(forKey: key) }
}

/// Keeps the stored history up to date with what happens in a game.
public struct QuizHistoryManager: Sendable {
    private let store: QuizHistoryStore

    public init(store: QuizHistoryStore) { self.store = store }

    public var history: QuizHistory { store.load() }

    public func record(_ events: [QuizEvent], at now: Date) {
        guard !events.isEmpty else { return }
        var history = store.load()
        events.forEach { history.apply($0, at: now) }
        store.save(history)
    }

    public func forget(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        var history = store.load()
        history.forget(ids)
        store.save(history)
    }

    public func reset() { store.clear() }
}
