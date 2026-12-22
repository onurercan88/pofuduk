import Foundation

public enum KickoffHours {
    /// The hourly forecast around a kick-off: the hour before, the hour that contains it, and the two after (at most
    /// 4 entries, fewer where the forecast starts or ends). Hours are stamped with their start, like everywhere else
    /// in the app: an entry belongs to the kick-off hour when `start <= kickoff < start + 1 h`. `zone` (the stadium's
    /// IANA id; nil means UTC) only matters when the forecast has no entry for that hour: the hour is then the local
    /// clock hour of the kick-off.
    public static func slice(_ hourly: [HourlyForecast], kickoff: Date, zone: String?) -> [HourlyForecast] {
        let ordered = hourly.sorted { $0.time < $1.time }
        let hourStart: Date
        if let inside = ordered.last(where: { $0.time <= kickoff && kickoff < $0.time.addingTimeInterval(3600) }) {
            hourStart = inside.time
        } else {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = MatchDayDates.timeZone(zone)
            hourStart = calendar.dateInterval(of: .hour, for: kickoff)?.start ?? kickoff
        }
        let from = hourStart.addingTimeInterval(-3600)
        let until = hourStart.addingTimeInterval(3 * 3600)
        return ordered.filter { $0.time >= from && $0.time < until }
    }

    /// How long a match keeps people at the ground: two halves, the break and the added time.
    public static let matchSeconds: TimeInterval = 2 * 3600

    /// The hours of the match itself, for what is said about it: every entry that overlaps the two hours from the
    /// kick-off (20.00: two entries, 20.30: three), without the ones already over at `now`.
    public static func during(_ hourly: [HourlyForecast], kickoff: Date, now: Date) -> [HourlyForecast] {
        let from = max(kickoff, now)
        let until = kickoff.addingTimeInterval(matchSeconds)
        return hourly.sorted { $0.time < $1.time }
            .filter { $0.time < until && $0.time.addingTimeInterval(3600) > from }
    }
}
