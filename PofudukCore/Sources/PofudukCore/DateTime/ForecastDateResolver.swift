import Foundation

/// Resolves date references to local days in the place's time zone (DST- and midnight-safe).
public struct ForecastDateResolver: Sendable {
    public init() {}

    /// Start-of-day dates for the reference, in `timeZone`.
    public func days(for reference: DateReference, now: Date, timeZone: TimeZone) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        func plus(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today) ?? today }

        switch reference {
        case .today: return [today]
        case .tomorrow: return [plus(1)]
        case .inDays(let n): return [plus(max(0, n))]
        case .weekday(let target):
            let current = calendar.component(.weekday, from: today)
            return [plus((target - current + 7) % 7)]
        case .weekend:
            switch calendar.component(.weekday, from: today) {
            case 7: return [today, plus(1)]        // Saturday
            case 1: return [today]                 // Sunday
            case let w: return [plus(7 - w), plus(8 - w)]
            }
        case .calendarDay(let month, let day):
            return [next(month: month, day: day, today: today, justPassed: plus(-Self.justPassedDays), calendar: calendar)]
        }
    }

    /// A date named with its month that went by this recently means the one just gone, not next year's.
    private static let justPassedDays = 14

    private func next(month: Int?, day: Int, today: Date, justPassed: Date, calendar: Calendar) -> Date {
        let now = calendar.dateComponents([.year, .month], from: today)
        // "26 Aralık": this year or a later one (29 February waits for a leap year).
        // "ayın 26'sı": this month or a later one that has such a day.
        for step in 0...12 {
            var wanted = DateComponents()
            wanted.day = day
            if let month {
                wanted.year = (now.year ?? 0) + step
                wanted.month = month
            } else {
                let months = (now.month ?? 1) - 1 + step
                wanted.year = (now.year ?? 0) + months / 12
                wanted.month = months % 12 + 1
            }
            // `date(from:)` rolls a 31 April over into May: such a month has no such day.
            guard let date = calendar.date(from: wanted), calendar.component(.day, from: date) == day else { continue }
            if date >= today || (month != nil && step == 0 && date >= justPassed) { return date }
        }
        return today
    }

    /// The subset of `days` the snapshot actually covers (daily entry or at least one hourly entry).
    public func covered(_ days: [Date], in snapshot: WeatherSnapshot) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = snapshot.place.timeZone
        return days.filter { day in
            snapshot.daily.contains { calendar.isDate($0.date, inSameDayAs: day) }
                || snapshot.hourly.contains { calendar.isDate($0.time, inSameDayAs: day) }
        }
    }
}
