import Foundation

/// Speech speed (seconds per letter) learned from the synthesizer's own word callbacks, so the mouth keeps
/// pace with the real voice, rate and rhythm instead of one fixed guess.
public struct SpeechPace: Equatable, Sendable {
    public private(set) var secondsPerLetter: TimeInterval
    public private(set) var rateMultiplier: Double

    /// Plausible speed; anything outside is a hiccup, not speech.
    static let bounds: ClosedRange<TimeInterval> = 0.035...0.16
    /// One word moves the estimate by at most this share of itself (a comma's pause stays harmless).
    private static let stepLimit = 0.4
    /// Weight of a new word against what is already known.
    private static let learningRate = 0.3

    public init(rateMultiplier: Double = 1) {
        let rate = max(0.5, rateMultiplier)
        self.rateMultiplier = rate
        self.secondsPerLetter = Self.clamped(SpokenWordCue.defaultSecondsPerLetter / rate)
    }

    /// The speech rate setting changed: what was learned is scaled, not thrown away.
    public mutating func setRate(_ rateMultiplier: Double) {
        let rate = max(0.5, rateMultiplier)
        guard rate != self.rateMultiplier else { return }
        secondsPerLetter = Self.clamped(secondsPerLetter * self.rateMultiplier / rate)
        self.rateMultiplier = rate
    }

    /// `word` started at `start` and the next word of the same sentence started at `next`.
    public mutating func observe(word: String, startedAt start: Date, nextStartedAt next: Date) {
        let letters = LipSync.letters(in: word).count
        let interval = next.timeIntervalSince(start)
        guard letters > 0, interval > 0 else { return }
        // The gap holds the word and the space after it (about one letter of time).
        let sample = interval / Double(letters + 1)
        let limited = min(max(sample, secondsPerLetter * (1 - Self.stepLimit)), secondsPerLetter * (1 + Self.stepLimit))
        secondsPerLetter = Self.clamped(secondsPerLetter * (1 - Self.learningRate) + limited * Self.learningRate)
    }

    private static func clamped(_ value: TimeInterval) -> TimeInterval {
        min(max(value, bounds.lowerBound), bounds.upperBound)
    }
}
