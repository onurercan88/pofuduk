import Foundation

/// The four things done in the workshop, in order. Each ends with one finished crystal.
public enum SnowPuzzle: Int, CaseIterable, Sendable {
    case missingArm, rings, symmetry, memory

    public var title: String {
        switch self {
        case .missingArm: return "Eksik kolu bul"
        case .rings: return "Halkaları çevir"
        case .symmetry: return "Simetriyi tamamla"
        case .memory: return "Aklında tut"
        }
    }
}

public struct SnowflakeTuning: Equatable, Sendable {
    public var lives: Int?
    /// Seconds for one puzzle (nil: as long as it takes).
    public var timeLimit: TimeInterval?
    /// How many arms there are to choose from.
    public var optionCount: Int
    /// Places along an arm where something can grow: in the first two crystals, and in the last two.
    public var earlyPlaces: Int
    public var latePlaces: Int
    public var kinds: [SnowBranch]
    /// In how many places the arms to choose from differ. Wherever they differ, every one of them is different, so
    /// the answer cannot be told by counting which part is the most common.
    public var variedPlaces: Int
    /// Turning a ring also turns the next one outwards.
    public var linksRings: Bool
    /// The broken crystal: on how many arms each place survived (0: one arm is whole and the rest are broken).
    public var clueArms: Int
    /// How long the crystal to remember is shown (nil: until the player says so).
    public var lookSeconds: TimeInterval?
    public var hints: Bool

    public func places(for puzzle: SnowPuzzle) -> Int {
        puzzle.rawValue < 2 ? earlyPlaces : latePlaces
    }

    public static func make(_ difficulty: SkyDifficulty, easyControls: Bool, timed: Bool = true) -> SnowflakeTuning {
        var tuning: SnowflakeTuning
        switch difficulty {
        case .easy:
            tuning = SnowflakeTuning(lives: nil, timeLimit: nil, optionCount: 3, earlyPlaces: 2, latePlaces: 2,
                                     kinds: [.none, .short, .long], variedPlaces: 2, linksRings: false, clueArms: 0,
                                     lookSeconds: nil, hints: true)
        case .adventure:
            tuning = SnowflakeTuning(lives: difficulty.lives, timeLimit: nil, optionCount: 3, earlyPlaces: 2, latePlaces: 3,
                                     kinds: SnowBranch.allCases, variedPlaces: 2, linksRings: false, clueArms: 2,
                                     lookSeconds: 5, hints: true)
        case .master:
            tuning = SnowflakeTuning(lives: difficulty.lives, timeLimit: 60, optionCount: 4, earlyPlaces: 3, latePlaces: 3,
                                     kinds: SnowBranch.allCases, variedPlaces: 1, linksRings: true, clueArms: 1,
                                     lookSeconds: 3, hints: false)
        }
        // Easy controls and a screen reader: nothing runs out while it is being read or reached.
        if easyControls || !timed {
            tuning.timeLimit = nil
            tuning.lookSeconds = nil
        }
        return tuning
    }
}

public enum SnowPhase: Equatable, Sendable {
    /// The crystal to remember is on screen.
    case looking
    case puzzle
    /// The finished crystal and what it teaches.
    case explanation
    case finished
}

public enum SnowOutcome: Equatable, Sendable {
    case completed, outOfLives
}

public enum SnowEvent: Equatable, Sendable {
    case miss(livesLeft: Int?)
    case moved
    case solved(SnowPuzzle)
    /// The crystal to remember has been put away.
    case hidden
    case finished(SnowOutcome)
}

/// The rules of the workshop. Nothing here draws or speaks.
public struct SnowflakeEngine: Sendable {
    public static let firstTryPoints = 100
    public static let laterTryPoints = 50
    public static let flawlessBonus = 100
    /// Turns of the rings beyond the fewest that still count as solving them at once.
    public static let spareTurns = 2

    public let tuning: SnowflakeTuning
    public private(set) var puzzle = SnowPuzzle.missingArm
    public private(set) var phase = SnowPhase.puzzle
    /// The arm of this puzzle's crystal: what is to be found, lined up, rebuilt or remembered.
    public private(set) var arm = SnowArm([])
    public private(set) var options: [SnowArm] = []
    public private(set) var ruledOut: Set<Int> = []
    /// Which of the six arms is missing.
    public private(set) var missingArm = 0
    /// How far each ring is turned (0: in line), inner first.
    public private(set) var turns: [Int] = []
    /// The arm the player is rebuilding; nil where nothing has been chosen yet.
    public private(set) var draft: [SnowBranch?] = []
    /// The draft was checked and found wrong: checking it again costs nothing until a place is changed.
    public private(set) var checked = false
    /// The broken crystal: `survives[arm][place]` is true where that arm's part is still there.
    public private(set) var survives: [[Bool]] = []
    public private(set) var lookLeft: TimeInterval?
    public private(set) var timeLeft: TimeInterval?
    public private(set) var lives: Int?
    public private(set) var score = 0
    public private(set) var mistakes = 0
    public private(set) var firstTries = 0
    /// Crystals finished.
    public private(set) var solved = 0
    public private(set) var hint: String?
    public private(set) var outcome: SnowOutcome?
    private var missedThisPuzzle = false
    private var ringTaps = 0
    private var fewestRingTaps = 0
    private var events: [SnowEvent] = []
    private var random: QuizRandom

    public init(tuning: SnowflakeTuning, seed: UInt64? = nil) {
        self.tuning = tuning
        lives = tuning.lives
        random = QuizRandom(seed: seed)
        start(.missingArm)
    }

    public mutating func drainEvents() -> [SnowEvent] {
        defer { events = [] }
        return events
    }

    /// Every place of the rebuilt arm has something chosen.
    public var isDraftFilled: Bool { !draft.isEmpty && !draft.contains(nil) }

    /// The broken crystal in words, so it can be rebuilt without seeing it: what each arm still shows (arms with
    /// nothing left are only counted).
    public var brokenSummary: String {
        let names = SnowArm.placeNames(arm.branches.count)
        var lines: [String] = []
        for (index, parts) in survives.enumerated() where parts.contains(true) {
            let words = zip(names, parts.indices).map { name, place in
                "\(name) \(parts[place] ? arm.branches[place].name : "kırık")"
            }
            lines.append("\(index + 1). kol: \(words.joined(separator: ", "))")
        }
        let empty = survives.filter { !$0.contains(true) }.count
        if empty > 0 { lines.append("Diğer \(empty) kol kırık") }
        return lines.joined(separator: ". ") + "."
    }

    // MARK: Actions

    /// Choosing the arm that is missing, or the arm of the remembered crystal.
    @discardableResult
    public mutating func pick(_ index: Int) -> Bool {
        guard phase == .puzzle, puzzle == .missingArm || puzzle == .memory,
              options.indices.contains(index), !ruledOut.contains(index) else { return false }
        guard options[index] == arm else {
            ruledOut.insert(index)
            miss(hint: puzzle == .memory ? SkyWorldTexts.snowMemoryHint : SkyWorldTexts.snowArmHint)
            // The crystal is shown again, so the next choice is remembered and not guessed.
            if puzzle == .memory, outcome == nil { look() }
            return false
        }
        solve()
        return true
    }

    /// One sixth of the way round in four turns (`step` -1 turns back); a linked ring takes the next one with it.
    @discardableResult
    public mutating func turnRing(_ ring: Int, by step: Int = 1) -> Bool {
        guard phase == .puzzle, puzzle == .rings, turns.indices.contains(ring), step == 1 || step == -1 else { return false }
        let whole = SnowGeometry.turnsPerArm
        turns[ring] = (turns[ring] + step + whole) % whole
        if tuning.linksRings, turns.indices.contains(ring + 1) {
            turns[ring + 1] = (turns[ring + 1] + step + whole) % whole
        }
        ringTaps += 1
        events.append(.moved)
        if turns.allSatisfy({ $0 == 0 }) {
            if ringTaps > fewestRingTaps + Self.spareTurns { missedThisPuzzle = true }
            solve()
        }
        return true
    }

    /// The next thing that can grow at a place of the arm being rebuilt.
    @discardableResult
    public mutating func cycle(_ place: Int) -> Bool {
        guard phase == .puzzle, puzzle == .symmetry, draft.indices.contains(place) else { return false }
        let at = draft[place].flatMap { tuning.kinds.firstIndex(of: $0) } ?? -1
        draft[place] = tuning.kinds[(at + 1) % tuning.kinds.count]
        hint = nil
        checked = false
        events.append(.moved)
        return true
    }

    /// "Kontrol et" for the rebuilt crystal.
    @discardableResult
    public mutating func check() -> Bool {
        guard phase == .puzzle, puzzle == .symmetry, isDraftFilled, !checked else { return false }
        guard let wrong = arm.branches.indices.first(where: { draft[$0] != arm.branches[$0] }) else {
            solve()
            return true
        }
        checked = true
        miss(hint: SkyWorldTexts.snowSymmetryHint(SnowArm.placeNames(arm.branches.count)[wrong]))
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

    /// "Devam" under a finished crystal.
    public mutating func next() {
        guard phase == .explanation else { return }
        if let following = SnowPuzzle(rawValue: puzzle.rawValue + 1) {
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
                miss(hint: SkyWorldTexts.snowTimeUp, always: true)
                if outcome == nil { timeLeft = tuning.timeLimit }
            }
        }
    }

    public func result(difficulty: SkyDifficulty) -> SkyGameResult? {
        guard let outcome else { return nil }
        let completed = outcome == .completed
        let tier: SkyTier = !completed ? .none : (mistakes <= 1 ? .gold : (mistakes <= 3 ? .silver : .bronze))
        return SkyGameResult(game: .snowflakeWorkshop, difficulty: difficulty, score: score, completed: completed,
                             tier: tier, metrics: SkyGameMetrics(puzzlesSolved: solved))
    }

    // MARK: Inside

    private mutating func miss(hint text: String, always: Bool = false) {
        mistakes += 1
        missedThisPuzzle = true
        hint = tuning.hints || always ? text : SkyWorldTexts.snowThinkAgain
        if let left = lives { lives = max(0, left - 1) }
        events.append(.miss(livesLeft: lives))
        if lives == 0 { finish(.outOfLives) }
    }

    private mutating func solve() {
        solved += 1
        if missedThisPuzzle {
            score += Self.laterTryPoints
        } else {
            score += Self.firstTryPoints
            firstTries += 1
        }
        hint = nil
        timeLeft = nil
        phase = .explanation
        events.append(.solved(puzzle))
    }

    private mutating func finish(_ outcome: SnowOutcome) {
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

    private mutating func start(_ next: SnowPuzzle) {
        puzzle = next
        phase = .puzzle
        hint = nil
        missedThisPuzzle = false
        ruledOut = []
        options = []
        turns = []
        draft = []
        checked = false
        survives = []
        lookLeft = nil
        timeLeft = tuning.timeLimit
        let places = tuning.places(for: next)
        switch next {
        case .missingArm:
            arm = randomArm(places)
            missingArm = Int.random(in: 0..<SnowGeometry.armCount, using: &random)
            options = choices()
        case .rings:
            // Something grows at every place, so a turned ring is plain to see.
            arm = randomArm(places, filled: true)
            repeat {
                turns = arm.branches.map { _ in Int.random(in: 1..<SnowGeometry.turnsPerArm, using: &random) }
                // All turned alike would look like a whole crystal held at an angle.
            } while Set(turns).count == 1
            ringTaps = 0
            fewestRingTaps = fewestTurns(turns)
        case .symmetry:
            arm = randomArm(places)
            draft = Array(repeating: nil, count: places)
            survives = brokenCrystal(places)
        case .memory:
            arm = randomArm(places)
            options = choices()
            look()
        }
    }

    /// The fewest ring turns that bring every ring into line (inner rings first when they are linked).
    func fewestTurns(_ start: [Int]) -> Int {
        let whole = SnowGeometry.turnsPerArm
        var carried = 0, total = 0
        for turn in start {
            let needed = (whole - (turn + carried) % whole) % whole
            total += needed
            carried = tuning.linksRings ? needed : 0
        }
        return total
    }

    /// At least one thing grows on it (`filled`: at every place).
    private mutating func randomArm(_ places: Int, filled: Bool = false) -> SnowArm {
        let kinds = filled ? tuning.kinds.filter { $0 != .none } : tuning.kinds
        while true {
            let arm = SnowArm((0..<places).map { _ in kinds.randomElement(using: &random) ?? .short })
            if arm.branches.contains(where: { $0 != .none }) { return arm }
        }
    }

    /// The right arm among others. In each varied place all of them differ.
    private mutating func choices() -> [SnowArm] {
        var list = Array(repeating: arm, count: tuning.optionCount)
        let varied = arm.branches.indices.shuffled(using: &random).prefix(tuning.variedPlaces)
        for place in varied {
            var others = tuning.kinds.filter { $0 != arm.branches[place] }.shuffled(using: &random)
            for index in 1..<list.count {
                if let other = others.popLast() { list[index].branches[place] = other }
            }
        }
        return list.shuffled(using: &random)
    }

    /// Which parts are still there. With no clue count one arm is whole; otherwise every place survives on that many
    /// arms, spread so that no arm shows all of it.
    private mutating func brokenCrystal(_ places: Int) -> [[Bool]] {
        var parts = Array(repeating: Array(repeating: false, count: places), count: SnowGeometry.armCount)
        let arms = Array(0..<SnowGeometry.armCount).shuffled(using: &random)
        if tuning.clueArms == 0 {
            parts[arms[0]] = Array(repeating: true, count: places)
        } else {
            for slot in 0..<min(places * tuning.clueArms, arms.count) {
                parts[arms[slot]][slot / tuning.clueArms] = true
            }
        }
        return parts
    }
}
