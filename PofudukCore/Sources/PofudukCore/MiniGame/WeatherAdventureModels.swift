import Foundation

/// What falls from the sky. Everything in the game is made up: none of it is a forecast or a warning.
public enum WeatherAdventureKind: String, CaseIterable, Sendable {
    case lightning, hail, stormCloud, ice
    case star, sun, umbrella

    /// Collision categories: what touching it does.
    public enum Category: Sendable { case hazard, reward, shield }

    public var category: Category {
        switch self {
        case .lightning, .hail, .stormCloud, .ice: return .hazard
        case .star, .sun: return .reward
        case .umbrella: return .shield
        }
    }

    public var isHazard: Bool { category == .hazard }

    /// Width and height in lane widths: used both to draw it and to detect a collision.
    public func size(isLarge: Bool) -> (width: Double, height: Double) {
        switch self {
        case .lightning: return (0.55, 0.9)
        case .hail: return isLarge ? (0.52, 0.52) : (0.34, 0.34)
        case .stormCloud: return isLarge ? (0.86, 0.58) : (0.68, 0.45)
        case .ice: return isLarge ? (0.56, 0.56) : (0.44, 0.44)
        case .star: return (0.44, 0.44)
        case .sun: return (0.54, 0.54)
        case .umbrella: return (0.6, 0.6)
        }
    }

    /// How fast it falls compared with the level's average. Lightning does not fall: it strikes.
    func speedFactor(isLarge: Bool) -> Double {
        switch self {
        case .lightning: return 1
        case .hail: return isLarge ? 1.08 : 1.2
        case .stormCloud: return isLarge ? 0.75 : 0.85
        case .ice: return 1
        case .star: return 0.95
        case .sun: return 0.9
        case .umbrella: return 0.85
        }
    }
}

/// One thing in the sky. Where it is follows from the time alone, so a pause or a slow frame changes nothing.
public struct WeatherAdventureObject: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: WeatherAdventureKind
    public let isLarge: Bool
    /// The lane it passes Pofuduk's line in.
    public let lane: Int
    /// Ice slides in from a neighbouring lane high up; everything else starts in `lane`.
    public let startLane: Int
    /// When it reaches Pofuduk's line (lightning: when it strikes).
    public let arrival: TimeInterval
    /// Field heights per second.
    public let speed: Double
    /// When it first shows (lightning: when its warning does).
    public let appearsAt: TimeInterval

    public init(id: Int, kind: WeatherAdventureKind, isLarge: Bool = false, lane: Int, startLane: Int? = nil,
                arrival: TimeInterval, speed: Double, appearsAt: TimeInterval) {
        self.id = id
        self.kind = kind
        self.isLarge = isLarge
        self.lane = lane
        self.startLane = startLane ?? lane
        self.arrival = arrival
        self.speed = speed
        self.appearsAt = appearsAt
    }

    public var size: (width: Double, height: Double) { kind.size(isLarge: isLarge) }

    /// Centre, as a fraction of the field's height from the top.
    public func y(at time: TimeInterval, playerLine: Double) -> Double {
        guard kind != .lightning else { return playerLine }
        return playerLine - speed * (arrival - time)
    }

    /// Centre, in lanes (0 = middle of the left lane).
    public func x(at time: TimeInterval, playerLine: Double) -> Double {
        switch kind {
        case .ice where startLane != lane:
            // Slides across between 12 % and 42 % of the way down: done long before it reaches Pofuduk.
            let p = min(max((y(at: time, playerLine: playerLine) - 0.12) / 0.30, 0), 1)
            let smooth = p * p * (3 - 2 * p)
            return Double(startLane) + Double(lane - startLane) * smooth
        case .stormCloud:
            return Double(lane) + 0.07 * sin((time - arrival) * 2.4)
        default:
            return Double(lane)
        }
    }
}

/// A gust that pushes Pofuduk one lane to the side. The controls keep working.
public struct WeatherAdventureWind: Equatable, Sendable, Identifiable {
    public let id: Int
    /// -1 = to the left, 1 = to the right.
    public let direction: Int
    /// When it pushes; announced `windWarning` earlier.
    public let time: TimeInterval
}

public enum WeatherAdventureOutcome: Equatable, Sendable {
    case victory, gameOver
}

/// What Pofuduk is doing, for his look.
public enum WeatherAdventureCharacterState: Equatable, Sendable {
    case idle, ready, movingLeft, movingRight, dodging, hit, shielded, happy, gameOver, victory

    /// The face of the existing character that goes with it.
    public var mood: CharacterMood {
        switch self {
        case .idle, .movingLeft, .movingRight, .dodging, .shielded: return .idle
        case .ready, .happy: return .happy
        case .hit: return .surprised
        case .gameOver: return .sad
        case .victory: return .celebrating
        }
    }
}

public enum WeatherAdventureEvent: Equatable, Sendable {
    case countdown(String)
    case started
    case lightningWarning(lane: Int, id: Int)
    case windWarning(direction: Int)
    case windPushed(direction: Int)
    case collected(WeatherAdventureKind, points: Int, id: Int)
    case shieldGained(id: Int)
    /// The umbrella took the blow: no life lost.
    case shieldUsed(id: Int)
    case damaged(livesLeft: Int, id: Int)
    case finished(WeatherAdventureOutcome)
}
