import Foundation

/// Where things are on a field of a given shape, and whether they touch Pofuduk.
public struct WeatherAdventureCollision: Equatable, Sendable {
    /// Pofuduk's hit box in lane widths: a little smaller than he is drawn, so a near miss stays a miss.
    public static let playerSize = (width: 0.6, height: 0.5)

    /// Field height divided by field width.
    public let aspect: Double
    private let playerLine: Double
    private let lightningStrike: TimeInterval

    public init(aspect: Double, configuration: WeatherAdventureConfiguration = .standard) {
        self.aspect = aspect.isFinite ? min(max(aspect, 0.8), 2.5) : 1.5
        playerLine = configuration.playerLine
        lightningStrike = configuration.lightningStrike
    }

    /// Half the vertical distance at which an object of this height touches Pofuduk, in field heights.
    private func reach(height: Double) -> Double {
        (height + Self.playerSize.height) / 2 / (Double(WeatherAdventureConfiguration.laneCount) * aspect)
    }

    /// How long before and after its arrival an obstacle can hit (used to space the rows fairly).
    public func dangerWindow(_ object: WeatherAdventureObject) -> (before: TimeInterval, after: TimeInterval) {
        if object.kind == .lightning { return (0, lightningStrike) }
        let half = reach(height: object.size.height) / max(object.speed, 0.01)
        return (half, half)
    }

    public func touches(_ object: WeatherAdventureObject, at time: TimeInterval, playerX: Double) -> Bool {
        let across = abs(object.x(at: time, playerLine: playerLine) - playerX)
        guard across < (object.size.width + Self.playerSize.width) / 2 else { return false }
        if object.kind == .lightning {
            return time >= object.arrival && time <= object.arrival + lightningStrike
        }
        return abs(object.y(at: time, playerLine: playerLine) - playerLine) < reach(height: object.size.height)
    }
}

/// Turns the game's lanes and fractions into points of a field of any size.
public struct WeatherAdventureLayout: Equatable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = max(width, 1)
        self.height = max(height, 1)
    }

    public var aspect: Double { height / width }
    public var laneWidth: Double { width / Double(WeatherAdventureConfiguration.laneCount) }

    /// Horizontal centre of a position given in lanes.
    public func x(lane position: Double) -> Double { laneWidth * (position + 0.5) }

    /// Vertical position for a fraction from the top, with the origin at the bottom (SpriteKit).
    public func y(fraction: Double) -> Double { height * (1 - fraction) }

    public func points(lanes: Double) -> Double { lanes * laneWidth }
}
