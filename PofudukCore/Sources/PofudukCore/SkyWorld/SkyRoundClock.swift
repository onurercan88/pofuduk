import Foundation

public enum SkyRoundStage: Equatable, Sendable {
    /// The rules card; nothing moves.
    case intro
    /// "3, 2, 1, Başla!" — the field is shown but time does not run for the game.
    case countdown
    case playing
    /// The player's pause, or the app being away. No game time passes.
    case paused
    case finished
}

/// The stage machine every timed mini game shares: rules → countdown → playing ⇄ paused → finished. It decides how
/// much of a time step belongs to the game itself, so a pause, the countdown or a call while the app was away never
/// costs the player any game time.
public struct SkyRoundClock: Equatable, Sendable {
    public static let countdownSteps = 3
    public static let stepDuration: TimeInterval = 0.8
    public static let goDuration: TimeInterval = 0.6

    public private(set) var stage: SkyRoundStage = .intro
    /// Seconds into the countdown (0 ... steps × step + go).
    public private(set) var countdownElapsed: TimeInterval = 0
    private var resumeStage: SkyRoundStage = .playing

    public init() {}

    private var countdownTotal: TimeInterval { Double(Self.countdownSteps) * Self.stepDuration + Self.goDuration }

    /// "3", "2", "1", then "BAŞLA!" while the countdown runs; nil otherwise.
    public var countdownLabel: String? {
        guard stage == .countdown else { return nil }
        let step = Int(countdownElapsed / Self.stepDuration)
        return step < Self.countdownSteps ? String(Self.countdownSteps - step) : "BAŞLA!"
    }

    public mutating func start() {
        guard stage == .intro else { return }
        stage = .countdown
        countdownElapsed = 0
    }

    /// A puzzle has nothing to count down to: play begins at once.
    public mutating func startWithoutCountdown() {
        guard stage == .intro else { return }
        stage = .playing
    }

    public mutating func pause() {
        guard stage == .playing || stage == .countdown else { return }
        resumeStage = stage
        stage = .paused
    }

    public mutating func resume() {
        guard stage == .paused else { return }
        stage = resumeStage
    }

    public mutating func finish() { stage = .finished }

    public mutating func restart() {
        stage = .intro
        countdownElapsed = 0
    }

    /// Feeds real time in; returns the part that is game time (zero unless playing; the part of a step that goes past
    /// the end of the countdown counts as game time).
    public mutating func tick(by dt: TimeInterval) -> TimeInterval {
        guard dt > 0 else { return 0 }
        switch stage {
        case .playing:
            return dt
        case .countdown:
            countdownElapsed += dt
            guard countdownElapsed >= countdownTotal else { return 0 }
            let surplus = countdownElapsed - countdownTotal
            stage = .playing
            return surplus
        case .intro, .paused, .finished:
            return 0
        }
    }
}
