import Foundation

/// Something that happened in a game; the statistics are kept from these.
public enum QuizEvent: Equatable, Sendable {
    case questionShown(id: String)
    case jokerUsed
    case answeredCorrectly(id: String)
    case answeredWrongly(id: String)
    case timedOut(id: String)
    case finished(QuizResult)
}

/// One game of 15 questions: the rules as a value that changes only through its methods. Every method takes the
/// time as an argument and returns what happened (nothing = the call was not allowed).
public struct QuizSession: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// A question is waiting for its answer.
        case asking
        /// Answered right; the explanation is on screen.
        case correct(points: Int)
        /// Wrong answer or out of time: the round is over and its score is gone.
        case failed
        /// All 15 answered right.
        case completed
    }

    public let questions: [QuizQuestion]
    public private(set) var index = 0
    public private(set) var phase: Phase = .asking
    public private(set) var score = 0
    public private(set) var correctCount = 0
    public private(set) var timer: QuizTimerEngine
    public private(set) var jokerUsed = false
    /// Options the joker took away from the current question.
    public private(set) var removedOptionIds: Set<String> = []
    public private(set) var selectedOptionId: String?
    public private(set) var result: QuizResult?
    /// The time ran out while the app was in the background.
    public private(set) var expiredWhileAway = false

    private var startedAt: Date?
    private var leftAt: Date?
    /// The current question is on screen.
    private var isShown = false

    /// - Parameter questions: at least one, in playing order (`MeteorologyQuizEngine.makeGame`).
    public init(questions: [QuizQuestion]) {
        precondition(!questions.isEmpty, "a game needs questions")
        self.questions = questions
        timer = QuizTimerEngine(limit: questions[0].difficultyLevel.timeLimit)
    }

    public var current: QuizQuestion { questions[index] }
    public var number: Int { index + 1 }
    public var isLastQuestion: Bool { index == questions.count - 1 }
    public var isFinalQuestion: Bool { current.difficultyLevel == .final }
    public var visibleOptions: [QuizAnswer] { current.options.filter { !removedOptionIds.contains($0.id) } }
    public var canUseJoker: Bool { phase == .asking && !jokerUsed && isShown }
    /// The question is on screen and being read: its countdown has not started yet.
    public var isCountdownWaiting: Bool { phase == .asking && isShown && timer.startedAt == nil }

    /// The question is on screen: its countdown starts (calling this again does not restart it).
    /// - Parameter beingRead: it is about to be read aloud, so the countdown waits for `startCountdown`.
    public mutating func questionAppeared(at now: Date, beingRead: Bool = false) -> [QuizEvent] {
        guard phase == .asking, !isShown else { return [] }
        isShown = true
        if startedAt == nil { startedAt = now }
        if !beingRead { startCountdown(at: now) }
        return [.questionShown(id: current.id)]
    }

    /// The reading is over (finished, stopped or interrupted). Answering, the joker and leaving the app also end
    /// the wait. Only the first call for a question starts the countdown.
    public mutating func startCountdown(at now: Date) {
        guard phase == .asking, isShown else { return }
        timer.start(at: now)
    }

    /// One answer per question. After the time is up it counts as a timeout, whatever was chosen.
    public mutating func answer(_ optionId: String, at now: Date) -> [QuizEvent] {
        guard phase == .asking, isShown, visibleOptions.contains(where: { $0.id == optionId }) else { return [] }
        startCountdown(at: now)
        if timer.isExpired(at: now) { return fail(.timedOut, at: now) }
        selectedOptionId = optionId
        guard optionId == current.correctOptionId else { return fail(.wrongAnswer, at: now) }
        timer.stop(at: now)
        let earned = QuizScoringEngine.points(for: current.difficultyLevel)
        score = QuizScoringEngine.score(score, afterCorrect: current.difficultyLevel)
        correctCount += 1
        phase = .correct(points: earned)
        var events: [QuizEvent] = [.answeredCorrectly(id: current.id)]
        if isLastQuestion {
            let done = makeResult(.success, at: now)
            result = done
            events.append(.finished(done))
        }
        return events
    }

    /// Ends the game if the time is up.
    public mutating func tick(at now: Date) -> [QuizEvent] {
        guard phase == .asking, timer.isExpired(at: now) else { return [] }
        return fail(.timedOut, at: now)
    }

    public mutating func useJoker(at now: Date, using random: inout QuizRandom) -> [QuizEvent] {
        guard canUseJoker, !timer.isExpired(at: now) else { return [] }
        startCountdown(at: now)
        removedOptionIds = FiftyFiftyJokerEngine.optionsToRemove(for: current, using: &random)
        jokerUsed = true
        return [.jokerUsed]
    }

    /// From the explanation on to the next question, or to the success screen after the last one.
    public mutating func advance() {
        guard case .correct = phase else { return }
        guard !isLastQuestion else {
            phase = .completed
            return
        }
        index += 1
        timer = QuizTimerEngine(limit: current.difficultyLevel.timeLimit)
        removedOptionIds = []
        selectedOptionId = nil
        isShown = false
        phase = .asking
    }

    public mutating func appDidLeave(at now: Date) {
        // The time away counts also during the reading, which is then no time to look the answer up.
        startCountdown(at: now)
        if leftAt == nil { leftAt = now }
    }

    /// The countdown kept running in the background; if it ended there, `expiredWhileAway` says so.
    public mutating func appDidReturn(at now: Date) -> [QuizEvent] {
        defer { leftAt = nil }
        return tick(at: now)
    }

    private mutating func fail(_ outcome: QuizResult.Outcome, at now: Date) -> [QuizEvent] {
        let id = current.id
        // Whoever notices first (the running countdown or the return to the app), the screen is told the same.
        if outcome == .timedOut, let leftAt, let deadline = timer.deadline, deadline > leftAt {
            expiredWhileAway = true
        }
        timer.stop(at: now)
        score = QuizScoringEngine.scoreAfterFailure
        phase = .failed
        // A timeout noticed late (after the background) ends at the deadline.
        let done = makeResult(outcome, at: outcome == .timedOut ? min(now, timer.deadline ?? now) : now)
        result = done
        return [outcome == .timedOut ? .timedOut(id: id) : .answeredWrongly(id: id), .finished(done)]
    }

    private func makeResult(_ outcome: QuizResult.Outcome, at end: Date) -> QuizResult {
        QuizResult(outcome: outcome, score: score, correctCount: correctCount,
                   duration: max(0, end.timeIntervalSince(startedAt ?? end)), jokerUsed: jokerUsed,
                   questionNumber: number)
    }
}
