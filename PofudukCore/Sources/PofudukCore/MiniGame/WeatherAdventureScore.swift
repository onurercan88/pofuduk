import Foundation

/// The points of one game. Counts only ever go up, so a score can't be negative or run backwards.
public struct WeatherAdventureScore: Equatable, Sendable {
    public private(set) var stars = 0
    public private(set) var suns = 0
    public private(set) var survivedSeconds = 0
    private let starPoints: Int
    private let sunPoints: Int
    private let pointsPerSecond: Int

    public init(configuration: WeatherAdventureConfiguration = .standard) {
        starPoints = max(0, configuration.starPoints)
        sunPoints = max(0, configuration.sunPoints)
        pointsPerSecond = max(0, configuration.pointsPerSecond)
    }

    public var total: Int { stars * starPoints + suns * sunPoints + survivedSeconds * pointsPerSecond }

    /// Returns the points just won (0 for anything that isn't a reward).
    @discardableResult
    public mutating func collect(_ kind: WeatherAdventureKind) -> Int {
        switch kind {
        case .star:
            stars += 1
            return starPoints
        case .sun:
            suns += 1
            return sunPoints
        default:
            return 0
        }
    }

    /// Whole seconds survived so far; a smaller value is ignored.
    public mutating func survive(seconds: Int) {
        if seconds > survivedSeconds { survivedSeconds = seconds }
    }
}

/// The end of a game, as the result screen shows it.
public struct WeatherAdventureResult: Equatable, Sendable {
    public let outcome: WeatherAdventureOutcome
    public let score: Int
    public let stars: Int
    public let suns: Int
    public let livesLeft: Int
    public let livesLost: Int
    public let shieldsUsed: Int
    public let survivedSeconds: Int
    public var bestScore = 0
    public var isNewRecord = false
}

/// The best score stays on the device.
public protocol WeatherAdventureScoreStore: Sendable {
    func bestScore() -> Int
    func save(bestScore: Int)
    func clear()
}

public final class UserDefaultsWeatherAdventureScoreStore: WeatherAdventureScoreStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "pofuduk.adventureBestScore"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func bestScore() -> Int { max(0, defaults.integer(forKey: key)) }
    public func save(bestScore: Int) { defaults.set(max(0, bestScore), forKey: key) }
    public func clear() { defaults.removeObject(forKey: key) }
}

public struct WeatherAdventureScoreManager: Sendable {
    private let store: WeatherAdventureScoreStore

    public init(store: WeatherAdventureScoreStore) { self.store = store }

    public var bestScore: Int { store.bestScore() }

    /// Stores the score if it beats the best one and fills in the record fields of the result.
    public func record(_ result: WeatherAdventureResult) -> WeatherAdventureResult {
        var result = result
        let previous = store.bestScore()
        if result.score > previous { store.save(bestScore: result.score) }
        result.bestScore = max(previous, result.score)
        result.isNewRecord = result.score > previous
        return result
    }
}
