import Foundation

/// How hard the journey is. Rahat Keşif cannot be lost and has no clock; Usta adds a fourth option, a time for each
/// question and no hints.
public struct WaterCycleTuning: Equatable, Sendable {
    /// nil: nothing can be lost.
    public var lives: Int?
    /// Seconds for each question; nil: as long as the player likes.
    public var timeLimit: TimeInterval?
    public var optionCount: Int
    public var givesHints: Bool
    /// How close a dragged piece must be let go, as a share of the scene's width.
    public var dropRadius: Double

    /// `timed: false` removes the clock (easy controls, or a screen reader that needs its own pace).
    public static func make(_ difficulty: SkyDifficulty, easyControls: Bool = false, timed: Bool = true) -> WaterCycleTuning {
        var tuning: WaterCycleTuning
        switch difficulty {
        case .easy:
            tuning = WaterCycleTuning(lives: nil, timeLimit: nil, optionCount: 3, givesHints: true, dropRadius: 0.2)
        case .adventure:
            tuning = WaterCycleTuning(lives: 3, timeLimit: nil, optionCount: 3, givesHints: true, dropRadius: 0.16)
        case .master:
            tuning = WaterCycleTuning(lives: 3, timeLimit: 20, optionCount: 4, givesHints: false, dropRadius: 0.14)
        }
        if easyControls {
            tuning.dropRadius = 0.24
            tuning.timeLimit = nil
        }
        if !timed { tuning.timeLimit = nil }
        return tuning
    }
}

public enum WaterPhase: Equatable, Sendable {
    /// Which of the options happens next?
    case question
    /// The pieces are carried to their places.
    case action
    /// What just happened; the player goes on when ready.
    case explanation
    /// The four names of the cycle, in order.
    case ordering
    case finished
}

public enum WaterOutcome: Equatable, Sendable { case completed, outOfLives }

public enum WaterEvent: Equatable, Sendable {
    case correct
    case miss(livesLeft: Int?)
    case moved
    case actionDone
    case orderStep
    case finished(WaterOutcome)
}

/// The journey: six steps of question, pieces and explanation, then the cycle put in order. Deterministic: the same
/// seed shuffles the same way, and the clock only moves through `tick(by:)`.
public struct WaterCycleEngine: Sendable {
    public static let firstTryPoints = 100
    public static let laterTryPoints = 50
    public static let movePoints = 10
    public static let orderPoints = 25
    public static let flawlessBonus = 100

    public let tuning: WaterCycleTuning
    public private(set) var stageIndex = 0
    public private(set) var phase: WaterPhase = .question
    /// The options on screen, shuffled.
    public private(set) var options: [WaterOption] = []
    /// Wrong options already tried for this question.
    public private(set) var ruledOut: Set<String> = []
    public private(set) var doneMoves: [Int] = []
    /// The four names as laid out, shuffled.
    public private(set) var orderCards: [WaterStep] = []
    public private(set) var placedSteps: [WaterStep] = []
    /// Cards already tried for the place being filled: they stay struck out, and cost nothing more.
    public private(set) var wrongCards: Set<WaterStep> = []
    public private(set) var lives: Int?
    public private(set) var mistakes = 0
    /// Questions answered right at once.
    public private(set) var firstTries = 0
    public private(set) var score = 0
    public private(set) var timeLeft: TimeInterval?
    /// Shown after a miss, until the right answer.
    public private(set) var hint: String?
    public private(set) var outcome: WaterOutcome?
    private var events: [WaterEvent] = []
    private var random: QuizRandom

    public init(tuning: WaterCycleTuning, seed: UInt64? = nil) {
        self.tuning = tuning
        lives = tuning.lives
        random = QuizRandom(seed: seed)
        startQuestion()
    }

    public var stage: WaterStage { WaterStage.allCases[stageIndex] }
    public var question: WaterQuestion { stage.question }
    public var action: WaterAction { stage.action }
    /// Steps finished, of the six and the ordering at the end.
    public var stepsDone: Int {
        if outcome == .completed { return Self.stepCount }
        switch phase {
        case .question, .action: return stageIndex
        case .explanation: return stageIndex + 1
        case .ordering: return WaterStage.allCases.count
        case .finished: return stageIndex
        }
    }
    public static var stepCount: Int { WaterStage.allCases.count + 1 }

    /// The moves that can be made now.
    public var openMoves: [WaterMove] {
        guard phase == .action else { return [] }
        let left = action.moves.filter { !doneMoves.contains($0.id) }
        return action.isOrdered ? Array(left.prefix(1)) : left
    }

    /// The move made by letting the dragged piece go at `spot` in a scene of the given size; nil when that is not near
    /// enough to where it belongs. The last step's one piece may go to any of its places.
    public func landing(of moveID: Int, at spot: WaterSpot, width: Double, height: Double) -> Int? {
        let open = openMoves
        guard open.contains(where: { $0.id == moveID }) else { return nil }
        let candidates = action.required < action.moves.count ? open : open.filter { $0.id == moveID }
        func distance(_ move: WaterMove) -> Double { hypot((move.to.x - spot.x) * width, (move.to.y - spot.y) * height) }
        guard let nearest = candidates.min(by: { distance($0) < distance($1) }),
              distance(nearest) <= tuning.dropRadius * width else { return nil }
        return nearest.id
    }

    /// True when the option is the right one (for the screen's mark after it was chosen).
    public func isAnswer(_ option: WaterOption) -> Bool { option.id == question.answer.id }

    // MARK: Playing

    @discardableResult
    public mutating func choose(_ id: String) -> Bool {
        guard phase == .question, !ruledOut.contains(id), options.contains(where: { $0.id == id }) else { return false }
        guard id == question.answer.id else {
            ruledOut.insert(id)
            miss(hint: question.hint)
            return false
        }
        if ruledOut.isEmpty, hint == nil {
            score += Self.firstTryPoints
            firstTries += 1
        } else {
            score += Self.laterTryPoints
        }
        hint = nil
        timeLeft = nil
        doneMoves = []
        phase = .action
        events.append(.correct)
        return true
    }

    @discardableResult
    public mutating func perform(_ moveID: Int) -> Bool {
        guard openMoves.contains(where: { $0.id == moveID }) else { return false }
        doneMoves.append(moveID)
        score += Self.movePoints
        events.append(.moved)
        if doneMoves.count >= action.required {
            phase = .explanation
            events.append(.actionDone)
        }
        return true
    }

    /// "Devam" after an explanation.
    public mutating func next() {
        guard phase == .explanation else { return }
        if stageIndex + 1 < WaterStage.allCases.count {
            stageIndex += 1
            startQuestion()
        } else {
            startOrdering()
        }
    }

    /// One of the four names, as the next step of the cycle.
    @discardableResult
    public mutating func place(_ step: WaterStep) -> Bool {
        guard phase == .ordering, !placedSteps.contains(step), !wrongCards.contains(step) else { return false }
        guard step == WaterStep.allCases[placedSteps.count] else {
            wrongCards.insert(step)
            miss(hint: SkyWorldTexts.waterOrderHint)
            return false
        }
        placedSteps.append(step)
        wrongCards = []
        score += Self.orderPoints
        hint = nil
        if placedSteps.count == WaterStep.allCases.count {
            finish(.completed)
        } else {
            timeLeft = tuning.timeLimit
            events.append(.orderStep)
        }
        return true
    }

    /// The question's clock (Usta). Running out counts as a miss and starts the time again.
    public mutating func tick(by dt: TimeInterval) {
        guard dt > 0, let left = timeLeft, phase == .question || phase == .ordering else { return }
        if left > dt {
            timeLeft = left - dt
        } else {
            miss(hint: SkyWorldTexts.waterTimeUp)
        }
    }

    public mutating func drainEvents() -> [WaterEvent] {
        defer { events = [] }
        return events
    }

    /// The finished journey for the reward system; nil until it is over.
    public func result(difficulty: SkyDifficulty) -> SkyGameResult? {
        guard let outcome else { return nil }
        let completed = outcome == .completed
        let tier: SkyTier = !completed ? .none : mistakes <= 1 ? .gold : mistakes <= 3 ? .silver : .bronze
        return SkyGameResult(game: .waterCycle, difficulty: difficulty, score: score, completed: completed, tier: tier,
                             metrics: SkyGameMetrics(puzzlesSolved: completed ? 1 : 0))
    }

    // MARK: Inside

    private mutating func startQuestion() {
        let question = stage.question
        let wrong = Array(question.distractors.prefix(tuning.optionCount - 1))
        options = ([question.answer] + wrong).shuffled(using: &random)
        ruledOut = []
        doneMoves = []
        hint = nil
        timeLeft = tuning.timeLimit
        phase = .question
    }

    private mutating func startOrdering() {
        var cards = WaterStep.allCases.shuffled(using: &random)
        // Never already in order: that would be no puzzle.
        if cards == WaterStep.allCases { cards.append(cards.removeFirst()) }
        orderCards = cards
        placedSteps = []
        wrongCards = []
        hint = nil
        timeLeft = tuning.timeLimit
        phase = .ordering
    }

    private mutating func miss(hint newHint: String) {
        mistakes += 1
        hint = tuning.givesHints || newHint == SkyWorldTexts.waterTimeUp ? newHint : SkyWorldTexts.waterThinkAgain
        if let left = lives { lives = max(0, left - 1) }
        events.append(.miss(livesLeft: lives))
        if lives == 0 {
            finish(.outOfLives)
        } else {
            timeLeft = tuning.timeLimit
        }
    }

    private mutating func finish(_ how: WaterOutcome) {
        outcome = how
        phase = .finished
        timeLeft = nil
        if how == .completed, mistakes == 0 { score += Self.flawlessBonus }
        events.append(.finished(how))
    }
}
