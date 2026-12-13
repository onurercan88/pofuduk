import Foundation

/// "Fırtınadan Kaçış": every number the round is played with. The field is `-1 ... 1` across; Pofuduk flies
/// forward and only steers sideways, things come towards him and meet his line at their `arrival` time.
public struct StormEscapeTuning: Equatable, Sendable {
    public var duration: TimeInterval
    /// nil: no lives to lose (Rahat Keşif) — a bump only dazes Pofuduk for a moment.
    public var lives: Int?
    /// How long a hazard is visible before it arrives.
    public var approachTime: TimeInterval
    /// Fastest sideways speed, field units per second.
    public var playerSpeed: Double
    /// Matched to the drawn Pofuduk (about 0.27 to each side): what crosses most of his body counts, a graze does not.
    public var playerHalfWidth = 0.15
    public var firstWave: TimeInterval = 2.6
    public var gapRange: ClosedRange<Double>
    public var hazardCount: ClosedRange<Int>
    public var lightningWarning: TimeInterval
    public var strikeDuration: TimeInterval = 0.35
    public var cloudDrift: Double
    public var windChance: Double
    /// Sideways push of a gust (field units per second), always well below `playerSpeed`.
    public var windPush: Double
    public var pickupChance: Double
    public var sunShare = 0.2
    public var shieldEarliest: TimeInterval = 8
    public var shieldMinimumInterval: TimeInterval = 14
    public var shieldChance = 0.3
    public var energyEarliest: TimeInterval = 15
    public var energyChance = 0.12
    public var energyDuration: TimeInterval = 3
    public var invulnerability: TimeInterval = 1.4
    public var stunDuration: TimeInterval = 0.8
    /// Easy steering: a smaller hit area and a wider reach for pickups.
    public var assist = false

    /// Part of Pofuduk's width that counts as hit (1 = all of it).
    public var hitScale: Double { assist ? 0.7 : 1 }
    public var effectiveHalfWidth: Double { playerHalfWidth * hitScale }
    public var pickupReachScale: Double { assist ? 1.6 : 1 }

    public static func make(_ difficulty: SkyDifficulty, easyControls: Bool = false) -> StormEscapeTuning {
        var tuning: StormEscapeTuning
        switch difficulty {
        case .easy:
            tuning = StormEscapeTuning(duration: 40, lives: nil, approachTime: 2.6, playerSpeed: 2.2,
                                       gapRange: 2.8...3.6, hazardCount: 1...2, lightningWarning: 1.6, cloudDrift: 0.15,
                                       windChance: 0, windPush: 0, pickupChance: 0.9)
            tuning.assist = true
        case .adventure:
            tuning = StormEscapeTuning(duration: 50, lives: 3, approachTime: 2.0, playerSpeed: 2.6,
                                       gapRange: 2.0...2.8, hazardCount: 2...3, lightningWarning: 1.2, cloudDrift: 0.3,
                                       windChance: 0.3, windPush: 0.9, pickupChance: 0.7)
        case .master:
            tuning = StormEscapeTuning(duration: 60, lives: 3, approachTime: 1.6, playerSpeed: 3.0,
                                       gapRange: 1.6...2.2, hazardCount: 3...4, lightningWarning: 0.8, cloudDrift: 0.5,
                                       windChance: 0.5, windPush: 1.2, pickupChance: 0.55)
            tuning.shieldChance = 0.2
        }
        if easyControls { tuning.assist = true }
        return tuning
    }
}

public enum StormHazardKind: String, Sendable {
    case lightning, hail, stormCloud
}

public struct StormHazard: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: StormHazardKind
    /// Lightning: the moment of the strike. Others: when the centre reaches Pofuduk's line.
    public let arrival: TimeInterval
    /// Where it is (field units) at `arrival`.
    public let x: Double
    public let halfWidth: Double
    /// How long it can touch Pofuduk.
    public let contactDuration: TimeInterval
    /// Storm clouds wander sideways at this speed (field units per second).
    public let drift: Double
    /// Lightning: how long before the strike the spot lights up. Others: 0.
    public let warning: TimeInterval

    public func xPosition(at time: TimeInterval) -> Double { x + drift * (time - arrival) }

    public var contactStart: TimeInterval { kind == .lightning ? arrival : arrival - contactDuration / 2 }
    public var contactEnd: TimeInterval { kind == .lightning ? arrival + contactDuration : arrival + contactDuration / 2 }

    public func isTouching(at time: TimeInterval) -> Bool { time >= contactStart && time <= contactEnd }
}

public struct StormWind: Equatable, Sendable, Identifiable {
    public let id: Int
    public let start: TimeInterval
    public let end: TimeInterval
    /// Field units per second; positive pushes right.
    public let push: Double

    public func isBlowing(at time: TimeInterval) -> Bool { time >= start && time < end }
}

public enum StormPickupKind: String, Sendable {
    case star, sun, shield, energy
}

public struct StormPickup: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: StormPickupKind
    public let arrival: TimeInterval
    public let x: Double
    public let radius: Double
}

/// One row of hazards and the gap that is always left open in it.
public struct StormWave: Equatable, Sendable {
    public let time: TimeInterval
    public let safeX: Double
}

public struct StormEscapePlan: Equatable, Sendable {
    public let tuning: StormEscapeTuning
    public let hazards: [StormHazard]
    public let winds: [StormWind]
    public let pickups: [StormPickup]
    public let waves: [StormWave]
}

/// Plans a whole round ahead from a seed. Fairness is by construction: every wave leaves a gap clear, and the next
/// gap is never farther away than Pofuduk can fly in the time between the waves — even if the player reacts late
/// and a gust is blowing against him (the tests play the plan with such a late player).
public enum StormEscapePlanner {
    /// A hazard stays active this long after its arrival (lightning strikes last the longest).
    static let tail: TimeInterval = 0.4
    /// How late a player may react and still be in time.
    static let reaction: TimeInterval = 0.45
    /// The next row's earliest contact before its arrival (a wide cloud).
    static let lead: TimeInterval = 0.25
    /// Clear room around the player's reach: a few centimetres of slack.
    static let slack = 0.12
    static let safeLimit = 0.78

    public static func make(tuning: StormEscapeTuning, seed: UInt64? = nil) -> StormEscapePlan {
        var rng = QuizRandom(seed: seed)
        var hazards: [StormHazard] = []
        var winds: [StormWind] = []
        var pickups: [StormPickup] = []
        var waves: [StormWave] = []
        var nextID = 0
        func id() -> Int { defer { nextID += 1 }; return nextID }
        func uniform(_ low: Double, _ high: Double) -> Double { Double.random(in: low...high, using: &rng) }

        let windRatio = tuning.playerSpeed > 0 ? tuning.windPush / tuning.playerSpeed : 0
        let reachFactor = max(0.3, 1 - windRatio - 0.1)
        var time = tuning.firstWave
        var previousTime = 0.0
        var previousSafe = 0.0
        var lastShield = -Double.infinity
        let end = tuning.duration - 1.0

        while time <= end {
            // The valley gets busier as he flies on: roomy, calm rows first, the mode's full measure from 60 % of the way.
            let intensity = min(1, time / (tuning.duration * 0.6))
            // Where the open gap goes: within what Pofuduk can reach from the last one.
            let budget = max(0, (time - previousTime) - (waves.isEmpty ? 0 : tail) - reaction - lead)
            let reach = tuning.playerSpeed * reachFactor * budget
            let safe = min(max(previousSafe + uniform(-reach, reach), -safeLimit), safeLimit)
            waves.append(StormWave(time: time, safeX: safe))

            let extra = tuning.hazardCount.upperBound - tuning.hazardCount.lowerBound
            let most = tuning.hazardCount.lowerBound + Int((Double(extra) * intensity).rounded())
            let count = Int.random(in: tuning.hazardCount.lowerBound...most, using: &rng)
            for _ in 0..<count {
                let kindRoll = uniform(0, 1)
                let kind: StormHazardKind = kindRoll < 0.4 ? .lightning : (kindRoll < 0.75 ? .hail : .stormCloud)
                let halfWidth: Double
                let contact: TimeInterval
                var drift = 0.0
                switch kind {
                case .lightning: halfWidth = 0.10; contact = tuning.strikeDuration
                case .hail: halfWidth = 0.07; contact = 0.22
                case .stormCloud:
                    halfWidth = 0.20; contact = 0.5
                    drift = uniform(-tuning.cloudDrift, tuning.cloudDrift) * (0.5 + 0.5 * intensity)
                }
                // Keep the gap clear, also for what a cloud drifts during its contact.
                let keepAway = halfWidth + tuning.effectiveHalfWidth + slack + abs(drift) * contact / 2
                var placed: Double?
                for _ in 0..<8 {
                    let candidate = uniform(-0.95, 0.95)
                    if abs(candidate - safe) >= keepAway { placed = candidate; break }
                }
                guard let x = placed else { continue }
                hazards.append(StormHazard(id: id(), kind: kind, arrival: time, x: x, halfWidth: halfWidth,
                                           contactDuration: contact, drift: drift,
                                           warning: kind == .lightning ? tuning.lightningWarning : 0))
            }

            // The gap to the next row: a gust, and a pickup on the way.
            let gap = uniform(tuning.gapRange.lowerBound, tuning.gapRange.upperBound) * (1 + 0.3 * (1 - intensity))
            let nextTime = time + gap
            let nextSafeGuess = safe
            if nextTime <= end {
                if tuning.windPush > 0, uniform(0, 1) < tuning.windChance * intensity {
                    let start = time + tail + 0.15
                    let stop = nextTime - lead - reaction
                    if stop - start >= 0.5 {
                        let sign: Double = uniform(0, 1) < 0.5 ? -1 : 1
                        winds.append(StormWind(id: id(), start: start, end: min(stop, start + 1.4), push: sign * tuning.windPush))
                    }
                }
                if uniform(0, 1) < tuning.pickupChance {
                    let mid = time + gap / 2
                    let x = min(max(nextSafeGuess + uniform(-0.25, 0.25), -0.85), 0.85)
                    var kind: StormPickupKind = uniform(0, 1) < tuning.sunShare ? .sun : .star
                    if mid >= tuning.shieldEarliest, mid - lastShield >= tuning.shieldMinimumInterval,
                       uniform(0, 1) < tuning.shieldChance {
                        kind = .shield
                        lastShield = mid
                    } else if mid >= tuning.energyEarliest, uniform(0, 1) < tuning.energyChance {
                        kind = .energy
                    }
                    pickups.append(StormPickup(id: id(), kind: kind, arrival: mid, x: x, radius: 0.13))
                }
            }
            previousTime = time
            previousSafe = safe
            time = nextTime
        }
        return StormEscapePlan(tuning: tuning, hazards: hazards, winds: winds, pickups: pickups, waves: waves)
    }
}
