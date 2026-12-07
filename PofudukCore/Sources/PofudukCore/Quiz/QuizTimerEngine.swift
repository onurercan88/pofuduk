import Foundation

/// How pressing the countdown is. The screen shows it with words, an icon and motion, never with colour alone.
public enum QuizTimerUrgency: Int, Comparable, Sendable {
    case calm, halfway, attention, critical

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A countdown kept as a start time, not as a counter: time passed in the background counts, and redrawing the
/// screen cannot restart it.
public struct QuizTimerEngine: Equatable, Sendable {
    public let limit: TimeInterval
    public private(set) var startedAt: Date?
    public private(set) var stoppedAt: Date?

    public init(limit: TimeInterval) { self.limit = limit }

    public var isRunning: Bool { startedAt != nil && stoppedAt == nil }
    /// When the time is up; nil before the start.
    public var deadline: Date? { startedAt?.addingTimeInterval(limit) }

    /// Only the first call starts it.
    public mutating func start(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    public mutating func stop(at now: Date) {
        if isRunning { stoppedAt = now }
    }

    public func remaining(at now: Date) -> TimeInterval {
        guard let startedAt else { return limit }
        let elapsed = (stoppedAt ?? now).timeIntervalSince(startedAt)
        return min(limit, max(0, limit - elapsed))
    }

    /// The number shown: 30 until the first full second has passed, 1 during the last second, then 0.
    public func remainingSeconds(at now: Date) -> Int { Int(remaining(at: now).rounded(.up)) }

    public func fractionRemaining(at now: Date) -> Double { limit > 0 ? remaining(at: now) / limit : 0 }

    public func isExpired(at now: Date) -> Bool { startedAt != nil && remaining(at: now) <= 0 }

    /// The last 5 and 10 seconds, then the second half of the time.
    public func urgency(at now: Date) -> QuizTimerUrgency {
        let left = remainingSeconds(at: now)
        if left <= 5 { return .critical }
        if left <= 10 { return .attention }
        return remaining(at: now) <= limit / 2 ? .halfway : .calm
    }
}
