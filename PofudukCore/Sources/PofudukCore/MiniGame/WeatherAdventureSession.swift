import Foundation

/// Every state of the game on the home screen.
public enum WeatherAdventureStage: Equatable, Sendable {
    case normalHome, invitation, gameReady, countdown, playing, paused, gameOver, victory

    /// The character area has turned into the game.
    public var isPanelOpen: Bool {
        switch self {
        case .normalHome, .invitation: return false
        case .gameReady, .countdown, .playing, .paused, .gameOver, .victory: return true
        }
    }
}

/// The path from tapping Pofuduk to the result screen and back. Every method says whether it was allowed, so a
/// double tap can't start a second game.
public struct WeatherAdventureSession: Sendable {
    public private(set) var stage: WeatherAdventureStage = .normalHome
    public private(set) var engine: WeatherAdventureEngine?
    public let configuration: WeatherAdventureConfiguration
    private var countdownElapsed: TimeInterval = 0
    /// The countdown is the one after a pause.
    private var isResuming = false

    public init(configuration: WeatherAdventureConfiguration = .standard) {
        self.configuration = configuration
    }

    @discardableResult
    public mutating func invite() -> Bool { go(from: [.normalHome], to: .invitation) }

    @discardableResult
    public mutating func decline() -> Bool { go(from: [.invitation], to: .normalHome) }

    @discardableResult
    public mutating func accept() -> Bool { go(from: [.invitation], to: .gameReady) }

    /// A fresh game (from the start screen or "Tekrar Oyna"): full time and lives, no points, no shield.
    public mutating func start(aspect: Double, seed: UInt64? = nil) -> [WeatherAdventureEvent] {
        guard go(from: [.gameReady, .gameOver, .victory], to: .countdown) else { return [] }
        engine = WeatherAdventureEngine(configuration: configuration, aspect: aspect, seed: seed)
        countdownElapsed = 0
        isResuming = false
        return countdownLabel.map { [.countdown($0)] } ?? []
    }

    public mutating func advance(by seconds: TimeInterval) -> [WeatherAdventureEvent] {
        guard seconds > 0 else { return [] }
        switch stage {
        case .countdown:
            let before = countdownLabel
            countdownElapsed += seconds
            if countdownElapsed >= 3 * configuration.countdownStepDuration + configuration.goDuration - 1e-9 {
                stage = .playing
                return [.started]
            }
            if let label = countdownLabel, label != before { return [.countdown(label)] }
            return []
        case .playing:
            guard var game = engine else { return [] }
            let events = game.advance(by: seconds)
            engine = game
            if let outcome = game.outcome { stage = outcome == .victory ? .victory : .gameOver }
            return events
        default:
            return []
        }
    }

    @discardableResult
    public mutating func move(_ direction: Int) -> Bool {
        guard stage == .playing else { return false }
        return engine?.move(direction) ?? false
    }

    /// The finger moved across the field by this share of its width (negative = left).
    @discardableResult
    public mutating func drag(acrossFieldBy fraction: Double) -> Bool {
        guard stage == .playing else { return false }
        let lanes = fraction * Double(WeatherAdventureConfiguration.laneCount) * configuration.dragSensitivity
        return engine?.drag(by: lanes) ?? false
    }

    @discardableResult
    public mutating func pause() -> Bool { go(from: [.countdown, .playing], to: .paused) }

    /// Back from a pause through a new countdown, so nothing hits before the eyes are back on the field.
    public mutating func resume() -> [WeatherAdventureEvent] {
        guard go(from: [.paused], to: .countdown) else { return [] }
        countdownElapsed = 0
        isResuming = (engine?.elapsed ?? 0) > 0
        return countdownLabel.map { [.countdown($0)] } ?? []
    }

    /// Back to the normal home screen from anywhere.
    @discardableResult
    public mutating func quit() -> Bool {
        guard stage != .normalHome else { return false }
        stage = .normalHome
        engine = nil
        return true
    }

    /// "3", "2", "1", "BAŞLA!" while counting down.
    public var countdownLabel: String? {
        guard stage == .countdown else { return nil }
        let step = Int(countdownElapsed / max(configuration.countdownStepDuration, 0.01) + 1e-9)
        guard step < 3 else { return isResuming ? WeatherAdventureTexts.resumeGo : WeatherAdventureTexts.go }
        return String(3 - step)
    }

    public var characterState: WeatherAdventureCharacterState {
        switch stage {
        case .gameReady, .countdown: return .ready
        case .normalHome, .invitation: return .idle
        case .playing, .paused, .gameOver, .victory: return engine?.characterState ?? .idle
        }
    }

    public var result: WeatherAdventureResult? { engine?.result }

    private mutating func go(from allowed: [WeatherAdventureStage], to next: WeatherAdventureStage) -> Bool {
        guard allowed.contains(stage) else { return false }
        stage = next
        return true
    }
}
