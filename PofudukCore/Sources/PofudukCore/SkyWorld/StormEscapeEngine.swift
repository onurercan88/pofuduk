import Foundation

public enum StormEscapeOutcome: Equatable, Sendable {
    /// Pofuduk flew through the whole valley.
    case completed
    /// The last life was lost (never happens without lives).
    case caught
}

/// What the scene and the sounds react to.
public enum StormEvent: Equatable, Sendable {
    case lightningWarning(hazard: Int)
    case lightningStrike(hazard: Int)
    case hit(livesLeft: Int?)
    case shieldBlocked
    case starCollected
    case sunCollected
    case shieldGained
    case energyGained
    case finished(StormEscapeOutcome)
}

/// How a hazard looks to the scene right now.
public struct StormHazardView: Equatable, Sendable, Identifiable {
    public enum Phase: Equatable, Sendable { case approaching, warning, active, passed }
    public let id: Int
    public let kind: StormHazardKind
    public let x: Double
    /// 1 far away ... 0 at Pofuduk's line (hail and clouds); lightning stays at 0 (it strikes down on its spot).
    public let depth: Double
    public let halfWidth: Double
    public let phase: Phase
    /// 0 ... 1 through the warning (lightning).
    public let warningProgress: Double
}

/// The round itself. It moves only through `advance(by:)`, so a pause costs nothing; drawing is the scene's job.
public struct StormEscapeEngine: Sendable {
    public static let tick: TimeInterval = 1.0 / 120
    /// How far Pofuduk can go to either side (the field is -1 ... 1): a little short of the edge, so he stays on screen.
    public static let xLimit = 0.88
    /// How far a gust carries him past the place he is heading for. Gusts are planned between the rows, never over
    /// a hazard's contact, so he is back before the next one arrives.
    static let windLean = 0.18

    public let plan: StormEscapePlan
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var playerX = 0.0
    public private(set) var targetX = 0.0
    public private(set) var lives: Int?
    public private(set) var hasShield = false
    public private(set) var stars = 0
    public private(set) var suns = 0
    public private(set) var hits = 0
    public private(set) var shieldsUsed = 0
    public private(set) var outcome: StormEscapeOutcome?

    private var protectedUntil = -1.0
    private var invulnerableUntil = -1.0
    private var stunnedUntil = -1.0
    private var spent: Set<Int> = []
    private var warned: Set<Int> = []
    private var struck: Set<Int> = []
    private var taken: Set<Int> = []
    private var events: [StormEvent] = []

    public init(tuning: StormEscapeTuning, seed: UInt64? = nil) {
        self.init(plan: StormEscapePlanner.make(tuning: tuning, seed: seed))
    }

    public init(plan: StormEscapePlan) {
        self.plan = plan
        lives = plan.tuning.lives
    }

    // MARK: State

    public var tuning: StormEscapeTuning { plan.tuning }
    public var remaining: TimeInterval { max(0, tuning.duration - elapsed) }
    public var secondsLeft: Int { max(0, Int((remaining - 1e-6).rounded(.up))) }
    public var progress: Double { min(1, elapsed / tuning.duration) }
    public var isProtected: Bool { elapsed < protectedUntil }
    public var isInvulnerable: Bool { elapsed < invulnerableUntil || isProtected }
    public var isDazed: Bool { elapsed < stunnedUntil }
    public var secondsSurvived: Int { Int(elapsed + 1e-6) }

    public var score: Int {
        var points = stars * 10 + suns * 25 + secondsSurvived * 2
        if outcome == .completed, hits == 0 { points += 50 }
        return points
    }

    /// Everything the scene should draw right now: hazards from their appearance until just after contact.
    public var visibleHazards: [StormHazardView] {
        plan.hazards.compactMap { hazard in
            let appears = hazard.arrival - max(tuning.approachTime, hazard.warning)
            guard elapsed >= appears, elapsed <= hazard.contactEnd + 0.6 else { return nil }
            let phase: StormHazardView.Phase
            var warningProgress = 0.0
            if hazard.kind == .lightning {
                if elapsed < hazard.arrival - hazard.warning { phase = .approaching }
                else if elapsed < hazard.arrival {
                    phase = .warning
                    warningProgress = hazard.warning > 0 ? (elapsed - (hazard.arrival - hazard.warning)) / hazard.warning : 1
                } else if elapsed <= hazard.contactEnd { phase = .active }
                else { phase = .passed }
            } else {
                if elapsed < hazard.contactStart { phase = .approaching }
                else if elapsed <= hazard.contactEnd { phase = .active }
                else { phase = .passed }
            }
            let depth = hazard.kind == .lightning ? 0 : min(1, max(0, (hazard.arrival - elapsed) / tuning.approachTime))
            return StormHazardView(id: hazard.id, kind: hazard.kind, x: hazard.xPosition(at: elapsed), depth: depth,
                                   halfWidth: hazard.halfWidth, phase: phase, warningProgress: min(1, max(0, warningProgress)))
        }
    }

    public var visiblePickups: [StormPickup] {
        plan.pickups.filter { !taken.contains($0.id) && elapsed >= $0.arrival - tuning.approachTime && elapsed <= $0.arrival + 0.5 }
    }

    /// Distance of a pickup from Pofuduk's line, 1 far ... 0 here.
    public func depth(of pickup: StormPickup) -> Double {
        min(1, max(0, (pickup.arrival - elapsed) / tuning.approachTime))
    }

    public var activeWind: Double {
        plan.winds.filter { $0.isBlowing(at: elapsed) }.reduce(0) { $0 + $1.push }
    }

    // MARK: Control

    /// Where Pofuduk is heading (a finger, a lane button).
    public mutating func steer(to x: Double) { targetX = min(Self.xLimit, max(-Self.xLimit, x)) }

    /// An arrow button: a step to the left (-1) or right (+1).
    public mutating func nudge(_ direction: Int, step: Double = 0.5) {
        steer(to: targetX + Double(direction.signum()) * step)
    }

    public mutating func drainEvents() -> [StormEvent] {
        defer { events = [] }
        return events
    }

    // MARK: Time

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
        warnAndStrike()
        collide()
        collect()
        if outcome == nil, elapsed >= tuning.duration {
            outcome = .completed
            events.append(.finished(.completed))
        }
    }

    private mutating func move(_ dt: TimeInterval) {
        let speed = tuning.playerSpeed * (isDazed ? 0.4 : 1)
        // The target stays where it was put, so the advice and the arrow steps do not move with the wind.
        let wind = activeWind
        let lean = wind > 0 ? Self.windLean : (wind < 0 ? -Self.windLean : 0)
        let gap = min(Self.xLimit, max(-Self.xLimit, targetX + lean)) - playerX
        let slide = min(abs(gap), speed * dt) * (gap < 0 ? -1 : 1)
        playerX = min(Self.xLimit, max(-Self.xLimit, playerX + slide + wind * dt))
    }

    private mutating func warnAndStrike() {
        for hazard in plan.hazards where hazard.kind == .lightning {
            if !warned.contains(hazard.id), elapsed >= hazard.arrival - hazard.warning {
                warned.insert(hazard.id)
                events.append(.lightningWarning(hazard: hazard.id))
            }
            if !struck.contains(hazard.id), elapsed >= hazard.arrival {
                struck.insert(hazard.id)
                events.append(.lightningStrike(hazard: hazard.id))
            }
        }
    }

    private mutating func collide() {
        guard outcome == nil else { return }
        let reach = tuning.effectiveHalfWidth
        for hazard in plan.hazards where !spent.contains(hazard.id) && hazard.isTouching(at: elapsed) {
            guard abs(hazard.xPosition(at: elapsed) - playerX) < hazard.halfWidth + reach else { continue }
            spent.insert(hazard.id)
            if isInvulnerable { continue }
            if hasShield {
                hasShield = false
                shieldsUsed += 1
                invulnerableUntil = elapsed + 0.8
                events.append(.shieldBlocked)
                continue
            }
            hits += 1
            invulnerableUntil = elapsed + tuning.invulnerability
            stunnedUntil = elapsed + tuning.stunDuration
            if let current = lives {
                lives = current - 1
                events.append(.hit(livesLeft: lives))
                if lives == 0 {
                    outcome = .caught
                    events.append(.finished(.caught))
                    return
                }
            } else {
                events.append(.hit(livesLeft: nil))
            }
        }
    }

    private mutating func collect() {
        let reach = tuning.effectiveHalfWidth * tuning.pickupReachScale
        for pickup in plan.pickups where !taken.contains(pickup.id) && abs(elapsed - pickup.arrival) <= 0.2 {
            guard abs(pickup.x - playerX) <= pickup.radius + reach else { continue }
            taken.insert(pickup.id)
            switch pickup.kind {
            case .star: stars += 1; events.append(.starCollected)
            case .sun: suns += 1; events.append(.sunCollected)
            case .shield: hasShield = true; events.append(.shieldGained)
            case .energy: protectedUntil = elapsed + tuning.energyDuration; events.append(.energyGained)
            }
        }
    }

    // MARK: Result

    /// What the central reward system gets. Needs the round to be over.
    public func result(difficulty: SkyDifficulty) -> SkyGameResult? {
        guard let outcome else { return nil }
        let completed = outcome == .completed
        let tier: SkyTier = !completed ? .none : (hits == 0 ? .gold : (hits <= 2 ? .silver : .bronze))
        return SkyGameResult(game: .stormEscape, difficulty: difficulty, score: score, completed: completed, tier: tier,
                             metrics: SkyGameMetrics(starsCollected: stars + suns, secondsSurvived: secondsSurvived))
    }
}
