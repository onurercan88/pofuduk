import Foundation

/// The order of one `speak()` with the on-device voice, and when to give up on it: the system voice then takes over from the
/// sentence that is not there. Only counts; the caller renders, plays and measures the waiting.
public struct VoiceRun: Equatable, Sendable {
    /// Seconds to wait for the first sentence and for each following one, and for a player that stands still.
    public static let startPatience = 2.5, gapPatience = 1.5, stallPatience = 1.0
    /// Sentences rendered ahead of the one being heard.
    public static let prefetch = 2

    public enum Step: Equatable, Sendable {
        case wait, play(Int)
        /// The system voice speaks from here on. `late`: the sentence took too long, as opposed to an error.
        case system(from: Int, late: Bool)
        case done
    }

    private enum State: Equatable, Sendable { case waiting, rendered, failed }
    private var states: [State]
    private let first: Int
    private var current: Int

    public init(sentences: Int, from: Int = 0) {
        states = [State](repeating: .waiting, count: sentences)
        first = from
        current = from
    }

    public mutating func rendered(_ i: Int) { if states.indices.contains(i), states[i] == .waiting { states[i] = .rendered } }
    public mutating func failed(_ i: Int) { if states.indices.contains(i), states[i] == .waiting { states[i] = .failed } }
    public mutating func played(_ i: Int) { current = max(current, i + 1) }

    public func mayRender(_ i: Int) -> Bool { states.indices.contains(i) && i >= current && i <= current + Self.prefetch }

    /// - Parameter waited: seconds since `speak()`, or since the pause after the sentence before; not while paused or in the background.
    public func next(waited: Double) -> Step {
        guard current < states.count else { return .done }
        switch states[current] {
        case .rendered: return .play(current)
        case .failed: return .system(from: current, late: false)
        case .waiting:
            let patience = current == first ? Self.startPatience : Self.gapPatience
            return waited >= patience ? .system(from: current, late: true) : .wait
        }
    }
}

/// Whether the voice is worth trying in this run of the app: off after an error, or when the phone is too slow for it.
public struct VoiceHealth: Equatable, Sendable {
    /// Seconds the unheard first sentence may take.
    public static let slowWarmUp = 2.0
    public private(set) var isUsable = true
    private var lates = 0
    private var slowStarts = 0

    public init() {}
    public mutating func failed() { isUsable = false }
    public mutating func late() {
        lates += 1
        if lates >= 2 { isUsable = false }
    }
    public mutating func onTime() { lates = 0 }
    /// True: measure once more, the phone may just have been busy.
    public mutating func warmedUp(seconds: Double) -> Bool {
        guard seconds > Self.slowWarmUp else { slowStarts = 0; return false }
        slowStarts += 1
        if slowStarts >= 2 { isUsable = false }
        return slowStarts == 1
    }
    public mutating func reset() { self = VoiceHealth() }
}

/// Remembers across launches that the app died while the voice was working: an error in native code cannot be caught, and must not
/// stop the app from opening again and again. `stored` goes to a small file before and after each piece of work.
public struct VoiceGuard: Equatable, Sendable {
    private var crashes = 0
    private var isBusy = false

    /// - Parameter lastExitWasCrash: what the system says about it; nil when it does not say.
    public init(stored: String?, lastExitWasCrash: Bool?) {
        let parts = (stored ?? "").split(separator: " ").compactMap { Int($0) }
        guard parts.count == 2, parts[0] >= 0 else { return }
        crashes = min(parts[0], 9)
        if parts[1] == 1, lastExitWasCrash != false { crashes += 1 }
    }

    public var isUsable: Bool { crashes < 2 }
    public var stored: String { "\(crashes) \(isBusy ? 1 : 0)" }
    public mutating func begin() { isBusy = true }
    public mutating func end() { isBusy = false }
    /// Everything that was to be said was heard to its end. Not after each sentence: an error that always comes at the fourth one
    /// would never count twice.
    public mutating func proven() { crashes = 0 }
    /// The user switched the voice off and on.
    public mutating func reset() { crashes = 0; isBusy = false }
}

/// Rendered sentences, so that a repeated briefing starts at once. The oldest go first.
public struct VoiceCache {
    /// Samples: 8 MB, about 70 seconds.
    public static let capacity = 4_000_000
    private var entries: [(subtitle: String, rate: Double, sentence: VoiceSentence)] = []

    public init() {}
    public func sentence(_ subtitle: String, rate: Double) -> VoiceSentence? {
        entries.first { $0.subtitle == subtitle && $0.rate == rate }?.sentence
    }
    public mutating func store(_ sentence: VoiceSentence, subtitle: String, rate: Double) {
        entries.removeAll { $0.subtitle == subtitle && $0.rate == rate }
        guard sentence.samples.count <= Self.capacity else { return }
        entries.append((subtitle, rate, sentence))
        var total = entries.reduce(0) { $0 + $1.sentence.samples.count }
        while total > Self.capacity { total -= entries.removeFirst().sentence.samples.count }
    }
    public mutating func clear() { entries = [] }
}
