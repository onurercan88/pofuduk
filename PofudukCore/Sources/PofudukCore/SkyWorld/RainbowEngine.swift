import Foundation

/// The four things done on Rainbow Island, in order. Each repairs a quarter of the rainbow.
public enum RainbowStage: Int, CaseIterable, Sendable {
    case order, missing, memory, clues

    public var title: String {
        switch self {
        case .order: return "Sıraya diz"
        case .missing: return "Eksik rengi bul"
        case .memory: return "Aklında tut"
        case .clues: return "İpuçlarını çöz"
        }
    }
}

/// What a wrong choice is answered with.
public enum RainbowHintStyle: Equatable, Sendable {
    /// The colour that belongs there.
    case name
    /// Only which colour it comes after.
    case neighbour
    case none
}

public struct RainbowTuning: Equatable, Sendable {
    public var lives: Int?
    /// Seconds for one puzzle (nil: as long as it takes).
    public var timeLimit: TimeInterval?
    /// Bands already in their places in the first puzzle.
    public var givenBands: Int
    /// The place being filled in the first puzzle shows the shape that belongs there.
    public var showsShape: Bool
    /// The strip cut from the rainbow in the second puzzle, and how much of it is missing.
    public var stripLength: Int
    public var gaps: Int
    /// Crystals to choose from in the second puzzle.
    public var choiceCount: Int
    /// The strip comes from the second rainbow, whose colours run the other way.
    public var secondBow: Bool
    public var memoryCount: Int
    public var memoryChoices: Int
    /// How long the row to remember is shown (nil: until the player says so).
    public var lookSeconds: TimeInterval?
    /// Crystals to put in order from the clues.
    public var platforms: Int
    public var hints: RainbowHintStyle

    public static func make(_ difficulty: SkyDifficulty, easyControls: Bool, timed: Bool = true) -> RainbowTuning {
        var tuning: RainbowTuning
        switch difficulty {
        case .easy:
            tuning = RainbowTuning(lives: nil, timeLimit: nil, givenBands: 4, showsShape: true, stripLength: 3, gaps: 1,
                                   choiceCount: 3, secondBow: false, memoryCount: 3, memoryChoices: 4,
                                   lookSeconds: nil, platforms: 3, hints: .name)
        case .adventure:
            tuning = RainbowTuning(lives: difficulty.lives, timeLimit: nil, givenBands: 2, showsShape: false,
                                   stripLength: 4, gaps: 2, choiceCount: 4, secondBow: false, memoryCount: 4,
                                   memoryChoices: 6, lookSeconds: 5, platforms: 4, hints: .neighbour)
        case .master:
            tuning = RainbowTuning(lives: difficulty.lives, timeLimit: 60, givenBands: 0, showsShape: false,
                                   stripLength: 5, gaps: 3, choiceCount: 5, secondBow: true, memoryCount: 5,
                                   memoryChoices: 7, lookSeconds: 4, platforms: 5, hints: .none)
        }
        // Easy controls and a screen reader: nothing runs out while it is being read or reached.
        if easyControls || !timed {
            tuning.timeLimit = nil
            tuning.lookSeconds = nil
        }
        return tuning
    }
}

public enum RainbowPhase: Equatable, Sendable {
    /// The row to remember is on screen.
    case looking
    case puzzle
    /// A repaired quarter and what it teaches.
    case explanation
    case finished
}

public enum RainbowOutcome: Equatable, Sendable {
    case completed, outOfLives
}

public enum RainbowEvent: Equatable, Sendable {
    case miss(livesLeft: Int?)
    case placed(RainbowColor)
    case takenBack
    case solved(RainbowStage)
    /// The row to remember has been put away.
    case hidden
    case finished(RainbowOutcome)
}

/// The rules of Rainbow Island. Nothing here draws or speaks.
public struct RainbowEngine: Sendable {
    public static let firstTryPoints = 100
    public static let laterTryPoints = 50
    public static let flawlessBonus = 100

    public let tuning: RainbowTuning
    public private(set) var stage = RainbowStage.order
    public private(set) var phase = RainbowPhase.puzzle
    /// What belongs in each place, in the order the places are filled: outermost band first, or left to right.
    public private(set) var target: [RainbowColor] = []
    /// What stands in each place now.
    public private(set) var slots: [RainbowColor?] = []
    /// Places that were filled from the start.
    public private(set) var given: Set<Int> = []
    /// The crystals to choose from.
    public private(set) var choices: [RainbowColor] = []
    /// Chosen for the current place and found wrong.
    public private(set) var tried: Set<RainbowColor> = []
    public private(set) var clues: [RainbowClue] = []
    /// The clue the checked row does not keep (only where hints are given).
    public private(set) var broken: RainbowClue?
    /// The row was checked and found wrong: checking it again costs nothing until it is changed.
    public private(set) var checked = false
    public private(set) var lookLeft: TimeInterval?
    public private(set) var timeLeft: TimeInterval?
    public private(set) var lives: Int?
    public private(set) var score = 0
    public private(set) var mistakes = 0
    /// Quarters of the rainbow repaired.
    public private(set) var solved = 0
    public private(set) var hint: String?
    public private(set) var outcome: RainbowOutcome?
    private var missedThisStage = false
    private var events: [RainbowEvent] = []
    private var random: QuizRandom

    public init(tuning: RainbowTuning, seed: UInt64? = nil) {
        self.tuning = tuning
        lives = tuning.lives
        random = QuizRandom(seed: seed)
        start(.order)
    }

    public mutating func drainEvents() -> [RainbowEvent] {
        defer { events = [] }
        return events
    }

    /// The place the next crystal goes to.
    public var nextSlot: Int? { slots.firstIndex(of: nil) }

    public var isRowFull: Bool { !slots.isEmpty && !slots.contains(nil) }

    /// A crystal that stands in a place cannot be chosen again.
    public func isPlaced(_ color: RainbowColor) -> Bool { slots.contains(color) }

    // MARK: Actions

    /// Choosing a crystal for the next place.
    @discardableResult
    public mutating func pick(_ color: RainbowColor) -> Bool {
        guard phase == .puzzle, choices.contains(color), !isPlaced(color), !tried.contains(color),
              let next = nextSlot else { return false }
        // With clues the row is judged as a whole, when it is checked.
        guard stage == .clues || color == target[next] else {
            tried.insert(color)
            miss(hint: hintText(for: target[next]))
            // The row is shown again, so the next try is remembered and not guessed.
            if stage == .memory, outcome == nil {
                clearRow()
                look()
            }
            return false
        }
        slots[next] = color
        tried = []
        hint = nil
        unchecked()
        events.append(.placed(color))
        if stage != .clues, isRowFull { solve() }
        return true
    }

    /// Taking a crystal back off its platform (the puzzle with clues).
    @discardableResult
    public mutating func takeBack(_ index: Int) -> Bool {
        guard phase == .puzzle, stage == .clues, slots.indices.contains(index), slots[index] != nil else { return false }
        slots[index] = nil
        hint = nil
        unchecked()
        events.append(.takenBack)
        return true
    }

    /// "Kontrol et" for the row built from the clues.
    @discardableResult
    public mutating func check() -> Bool {
        guard phase == .puzzle, stage == .clues, isRowFull, !checked else { return false }
        let row = slots.compactMap { $0 }
        guard let wrong = clues.first(where: { !$0.holds(in: row) }) else {
            solve()
            return true
        }
        checked = true
        broken = tuning.hints == .none ? nil : wrong
        miss(hint: tuning.hints == .none ? SkyWorldTexts.rainbowThinkAgain : SkyWorldTexts.rainbowClueHint)
        return false
    }

    /// The player has looked long enough.
    public mutating func ready() {
        guard phase == .looking else { return }
        phase = .puzzle
        lookLeft = nil
        timeLeft = tuning.timeLimit
        hint = nil   // "look again" has been done
        events.append(.hidden)
    }

    /// "Devam" under a repaired quarter.
    public mutating func next() {
        guard phase == .explanation else { return }
        if let following = RainbowStage(rawValue: stage.rawValue + 1) {
            start(following)
        } else {
            finish(.completed)
        }
    }

    public mutating func tick(by dt: TimeInterval) {
        guard dt > 0 else { return }
        if phase == .looking, let left = lookLeft {
            if left - dt > 0 { lookLeft = left - dt } else { ready() }
        } else if phase == .puzzle, let left = timeLeft {
            if left - dt > 0 {
                timeLeft = left - dt
            } else {
                miss(hint: SkyWorldTexts.rainbowTimeUp)
                if outcome == nil { timeLeft = tuning.timeLimit }
            }
        }
    }

    public func result(difficulty: SkyDifficulty) -> SkyGameResult? {
        guard let outcome else { return nil }
        let completed = outcome == .completed
        let tier: SkyTier = !completed ? .none : (mistakes <= 1 ? .gold : (mistakes <= 3 ? .silver : .bronze))
        return SkyGameResult(game: .rainbowRescue, difficulty: difficulty, score: score, completed: completed,
                             tier: tier, metrics: SkyGameMetrics(puzzlesSolved: solved))
    }

    // MARK: Inside

    private func hintText(for color: RainbowColor) -> String {
        if stage == .memory { return SkyWorldTexts.rainbowMemoryHint }
        switch tuning.hints {
        case .name: return SkyWorldTexts.rainbowNameHint(color)
        case .neighbour: return SkyWorldTexts.rainbowNeighbourHint(color)
        case .none: return SkyWorldTexts.rainbowThinkAgain
        }
    }

    private mutating func unchecked() {
        checked = false
        broken = nil
    }

    private mutating func miss(hint text: String) {
        mistakes += 1
        missedThisStage = true
        hint = text
        if let left = lives { lives = max(0, left - 1) }
        events.append(.miss(livesLeft: lives))
        if lives == 0 { finish(.outOfLives) }
    }

    private mutating func solve() {
        solved += 1
        score += missedThisStage ? Self.laterTryPoints : Self.firstTryPoints
        hint = nil
        timeLeft = nil
        phase = .explanation
        events.append(.solved(stage))
    }

    private mutating func finish(_ outcome: RainbowOutcome) {
        self.outcome = outcome
        if outcome == .completed, mistakes == 0 { score += Self.flawlessBonus }
        phase = .finished
        timeLeft = nil
        lookLeft = nil
        events.append(.finished(outcome))
    }

    private mutating func look() {
        phase = .looking
        lookLeft = tuning.lookSeconds
        timeLeft = nil
    }

    private mutating func clearRow() {
        slots = Array(repeating: nil, count: target.count)
        tried = []
    }

    private mutating func start(_ next: RainbowStage) {
        stage = next
        phase = .puzzle
        hint = nil
        missedThisStage = false
        given = []
        clues = []
        unchecked()
        lookLeft = nil
        timeLeft = tuning.timeLimit
        switch next {
        case .order:
            target = RainbowColor.allCases
            given = Set(Array(target.indices).shuffled(using: &random).prefix(tuning.givenBands))
            fill(given)
            choices = mixed(missing(), answer: missing())
        case .missing:
            let bow = tuning.secondBow ? RainbowColor.allCases.reversed() : Array(RainbowColor.allCases)
            let first = Int.random(in: 0...(bow.count - tuning.stripLength), using: &random)
            target = Array(bow[first..<(first + tuning.stripLength)])
            // One gap sits between two colours; more are anywhere.
            let holes: Set<Int> = tuning.gaps == 1
                ? [tuning.stripLength / 2]
                : Set(Array(target.indices).shuffled(using: &random).prefix(tuning.gaps))
            given = Set(target.indices).subtracting(holes)
            fill(given)
            // No crystal shown in the strip is offered, so nothing can be ruled out by looking at it.
            let outside = RainbowColor.allCases.filter { !target.contains($0) }.shuffled(using: &random)
            choices = mixed(missing() + outside.prefix(tuning.choiceCount - tuning.gaps), answer: missing())
        case .memory:
            target = Array(RainbowColor.allCases.shuffled(using: &random).prefix(tuning.memoryCount))
            clearRow()
            let others = RainbowColor.allCases.filter { !target.contains($0) }.shuffled(using: &random)
            choices = (target + others.prefix(tuning.memoryChoices - target.count)).shuffled(using: &random)
            look()
        case .clues:
            target = Array(RainbowColor.allCases.shuffled(using: &random).prefix(tuning.platforms))
            clearRow()
            clues = RainbowClueMaker.clues(for: target, using: &random)
            choices = mixed(target, answer: target)
        }
    }

    private mutating func fill(_ shown: Set<Int>) {
        slots = target.indices.map { shown.contains($0) ? target[$0] : nil }
        tried = []
    }

    /// What the empty places are waiting for, in order.
    private func missing() -> [RainbowColor] {
        zip(target, slots).compactMap { $1 == nil ? $0 : nil }
    }

    /// Shuffled, and never so that tapping from the left solves it.
    private mutating func mixed(_ colors: [RainbowColor], answer: [RainbowColor]) -> [RainbowColor] {
        var list = colors.shuffled(using: &random)
        // A single answer may stand anywhere, the front included.
        while answer.count > 1, list.starts(with: answer) { list = colors.shuffled(using: &random) }
        return list
    }
}
