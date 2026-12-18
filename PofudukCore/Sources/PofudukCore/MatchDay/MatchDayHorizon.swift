import Foundation

/// What the "Maç günü" card can show for a match, decided from the clock.
public enum MatchDayPlan: Equatable, Sendable {
    /// The kick-off hour is inside the forecast: show that hour (and the hours around it).
    case hourly(kickoff: Date)
    /// Only the day is known (or the kick-off time is not trusted): show the whole local day [dayStart, dayEnd).
    case dayOnly(dayStart: Date, dayEnd: Date)
    /// Over: the kick-off was more than 3 hours ago, or the day has ended.
    case passed
    /// Beyond the forecast: "henüz tahmin yok".
    case outOfRange
}

public enum MatchDayHorizon {
    /// How many local days the app's forecast reaches, today included (about 10).
    public static let forecastDays = 10
    /// A match is still "now" this long after its kick-off.
    public static let matchHours = 3

    /// `zone` is the stadium's IANA time zone (nil or unknown: UTC). The forecast window runs from now to the local
    /// midnight that ends `forecastDays` local days counting today (a day is 23, 24 or 25 hours across a clock
    /// change). An instant on the window's end belongs to the day after: out of range.
    public static func plan(_ fixture: MatchFixture, confidence: KickoffConfidence, now: Date, zone: String?,
                            forecastDays: Int = MatchDayHorizon.forecastDays) -> MatchDayPlan {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MatchDayDates.timeZone(zone)
        let today = calendar.startOfDay(for: now)
        let windowEnd = calendar.date(byAdding: .day, value: max(forecastDays, 0), to: today) ?? today

        if confidence != .unknown, let kickoff = fixture.kickoffUtc {
            if now.timeIntervalSince(kickoff) > Double(matchHours) * 3600 { return .passed }
            return kickoff < windowEnd ? .hourly(kickoff: kickoff) : .outOfRange
        }

        // The day: its date as written, read in the stadium's zone; with no date, the local day of the kick-off.
        let dayStart: Date
        if let text = fixture.dateOnly, let day = MatchDayDates.parseDateOnly(text) {
            guard let start = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else {
                return .outOfRange
            }
            dayStart = calendar.startOfDay(for: start)
        } else if let kickoff = fixture.kickoffUtc {
            dayStart = calendar.startOfDay(for: kickoff)
        } else {
            return .outOfRange
        }
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return .outOfRange }
        if dayEnd <= now { return .passed }
        return dayStart < windowEnd ? .dayOnly(dayStart: dayStart, dayEnd: dayEnd) : .outOfRange
    }
}
