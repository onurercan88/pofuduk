import Foundation

/// The game itself: three lanes, falling things, lives, shield and score. It moves only when `advance(by:)` is
/// called, so a pause or the app being away costs no time. Drawing is the scene's job.
public struct WeatherAdventureEngine: Sendable {
    public static let tick: TimeInterval = 1.0 / 120

    public let configuration: WeatherAdventureConfiguration
    public let collision: WeatherAdventureCollision

    public private(set) var elapsed: TimeInterval = 0
    public private(set) var lives: Int
    public private(set) var hasShield = false
    public private(set) var shieldsUsed = 0
    public private(set) var score: WeatherAdventureScore
    /// The lane Pofuduk is heading for (0 left, 1 middle, 2 right).
    public private(set) var lane = 1
    /// Where he is right now, in lanes: slides towards `lane`.
    public private(set) var playerX = 1.0
    /// Planned and flying things; see `visibleObjects`.
    public private(set) var objects: [WeatherAdventureObject] = []
    public private(set) var winds: [WeatherAdventureWind] = []
    public private(set) var outcome: WeatherAdventureOutcome?

    private var spawner: WeatherAdventureSpawner?
    /// Obstacles that have already hit: one obstacle never takes a second life.
    private var spent: Set<Int> = []
    private var warnedLightning: Set<Int> = []
    private var invulnerableUntil: TimeInterval = -1
    private var hitUntil: TimeInterval = -1
    private var happyUntil: TimeInterval = -1
    private var dodgeUntil: TimeInterval = -1

    public init(configuration: WeatherAdventureConfiguration = .standard, aspect: Double, seed: UInt64? = nil) {
        self.configuration = configuration
        collision = WeatherAdventureCollision(aspect: aspect, configuration: configuration)
        lives = max(1, configuration.maxLives)
        score = WeatherAdventureScore(configuration: configuration)
        spawner = WeatherAdventureSpawner(configuration: configuration, collision: collision, seed: seed)
        planAhead()
    }

    // MARK: - State

    public var remaining: TimeInterval { max(0, configuration.duration - elapsed) }
    public var secondsLeft: Int { max(0, Int((remaining - 1e-6).rounded(.up))) }
    public var livesLost: Int { max(0, configuration.maxLives - lives) }
    public var isInvulnerable: Bool { elapsed < invulnerableUntil }
    public var level: WeatherAdventureLevel { configuration.level(at: elapsed) }
    public var visibleObjects: [WeatherAdventureObject] { objects.filter { $0.appearsAt <= elapsed } }

    public var characterState: WeatherAdventureCharacterState {
        if let outcome { return outcome == .victory ? .victory : .gameOver }
        if elapsed < hitUntil { return .hit }
        if elapsed < happyUntil { return .happy }
        if elapsed < dodgeUntil { return .dodging }
        if abs(Double(lane) - playerX) > 0.01 { return Double(lane) > playerX ? .movingRight : .movingLeft }
        return hasShield ? .shielded : .idle
    }

    public var result: WeatherAdventureResult? {
        outcome.map {
            WeatherAdventureResult(outcome: $0, score: score.total, stars: score.stars, suns: score.suns,
                                   livesLeft: lives, livesLost: livesLost, shieldsUsed: shieldsUsed,
                                   survivedSeconds: score.survivedSeconds)
        }
    }

    // MARK: - Control

    /// One lane to the left (-1) or right (1). False at the edge.
    @discardableResult
    public mutating func move(_ direction: Int) -> Bool {
        guard outcome == nil, direction != 0 else { return false }
        let target = min(max(lane + direction.signum(), 0), WeatherAdventureConfiguration.laneCount - 1)
        guard target != lane else { return false }
        let leavingDanger = objects.contains {
            $0.kind.isHazard && $0.lane == lane && $0.arrival - elapsed > -0.1 && $0.arrival - elapsed < 0.7
        }
        if leavingDanger { dodgeUntil = elapsed + 0.45 }
        lane = target
        return true
    }

    // MARK: - Time

    public mutating func advance(by seconds: TimeInterval) -> [WeatherAdventureEvent] {
        var events: [WeatherAdventureEvent] = []
        var left = seconds.isFinite ? max(0, seconds) : 0
        while left > 1e-9, outcome == nil {
            let slice = min(left, Self.tick)
            left -= slice
            step(by: slice, events: &events)
        }
        return events
    }

    private mutating func step(by seconds: TimeInterval, events: inout [WeatherAdventureEvent]) {
        let before = elapsed
        elapsed += seconds
        if configuration.duration - elapsed < 1e-6 { elapsed = configuration.duration }
        planAhead()

        let slide = seconds / max(configuration.laneChangeDuration, 0.01)
        let target = Double(lane)
        playerX = abs(target - playerX) <= slide ? target : playerX + (target > playerX ? slide : -slide)

        for wind in winds {
            let warning = wind.time - configuration.windWarning
            if before < warning, elapsed >= warning { events.append(.windWarning(direction: wind.direction)) }
            if before < wind.time, elapsed >= wind.time {
                move(wind.direction)
                events.append(.windPushed(direction: wind.direction))
            }
        }
        for object in objects where object.kind == .lightning && object.appearsAt <= elapsed {
            if warnedLightning.insert(object.id).inserted {
                events.append(.lightningWarning(lane: object.lane, id: object.id))
            }
        }

        collide(events: &events)
        removeGoneObjects()

        score.survive(seconds: Int(elapsed + 1e-6))
        if lives == 0 {
            outcome = .gameOver
            events.append(.finished(.gameOver))
        } else if elapsed >= configuration.duration {
            outcome = .victory
            events.append(.finished(.victory))
        }
    }

    private mutating func collide(events: inout [WeatherAdventureEvent]) {
        var taken: Set<Int> = []
        for object in objects where object.appearsAt <= elapsed {
            guard lives > 0, collision.touches(object, at: elapsed, playerX: playerX) else { continue }
            switch object.kind.category {
            case .hazard:
                guard !isInvulnerable, !spent.contains(object.id) else { continue }
                spent.insert(object.id)
                invulnerableUntil = elapsed + configuration.invulnerability
                happyUntil = -1
                hitUntil = elapsed + 0.7
                if hasShield {
                    hasShield = false
                    shieldsUsed += 1
                    events.append(.shieldUsed(id: object.id))
                } else {
                    lives -= 1
                    events.append(.damaged(livesLeft: lives, id: object.id))
                }
                // The strike stays on screen; everything else bursts.
                if object.kind != .lightning { taken.insert(object.id) }
            case .reward:
                taken.insert(object.id)
                happyUntil = elapsed + 0.5
                let points = score.collect(object.kind)
                events.append(.collected(object.kind, points: points, id: object.id))
            case .shield:
                taken.insert(object.id)
                // One umbrella at a time.
                if !hasShield {
                    hasShield = true
                    happyUntil = elapsed + 0.5
                    events.append(.shieldGained(id: object.id))
                }
            }
        }
        if !taken.isEmpty { objects.removeAll { taken.contains($0.id) } }
    }

    private mutating func removeGoneObjects() {
        let line = configuration.playerLine
        objects.removeAll { object in
            object.kind == .lightning
                ? elapsed > object.arrival + configuration.lightningStrike + 0.15
                : object.y(at: elapsed, playerLine: line) > 1.2
        }
        winds.removeAll { elapsed > $0.time + 0.6 }
    }

    private mutating func planAhead() {
        guard var planner = spawner else { return }
        let planned = planner.plan(until: elapsed + 6)
        spawner = planner
        objects.append(contentsOf: planned.objects)
        winds.append(contentsOf: planned.winds)
    }

    // MARK: - Tests

    /// An empty sky for tests, which then place exactly what they need.
    mutating func clearSky() {
        spawner = nil
        objects = []
        winds = []
    }

    mutating func place(_ object: WeatherAdventureObject) { objects.append(object) }

    mutating func blow(_ wind: WeatherAdventureWind) { winds.append(wind) }
}
