import Foundation

/// Plans the sky ahead of time, by when things reach Pofuduk. Fairness rules:
/// obstacles come in rows that never block all three lanes; two rows are far enough apart to react and get from
/// any gap of the first to a gap of the second; a gust never blows while an obstacle is passing; rewards only lie
/// in a gap of the row they come with, so they never lure Pofuduk into danger.
struct WeatherAdventureSpawner: Sendable {
    private let configuration: WeatherAdventureConfiguration
    private let collision: WeatherAdventureCollision
    private var random: QuizRandom
    private var nextID = 0
    private var previousArrival: TimeInterval = 0
    /// Until when the previous row (or gust) can still do something.
    private var previousEnd: TimeInterval = 0
    /// Lanes Pofuduk can be in once the previous row has passed.
    private var openLanes = [0, 1, 2]
    private var nextWindAt: TimeInterval = 0
    private var lastShieldAt: TimeInterval?

    init(configuration: WeatherAdventureConfiguration, collision: WeatherAdventureCollision, seed: UInt64?) {
        self.configuration = configuration
        self.collision = collision
        random = QuizRandom(seed: seed)
    }

    /// Everything arriving up to about `horizon`.
    mutating func plan(until horizon: TimeInterval) -> (objects: [WeatherAdventureObject], winds: [WeatherAdventureWind]) {
        var objects: [WeatherAdventureObject] = []
        var winds: [WeatherAdventureWind] = []
        let end = min(horizon, configuration.duration + 1)
        while previousArrival < end { addRow(to: &objects, winds: &winds) }
        return (objects, winds)
    }

    private struct Draft {
        let kind: WeatherAdventureKind
        let isLarge: Bool
        let lane: Int
        let startLane: Int
        let speed: Double
    }

    private mutating func addRow(to objects: inout [WeatherAdventureObject], winds: inout [WeatherAdventureWind]) {
        let difficulty = configuration.difficulty(at: previousArrival)

        if let interval = difficulty.windInterval, previousArrival >= nextWindAt {
            let time = max(previousEnd + 0.3, previousArrival + configuration.windWarning / 2)
            winds.append(WeatherAdventureWind(id: takeID(), direction: chance(0.5) ? 1 : -1, time: time))
            previousEnd = time
            openLanes = [0, 1, 2]          // the gust may leave Pofuduk anywhere
            nextWindAt = time + interval
        }

        let blockedCount = chance(difficulty.doubleLaneChance) ? 2 : 1
        let blocked = [0, 1, 2].shuffled(using: &random).prefix(blockedCount).sorted()
        let free = [0, 1, 2].filter { !blocked.contains($0) }
        let drafts = blocked.map { hazard(in: $0, difficulty: difficulty) }

        let worstMove = openLanes.map { from in free.map { abs($0 - from) }.min() ?? 0 }.max() ?? 0
        let windows = drafts.map { collision.dangerWindow(object(from: $0, id: 0, arrival: 0)) }
        let before = windows.map(\.before).max() ?? 0
        let earliest = previousEnd + configuration.reactionTime + Double(worstMove) * configuration.laneChangeDuration + before
        let travel = drafts.map { travelTime(kind: $0.kind, speed: $0.speed) }.max() ?? 0
        let arrival = max(previousArrival + difficulty.rowInterval, earliest, configuration.firstArrival, travel)
        let clearFrom = previousEnd

        for draft in drafts {
            objects.append(object(from: draft, id: takeID(), arrival: arrival))
        }
        addReward(in: free, arrival: arrival, difficulty: difficulty, allowsShield: true, to: &objects)

        // A star half way through the quiet stretch before this row, in one of its gaps.
        let quietEnd = arrival - before
        if quietEnd - clearFrom > 0.5, chance(configuration.betweenRewardChance) {
            addReward(in: free, arrival: (clearFrom + quietEnd) / 2, difficulty: difficulty, allowsShield: false,
                      to: &objects)
        }

        previousArrival = arrival
        previousEnd = arrival + (windows.map(\.after).max() ?? 0)
        openLanes = free
    }

    private mutating func hazard(in lane: Int, difficulty: WeatherAdventureDifficulty) -> Draft {
        let weights: [(WeatherAdventureKind, Double)] = [
            (.lightning, difficulty.lightning), (.hail, difficulty.hail),
            (.stormCloud, difficulty.stormCloud), (.ice, difficulty.ice)
        ]
        var pick = Double.random(in: 0..<max(weights.reduce(0) { $0 + $1.1 }, 0.001), using: &random)
        var kind = WeatherAdventureKind.hail
        for (candidate, weight) in weights {
            if pick < weight {
                kind = candidate
                break
            }
            pick -= weight
        }
        let isLarge = kind != .lightning && chance(0.4)
        var startLane = lane
        if kind == .ice {
            let neighbours = [lane - 1, lane + 1].filter { (0..<WeatherAdventureConfiguration.laneCount).contains($0) }
            startLane = neighbours.randomElement(using: &random) ?? lane
        }
        return Draft(kind: kind, isLarge: isLarge, lane: lane, startLane: startLane,
                     speed: difficulty.fallSpeed * kind.speedFactor(isLarge: isLarge))
    }

    private mutating func addReward(in free: [Int], arrival: TimeInterval, difficulty: WeatherAdventureDifficulty,
                                    allowsShield: Bool, to objects: inout [WeatherAdventureObject]) {
        guard let lane = free.randomElement(using: &random) else { return }
        let shieldDue = allowsShield && arrival >= configuration.shieldEarliest
            && lastShieldAt.map { arrival - $0 >= configuration.shieldMinimumInterval } ?? true
        let kind: WeatherAdventureKind
        if shieldDue, chance(configuration.shieldChance) {
            kind = .umbrella
        } else if !allowsShield || chance(configuration.rowRewardChance) {
            kind = chance(configuration.sunShare) ? .sun : .star
        } else {
            return
        }
        let speed = difficulty.fallSpeed * kind.speedFactor(isLarge: false)
        // Nothing may appear half way down the screen at the very start.
        guard arrival >= travelTime(kind: kind, speed: speed) else { return }
        if kind == .umbrella { lastShieldAt = arrival }
        objects.append(object(from: Draft(kind: kind, isLarge: false, lane: lane, startLane: lane, speed: speed),
                              id: takeID(), arrival: arrival))
    }

    private func travelTime(kind: WeatherAdventureKind, speed: Double) -> TimeInterval {
        kind == .lightning ? configuration.lightningWarning
            : (configuration.playerLine - configuration.spawnLine) / max(speed, 0.01)
    }

    private func object(from draft: Draft, id: Int, arrival: TimeInterval) -> WeatherAdventureObject {
        WeatherAdventureObject(id: id, kind: draft.kind, isLarge: draft.isLarge, lane: draft.lane,
                               startLane: draft.startLane, arrival: arrival, speed: draft.speed,
                               appearsAt: arrival - travelTime(kind: draft.kind, speed: draft.speed))
    }

    private mutating func chance(_ probability: Double) -> Bool {
        Double.random(in: 0..<1, using: &random) < probability
    }

    private mutating func takeID() -> Int {
        nextID += 1
        return nextID
    }
}
