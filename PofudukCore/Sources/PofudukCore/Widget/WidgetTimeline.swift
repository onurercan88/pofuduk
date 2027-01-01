import Foundation

/// The moments at which the widget looks different, known in advance from the stored forecast.
public enum WidgetTimeline {
    /// Ascending, without doubles, all after `now`. The stored hours decide, not the clock's: some zones are half an
    /// hour off.
    public static func changes(_ forecast: WidgetForecast, after now: Date) -> [Date] {
        let end = forecast.expiredFrom
        let hours = forecast.snapshot.hourly.map(\.time)
        var moments = Set(hours.filter { $0 < end })
        // Where the next hour is missing, this one still ends after an hour.
        for hour in hours where hour.addingTimeInterval(3600) < end { moments.insert(hour.addingTimeInterval(3600)) }
        // The reading ends here, unless a stored hour follows at once anyway.
        let readingEnd = forecast.snapshot.expiresAt
        let hourFollows = hours.contains { $0 >= readingEnd && $0 <= readingEnd.addingTimeInterval(5 * 60) }
        if readingEnd < end, !hourFollows { moments.insert(readingEnd) }
        // Day and night change the look in the middle of an hour.
        for sun in forecast.snapshot.daily.flatMap({ [$0.sunrise, $0.sunset] }).compactMap({ $0 }) where sun < end {
            moments.insert(sun)
        }
        moments.insert(end)
        return moments.filter { $0 > now }.sorted()
    }

    /// One entry of the iPhone's timeline for each.
    public static func entryDates(_ forecast: WidgetForecast?, now: Date) -> [Date] {
        [now] + (forecast.map { changes($0, after: now) } ?? [])
    }
}
