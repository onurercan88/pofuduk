import Foundation

/// How far the kick-off time of a fixture can be trusted. No source has a "confirmed" flag, so it is judged by
/// the time of day and the distance (MATCHDAY.md, "Facts that shape the code").
public enum KickoffConfidence: String, Equatable, Sendable {
    /// A time of day within 10 days, or any timed UEFA match: say the hour.
    case final
    /// A time of day more than 10 days away: a template slot that the league may still move.
    case provisional
    /// Only the day is known (date only, midnight placeholder, or nothing): say "saat kesinleşmedi".
    case unknown
}

public enum KickoffRule {
    /// Up to this far ahead (inclusive) a league time counts as final.
    public static let finalWithinHours = 240

    /// No kick-off, or one at exactly 00:00:00 UTC (the placeholder that feeds use for "some time that day"; checked
    /// first, so even a UEFA match with it is unknown): `.unknown`. A UEFA match with a real time: `.final`. Any other
    /// match is `.final` up to `finalWithinHours` ahead (a match in the past included), `.provisional` beyond.
    public static func classify(_ fixture: MatchFixture, now: Date) -> KickoffConfidence {
        guard let kickoff = fixture.kickoffUtc, !isMidnightUtc(kickoff) else { return .unknown }
        if fixture.isUefa { return .final }
        // A match in the past is negative here and so is final too.
        return kickoff.timeIntervalSince(now) <= Double(finalWithinHours) * 3600 ? .final : .provisional
    }

    private static func isMidnightUtc(_ instant: Date) -> Bool {
        instant.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0
    }
}
