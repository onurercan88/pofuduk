import Foundation

public enum StarCatcherOutcome: Equatable, Sendable {
    /// Pofuduk flew the whole time.
    case completed
    /// The last life was lost (never happens without lives).
    case outOfLives
}

/// What the scene and the sounds react to.
public enum StarEvent: Equatable, Sendable {
    case hit(livesLeft: Int?)
    case starCollected
    case sunCollected
    case rainbowStarted
    case finished(StarCatcherOutcome)
}

public struct StarHazardView: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: StarHazardKind
    public let x: Double
    public let y: Double
    public let radius: Double
}

public struct StarPickupView: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: StarPickupKind
    public let x: Double
    public let y: Double
}

/// The flight itself. It moves only through `advance(by:)`, so a pause costs nothing; drawing is the scene's job.
public struct StarCatcherEngine: Sendable {
    public static let tick: TimeInterval = 1.0 / 120
    /// How far Pofuduk can go to either side.
    public static let xLimit = 0.76
    /// How far a gust carries him past the place he is heading for.
    static let windLean = 0.09
    /// The part of the sky Pofuduk flies in.
    public static let yRange: ClosedRange<Double> = 0.2...1.6
    /// The height every `arrival` in a plan is measured at (and where Pofuduk starts).
    public static let referenceY = 0.6
    /// The part of the sky the scene may have to draw.
    static let visibleRange: ClosedRange<Double> = -0.5...4.5

    public let plan: StarCatcherPlan
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var playerX = 0.0
    public private(set) var playerY = referenceY
    public private(set) var targetX = 0.0
    public private(set) var targetY = referenceY
    public private(set) var lives: Int?
    public private(set) var stars = 0
    public private(set) var suns = 0
    public private(set) var hits = 0
    public private(set) var outcome: StarCatcherOutcome?

    private var points = 0
    private var invulnerableUntil = -1.0
    private var stunnedUntil = -1.0
    private var rainbowUntil = -1.0
    private var spent: Set<Int> = []
    private var taken: Set<Int> = []
    private var events: [StarEvent] = []

    public init(tuning: StarCatcherTuning, seed: UInt64? = nil) {
        self.init(plan: StarCatcherPlanner.make(tuning: tuning, seed: seed))
    }

    public init(plan: StarCatcherPlan) {
        self.plan = plan
        lives = plan.tuning.lives
    }

    // MARK: State

    public var tuning: StarCatcherTuning { plan.tuning }
    public var remaining: TimeInterval { max(0, tuning.duration - elapsed) }
    public var secondsLeft: Int { max(0, Int((remaining - 1e-6).rounded(.up))) }
    public var progress: Double { min(1, elapsed / tuning.duration) }
    public var isInvulnerable: Bool { elapsed < invulnerableUntil }
    public var isDazed: Bool { elapsed < stunnedUntil }
    /// Everything collected counts double.
    public var isRainbowTime: Bool { elapsed < rainbowUntil }
    public var secondsSurvived: Int { Int(elapsed + 1e-6) }

    public var score: Int {
        points + (outcome == .completed && hits == 0 ? 50 : 0)
    }

    /// Where something that reaches the reference height at `arrival` is now.
    public func height(ofArrival arrival: TimeInterval) -> Double {
        Self.referenceY + tuning.fallSpeed * (arrival - elapsed)
    }

    public var visibleHazards: [StarHazardView] {
        plan.hazards.compactMap { hazard in
            let y = height(ofArrival: hazard.arrival)
            guard Self.visibleRange.contains(y) else { return nil }
            return StarHazardView(id: hazard.id, kind: hazard.kind, x: hazard.xPosition(at: elapsed), y: y, radius: hazard.radius)
        }
    }

    public var visiblePickups: [StarPickupView] {
        plan.pickups.compactMap { pickup in
            let y = height(ofArrival: pickup.arrival)
            guard !taken.contains(pickup.id), Self.visibleRange.contains(y) else { return nil }
            return StarPickupView(id: pickup.id, kind: pickup.kind, x: pickup.x, y: y)
        }
    }

    public var activeWind: Double {
        plan.winds.filter { $0.isBlowing(at: elapsed) }.reduce(0) { $0 + $1.push }
    }

    // MARK: Control

    /// Where Pofuduk is heading (a finger, a button).
    public mutating func steer(toX x: Double, y: Double) {
        targetX = min(Self.xLimit, max(-Self.xLimit, x))
        targetY = min(Self.yRange.upperBound, max(Self.yRange.lowerBound, y))
    }

    /// An arrow button: one step left or right (`dx`), down or up (`dy`).
    public mutating func nudge(dx: Int, dy: Int, step: Double = 0.45) {
        steer(toX: targetX + Double(dx.signum()) * step, y: targetY + Double(dy.signum()) * step)
    }

    public mutating func drainEvents() -> [StarEvent] {
        defer { events = [] }
        return events
    }

    // MARK: Time

    /// How far the gust holds him from the place he is heading for. Only in clear sky: with an obstacle level with
    /// him the wind may slow or speed him, which the plan allows for, but never push him aside into it.
    var windOffset: Double {
        let wind = activeWind
        guard wind != 0 else { return 0 }
        // The margin the planner keeps between a row and a gust: time enough to be back before the row arrives.
        let near = (StarCatcherPlanner.passage(tuning) / 2 + 0.15) * tuning.fallSpeed
        guard !plan.hazards.contains(where: { abs(height(ofArrival: $0.arrival) - playerY) < near }) else { return 0 }
        return wind > 0 ? Self.windLean : -Self.windLean
    }

    /// Where a drag counts from. Close to the place he is heading for it is that place, so a touch in a gust (or just
    /// after one, or against the edge) does not move it; on a longer way it is where he is now.
    public var dragStartX: Double {
        abs(playerX - targetX) <= Self.windLean + 0.01 ? targetX : playerX - windOffset
    }

    public mutating func advance(by dt: TimeInterval) {
        guard dt > 0, outcome == nil else { return }
        var left = dt
        while left > 1e-9, outcome == nil {
            let step = min(left, Self.tick)
            left -= step
            tickOnce(step)
        }
    }

    private mutating func tickOnce(_ dt: TimeInterval) {
        elapsed += dt
        move(dt)
        collide()
        collect()
        if outcome == nil, elapsed >= tuning.duration {
            outcome = .completed
            events.append(.finished(.completed))
        }
    }

    private mutating func move(_ dt: TimeInterval) {
        let reach = tuning.playerSpeed * (isDazed ? 0.4 : 1) * dt
        func slide(_ from: Double, to: Double) -> Double { from + max(-reach, min(reach, to - from)) }
        // The target stays where it was put, so the advice and the arrow steps do not move with the wind.
        let rest = min(Self.xLimit, max(-Self.xLimit, targetX + windOffset))
        playerX = min(Self.xLimit, max(-Self.xLimit, slide(playerX, to: rest) + activeWind * dt))
        playerY = slide(playerY, to: targetY)
    }

    private mutating func collide() {
        for hazard in plan.hazards where !spent.contains(hazard.id) {
            let reach = hazard.radius + tuning.hitRadius
            let dy = height(ofArrival: hazard.arrival) - playerY
            guard abs(dy) < reach else { continue }
            let dx = hazard.xPosition(at: elapsed) - playerX
            guard dx * dx + dy * dy < reach * reach else { continue }
            spent.insert(hazard.id)
            if isInvulnerable { continue }
            hits += 1
            invulnerableUntil = elapsed + tuning.invulnerability
            stunnedUntil = elapsed + tuning.stunDuration
            if let current = lives {
                lives = current - 1
                events.append(.hit(livesLeft: lives))
                if lives == 0 {
                    outcome = .outOfLives
                    events.append(.finished(.outOfLives))
                    return
                }
            } else {
                events.append(.hit(livesLeft: nil))
            }
        }
    }

    private mutating func collect() {
        guard outcome == nil else { return }
        let reach = StarPickup.radius + tuning.pickupReach
        for pickup in plan.pickups where !taken.contains(pickup.id) {
            let dy = height(ofArrival: pickup.arrival) - playerY
            guard abs(dy) < reach else { continue }
            let dx = pickup.x - playerX
            guard dx * dx + dy * dy < reach * reach else { continue }
            taken.insert(pickup.id)
            let worth = isRainbowTime ? 2 : 1
            switch pickup.kind {
            case .star:
                stars += 1
                points += 10 * worth
                events.append(.starCollected)
            case .sun:
                suns += 1
                points += 25 * worth
                events.append(.sunCollected)
            case .rainbow:
                points += 20
                rainbowUntil = elapsed + tuning.rainbowDuration
                events.append(.rainbowStarted)
            }
        }
    }

    // MARK: Result

    /// What the central reward system gets. Needs the flight to be over.
    public func result(difficulty: SkyDifficulty) -> SkyGameResult? {
        guard let outcome else { return nil }
        let completed = outcome == .completed
        let share = plan.starCount > 0 ? Double(stars + suns) / Double(plan.starCount) : 0
        let tier: SkyTier = !completed ? .none : (share >= 0.7 ? .gold : (share >= 0.4 ? .silver : .bronze))
        return SkyGameResult(game: .starCatcher, difficulty: difficulty, score: score, completed: completed, tier: tier,
                             metrics: SkyGameMetrics(starsCollected: stars + suns, secondsSurvived: secondsSurvived))
    }
}
