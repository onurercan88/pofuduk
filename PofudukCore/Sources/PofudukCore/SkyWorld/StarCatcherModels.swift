import Foundation

/// "Yıldız Avcısı": every number the flight is played with. One unit is half the width of the sky, across and up
/// alike: `x` runs -1 ... 1 and `y` grows upwards. Pofuduk flies freely in the lower sky while everything else
/// drifts down past him.
public struct StarCatcherTuning: Equatable, Sendable {
    public var duration: TimeInterval
    /// nil: no lives to lose (Rahat Keşif) — a bump only dazes Pofuduk for a moment.
    public var lives: Int?
    /// How fast the sky drifts down, units per second.
    public var fallSpeed: Double
    /// Pofuduk's fastest speed along each axis, units per second.
    public var playerSpeed: Double
    public var playerRadius = 0.14
    /// When the first row of hazards reaches the reference height.
    public var firstRow: TimeInterval
    /// Seconds between two rows.
    public var gapRange: ClosedRange<Double>
    public var hazardCount: ClosedRange<Int>
    /// How much clouds, balloons and kites swing sideways (1 = all of it).
    public var swayScale: Double
    public var windChance: Double
    /// Sideways push of a gust (units per second), always well below `playerSpeed`.
    public var windPush: Double
    public var sunShare = 0.18
    public var rainbowEarliest: TimeInterval = 10
    public var rainbowMinimumInterval: TimeInterval = 15
    public var rainbowChance = 0.35
    public var rainbowDuration: TimeInterval = 6
    public var invulnerability: TimeInterval = 1.4
    public var stunDuration: TimeInterval = 0.7
    /// Easy steering: a smaller hit area and a wider reach for stars.
    public var assist = false

    /// Pofuduk's radius for bumps.
    public var hitRadius: Double { playerRadius * (assist ? 0.7 : 1) }
    /// Pofuduk's radius for picking things up.
    public var pickupReach: Double { playerRadius * (assist ? 1.6 : 1.1) }

    public static func make(_ difficulty: SkyDifficulty, easyControls: Bool = false) -> StarCatcherTuning {
        var tuning: StarCatcherTuning
        switch difficulty {
        case .easy:
            tuning = StarCatcherTuning(duration: 60, lives: nil, fallSpeed: 0.45, playerSpeed: 1.8, firstRow: 4.0,
                                       gapRange: 3.0...3.6, hazardCount: 1...1, swayScale: 0.4, windChance: 0, windPush: 0)
            tuning.assist = true
        case .adventure:
            tuning = StarCatcherTuning(duration: 50, lives: 3, fallSpeed: 0.62, playerSpeed: 2.1, firstRow: 3.4,
                                       gapRange: 2.2...2.8, hazardCount: 1...2, swayScale: 0.8, windChance: 0.25, windPush: 0.6)
        case .master:
            tuning = StarCatcherTuning(duration: 45, lives: 3, fallSpeed: 0.8, playerSpeed: 2.5, firstRow: 3.0,
                                       gapRange: 1.8...2.3, hazardCount: 2...3, swayScale: 1.0, windChance: 0.4, windPush: 0.85)
            tuning.rainbowChance = 0.25
        }
        if easyControls { tuning.assist = true }
        return tuning
    }
}

public enum StarHazardKind: String, Sendable, CaseIterable {
    case stormCloud, balloon, kite

    public var radius: Double {
        switch self {
        case .stormCloud: return 0.20
        case .balloon: return 0.17
        case .kite: return 0.13
        }
    }

    /// Widest sideways swing and how long one there-and-back takes.
    var swing: (amplitude: Double, period: TimeInterval) {
        switch self {
        case .stormCloud: return (0.10, 6)
        case .balloon: return (0.20, 4)
        case .kite: return (0.30, 2.4)
        }
    }
}

public struct StarHazard: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: StarHazardKind
    /// When it reaches the reference height.
    public let arrival: TimeInterval
    /// The middle of its swing.
    public let x: Double
    public let swing: Double
    public let period: TimeInterval
    public let phase: Double

    public var radius: Double { kind.radius }

    public func xPosition(at time: TimeInterval) -> Double {
        guard swing > 0, period > 0 else { return x }
        return x + swing * sin(2 * .pi * (time - arrival) / period + phase)
    }
}

public enum StarPickupKind: String, Sendable, CaseIterable {
    case star, sun, rainbow
}

public struct StarPickup: Equatable, Sendable, Identifiable {
    public static let radius = 0.10

    public let id: Int
    public let kind: StarPickupKind
    public let arrival: TimeInterval
    public let x: Double
}

public struct StarGust: Equatable, Sendable, Identifiable {
    public let id: Int
    public let start: TimeInterval
    public let end: TimeInterval
    /// Units per second; positive pushes right.
    public let push: Double

    public func isBlowing(at time: TimeInterval) -> Bool { time >= start && time < end }
}

/// One row of hazards and the gap that is always left open in it.
public struct StarRow: Equatable, Sendable {
    public let time: TimeInterval
    public let safeX: Double
}

public struct StarCatcherPlan: Equatable, Sendable {
    public let tuning: StarCatcherTuning
    public let hazards: [StarHazard]
    public let pickups: [StarPickup]
    public let winds: [StarGust]
    public let rows: [StarRow]

    /// Stars and sun sparks in the whole flight.
    public var starCount: Int { pickups.filter { $0.kind != .rainbow }.count }
}

/// Plans a whole flight ahead from a seed. Fairness is by construction: every row leaves a gap that no hazard of the
/// row can swing into, and the next gap is never farther away than Pofuduk can fly while the sky is clear between the
/// two rows — even reacting late and against a gust (the tests play the plan with such a late player). Stars lead
/// from one gap to the next.
public enum StarCatcherPlanner {
    /// How late a player may react and still be in time.
    static let reaction: TimeInterval = 0.45
    /// Clear room around Pofuduk in the gap.
    static let slack = 0.10
    static let safeLimit = 0.66

    /// How long the widest hazard of a row can touch Pofuduk while it drifts past.
    static func passage(_ tuning: StarCatcherTuning) -> TimeInterval {
        let widest = StarHazardKind.allCases.map(\.radius).max() ?? 0
        return 2 * (widest + tuning.hitRadius) / tuning.fallSpeed
    }

    /// How much of the player's speed is left when a gust blows against him.
    static func reachFactor(_ tuning: StarCatcherTuning) -> Double {
        max(0.3, 1 - tuning.windPush / tuning.playerSpeed - 0.1)
    }

    public static func make(tuning: StarCatcherTuning, seed: UInt64? = nil) -> StarCatcherPlan {
        var rng = QuizRandom(seed: seed)
        var nextID = 0
        func id() -> Int { defer { nextID += 1 }; return nextID }
        func uniform(_ low: Double, _ high: Double) -> Double { Double.random(in: low...high, using: &rng) }

        var rows: [StarRow] = []
        var hazards: [StarHazard] = []
        let passage = Self.passage(tuning)
        var time = tuning.firstRow
        var previousTime = 0.0
        var previousSafe = 0.0

        while time <= tuning.duration - 1.0 {
            // Where the open gap goes: within what Pofuduk can reach from the last one. The first row comes soonest
            // to a Pofuduk who flies high.
            let highest = (StarCatcherEngine.yRange.upperBound - StarCatcherEngine.referenceY) / tuning.fallSpeed
            let budget = rows.isEmpty ? time - highest - passage / 2 - reaction : time - previousTime - passage - reaction
            let reach = tuning.playerSpeed * reachFactor(tuning) * max(0, budget)
            let safe = min(max(previousSafe + uniform(-reach, reach), -safeLimit), safeLimit)
            rows.append(StarRow(time: time, safeX: safe))

            var placed: [(x: Double, radius: Double)] = []
            for _ in 0..<Int.random(in: tuning.hazardCount, using: &rng) {
                let roll = uniform(0, 1)
                let kind: StarHazardKind = roll < 0.4 ? .stormCloud : (roll < 0.72 ? .balloon : .kite)
                let swing = kind.swing.amplitude * tuning.swayScale
                let keepAway = kind.radius + tuning.hitRadius + slack + swing
                let phase = uniform(0, 2 * .pi)
                for _ in 0..<12 {
                    let x = uniform(-0.9, 0.9)
                    guard abs(x - safe) >= keepAway,
                          placed.allSatisfy({ abs(x - $0.x) >= kind.radius + $0.radius }) else { continue }
                    placed.append((x, kind.radius))
                    hazards.append(StarHazard(id: id(), kind: kind, arrival: time, x: x, swing: swing,
                                              period: kind.swing.period, phase: phase))
                    break
                }
            }
            previousTime = time
            previousSafe = safe
            time += uniform(tuning.gapRange.lowerBound, tuning.gapRange.upperBound)
        }

        var pickups: [StarPickup] = []
        var winds: [StarGust] = []
        var lastRainbow = -Double.infinity
        let path = [StarRow(time: 0.8, safeX: 0)] + rows
        for (index, (from, to)) in zip(path, path.dropFirst()).enumerated() {
            // Three stars that lead from this gap to the next one.
            for step in 1...3 {
                let part = Double(step) / 4
                let arrival = from.time + (to.time - from.time) * part
                let eased = part * part * (3 - 2 * part)
                var x = from.safeX + (to.safeX - from.safeX) * eased + uniform(-0.06, 0.06)
                // Now and then the middle one lies off the path: worth a detour, the sky is clear there.
                if step == 2, uniform(0, 1) < 0.3 { x = uniform(-0.8, 0.8) }
                var kind: StarPickupKind = uniform(0, 1) < tuning.sunShare ? .sun : .star
                if arrival >= tuning.rainbowEarliest, arrival - lastRainbow >= tuning.rainbowMinimumInterval,
                   uniform(0, 1) < tuning.rainbowChance {
                    kind = .rainbow
                    lastRainbow = arrival
                }
                pickups.append(StarPickup(id: id(), kind: kind, arrival: arrival,
                                          x: min(max(x, -StarCatcherEngine.xLimit), StarCatcherEngine.xLimit)))
            }
            // A gust in the clear sky between two rows.
            guard index > 0, tuning.windPush > 0, uniform(0, 1) < tuning.windChance else { continue }
            let start = from.time + passage / 2 + 0.15
            let stop = to.time - passage / 2 - 0.15
            if stop - start >= 0.5 {
                let sign: Double = uniform(0, 1) < 0.5 ? -1 : 1
                winds.append(StarGust(id: id(), start: start, end: min(stop, start + 1.2), push: sign * tuning.windPush))
            }
        }
        return StarCatcherPlan(tuning: tuning, hazards: hazards, pickups: pickups, winds: winds, rows: rows)
    }
}
