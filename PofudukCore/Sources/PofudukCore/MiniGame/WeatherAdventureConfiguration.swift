import Foundation

/// "Pofuduk'un Hava Macerası": every number the game is played with. Times are seconds, vertical distances are
/// fractions of the field's height (0 = top), widths and object sizes are lane widths.
public struct WeatherAdventureConfiguration: Equatable, Sendable {
    public static let laneCount = 3

    public var duration: TimeInterval = 45
    public var maxLives = 3
    /// After a collision nothing else can take a life for this long.
    public var invulnerability: TimeInterval = 1.2
    public var starPoints = 10
    public var sunPoints = 25
    public var pointsPerSecond = 5
    /// Time to slide from one lane to the next.
    public var laneChangeDuration: TimeInterval = 0.12
    /// The same behind a finger, which has to feel attached.
    public var dragFollowDuration: TimeInterval = 0.04
    /// How far Pofuduk goes for the finger's way: a little more than 1, so a thumb reaches both edges.
    public var dragSensitivity = 1.25
    /// Fairness: after one row of obstacles has passed, this much time to react stays before the next.
    public var reactionTime: TimeInterval = 0.4
    public var countdownStepDuration: TimeInterval = 0.8
    public var goDuration: TimeInterval = 0.6
    /// Where Pofuduk flies.
    public var playerLine = 0.83
    /// Where falling things appear, just above the field.
    public var spawnLine = -0.12
    public var firstArrival: TimeInterval = 3.0
    public var lightningWarning: TimeInterval = 1.1
    public var lightningStrike: TimeInterval = 0.3
    public var windWarning: TimeInterval = 0.9
    public var rowRewardChance = 0.55
    public var betweenRewardChance = 0.45
    /// Share of the rewards that are suns (the rest are stars).
    public var sunShare = 0.2
    public var shieldEarliest: TimeInterval = 8
    public var shieldMinimumInterval: TimeInterval = 14
    public var shieldChance = 0.12
    public var phases: [Phase] = Phase.standard

    public init() {}

    public static let standard = WeatherAdventureConfiguration()

    /// One third of a game. Values move evenly from `start` to `end` inside it.
    public struct Phase: Equatable, Sendable {
        public var level: WeatherAdventureLevel
        /// Share of the game's duration at which the phase begins (0 ... 1).
        public var from: Double
        public var start: WeatherAdventureDifficulty
        public var end: WeatherAdventureDifficulty

        public init(level: WeatherAdventureLevel, from: Double, start: WeatherAdventureDifficulty,
                    end: WeatherAdventureDifficulty) {
            self.level = level
            self.from = from
            self.start = start
            self.end = end
        }

        public static let standard: [Phase] = [
            Phase(level: .easy, from: 0,
                  start: WeatherAdventureDifficulty(fallSpeed: 0.34, rowInterval: 1.75, doubleLaneChance: 0,
                                                    windInterval: nil, lightning: 0.18, hail: 0.42, stormCloud: 0.40, ice: 0),
                  end: WeatherAdventureDifficulty(fallSpeed: 0.40, rowInterval: 1.50, doubleLaneChance: 0.12,
                                                  windInterval: nil, lightning: 0.18, hail: 0.42, stormCloud: 0.40, ice: 0)),
            Phase(level: .medium, from: 1.0 / 3,
                  start: WeatherAdventureDifficulty(fallSpeed: 0.45, rowInterval: 1.35, doubleLaneChance: 0.28,
                                                    windInterval: 8, lightning: 0.22, hail: 0.34, stormCloud: 0.24, ice: 0.20),
                  end: WeatherAdventureDifficulty(fallSpeed: 0.52, rowInterval: 1.15, doubleLaneChance: 0.40,
                                                  windInterval: 8, lightning: 0.22, hail: 0.34, stormCloud: 0.24, ice: 0.20)),
            Phase(level: .hard, from: 2.0 / 3,
                  start: WeatherAdventureDifficulty(fallSpeed: 0.60, rowInterval: 1.00, doubleLaneChance: 0.50,
                                                    windInterval: 6.5, lightning: 0.26, hail: 0.30, stormCloud: 0.20, ice: 0.24),
                  end: WeatherAdventureDifficulty(fallSpeed: 0.68, rowInterval: 0.85, doubleLaneChance: 0.65,
                                                  windInterval: 6.5, lightning: 0.26, hail: 0.30, stormCloud: 0.20, ice: 0.24))
        ]
    }

    public func level(at time: TimeInterval) -> WeatherAdventureLevel { phase(at: time).phase.level }

    public func difficulty(at time: TimeInterval) -> WeatherAdventureDifficulty {
        let (phase, progress) = phase(at: time)
        return phase.start.blended(with: phase.end, progress)
    }

    private func phase(at time: TimeInterval) -> (phase: Phase, progress: Double) {
        precondition(!phases.isEmpty, "a game needs a difficulty")
        let share = duration > 0 ? min(max(time / duration, 0), 1) : 0
        let index = phases.lastIndex { share >= $0.from - 1e-9 } ?? 0
        let phase = phases[index]
        let end = index + 1 < phases.count ? phases[index + 1].from : 1
        let progress = end > phase.from ? min(max((share - phase.from) / (end - phase.from), 0), 1) : 0
        return (phase, progress)
    }
}

public enum WeatherAdventureLevel: Int, Comparable, Sendable {
    case easy, medium, hard

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How hard the game is at one moment.
public struct WeatherAdventureDifficulty: Equatable, Sendable {
    /// Fall speed of an average object, field heights per second.
    public var fallSpeed: Double
    /// Wanted time between two rows of obstacles.
    public var rowInterval: TimeInterval
    /// Chance that a row blocks two lanes instead of one.
    public var doubleLaneChance: Double
    /// Time between wind gusts; nil = no wind.
    public var windInterval: TimeInterval?
    /// Relative frequency of the obstacles.
    public var lightning: Double
    public var hail: Double
    public var stormCloud: Double
    public var ice: Double

    public init(fallSpeed: Double, rowInterval: TimeInterval, doubleLaneChance: Double, windInterval: TimeInterval?,
                lightning: Double, hail: Double, stormCloud: Double, ice: Double) {
        self.fallSpeed = fallSpeed
        self.rowInterval = rowInterval
        self.doubleLaneChance = doubleLaneChance
        self.windInterval = windInterval
        self.lightning = lightning
        self.hail = hail
        self.stormCloud = stormCloud
        self.ice = ice
    }

    func blended(with other: Self, _ progress: Double) -> Self {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        var result = self
        result.fallSpeed = mix(fallSpeed, other.fallSpeed)
        result.rowInterval = mix(rowInterval, other.rowInterval)
        result.doubleLaneChance = mix(doubleLaneChance, other.doubleLaneChance)
        return result
    }
}
