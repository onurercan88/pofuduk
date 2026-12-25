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
    /// How many of the coming days at the ground are told, today included.
    public static let listedDays = 5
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
        // `startOfDay` again after adding days: where midnight is skipped (Azores in March) a day starts at 01.00.
        let windowEnd = calendar.date(byAdding: .day, value: max(forecastDays, 0), to: today).map(calendar.startOfDay(for:)) ?? today

        if confidence != .unknown, let kickoff = fixture.kickoffUtc {
            if now.timeIntervalSince(kickoff) > Double(matchHours) * 3600 { return .passed }
            return kickoff < windowEnd ? .hourly(kickoff: kickoff) : .outOfRange
        }

        guard let dayStart = dayStart(of: fixture, calendar: calendar),
              let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart).map(calendar.startOfDay(for:)) else { return .outOfRange }
        if dayEnd <= now { return .passed }
        return dayStart < windowEnd ? .dayOnly(dayStart: dayStart, dayEnd: dayEnd) : .outOfRange
    }

    /// The local midnight of the match's day: its date as written, read in `calendar`'s zone (the stadium's). With no date
    /// it is the local day of the kick-off; the placeholder "midnight UTC" is a date too, not the evening before in a zone
    /// west of UTC.
    static func dayStart(of fixture: MatchFixture, calendar: Calendar) -> Date? {
        if let text = fixture.dateOnly, let day = MatchDayDates.parseDateOnly(text) {
            return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)).map(calendar.startOfDay(for:))
        }
        guard let kickoff = fixture.kickoffUtc else { return nil }
        guard KickoffRule.isMidnightUtc(kickoff) else { return calendar.startOfDay(for: kickoff) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = MatchDayDates.timeZone(nil)
        return calendar.date(from: utc.dateComponents([.year, .month, .day], from: kickoff)).map(calendar.startOfDay(for:))
    }
}
