import Foundation

/// Date arithmetic for the match-day code that needs neither `Calendar` nor `DateFormatter`: a calendar date plus a
/// time of day in UTC becomes an instant by plain arithmetic, so parsing a big calendar file stays fast and gives the
/// same answer on every platform (the Android core does the same sums).
enum MatchDayDates {
    /// Days between 1970-01-01 and the (proleptic Gregorian) date.
    static func daysSinceEpoch(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    static func isValidDate(year: Int, month: Int, day: Int) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1 else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }

    /// The instant of a UTC date and time; nil when any part is out of range.
    static func utcInstant(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) -> Date? {
        guard isValidDate(year: year, month: month, day: day),
              (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return nil }
        let seconds = daysSinceEpoch(year: year, month: month, day: day) * 86_400 + hour * 3600 + minute * 60 + second
        return Date(timeIntervalSince1970: Double(seconds))
    }

    /// "yyyy-MM-dd" (exactly that shape) as year, month, day; nil when it is not a real date.
    static func parseDateOnly(_ text: String) -> (year: Int, month: Int, day: Int)? {
        let b = Array(text.utf8)
        guard b.count == 10, b[4] == 0x2D, b[7] == 0x2D,
              let y = number(b, 0, 4), let m = number(b, 5, 2), let d = number(b, 8, 2),
              isValidDate(year: y, month: m, day: d) else { return nil }
        return (y, m, d)
    }

    static func dateOnlyString(year: Int, month: Int, day: Int) -> String {
        "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    /// "2026-12-18T17:00:00Z" (fractional seconds are dropped; "+03:00" / "+0300" offsets are applied).
    static func parseIsoInstant(_ text: String) -> Date? {
        let b = Array(text.utf8)
        guard b.count >= 20, b[4] == 0x2D, b[7] == 0x2D, b[10] == 0x54, b[13] == 0x3A, b[16] == 0x3A,
              let y = number(b, 0, 4), let mo = number(b, 5, 2), let d = number(b, 8, 2),
              let h = number(b, 11, 2), let mi = number(b, 14, 2), let s = number(b, 17, 2) else { return nil }
        var i = 19
        if b[i] == 0x2E {
            i += 1
            let digitsStart = i
            while i < b.count, b[i] >= 0x30, b[i] <= 0x39 { i += 1 }
            if i == digitsStart { return nil }
        }
        guard i < b.count else { return nil }
        var offsetSeconds = 0
        if b[i] == 0x5A {
            guard i == b.count - 1 else { return nil }
        } else if b[i] == 0x2B || b[i] == 0x2D {
            let sign = b[i] == 0x2B ? 1 : -1
            let rest = b.count - i - 1
            guard let oh = number(b, i + 1, 2) else { return nil }
            let om: Int?
            if rest == 5, b[i + 3] == 0x3A { om = number(b, i + 4, 2) } else if rest == 4 { om = number(b, i + 3, 2) } else { return nil }
            guard let minutes = om, oh <= 23, minutes <= 59 else { return nil }
            offsetSeconds = sign * (oh * 3600 + minutes * 60)
        } else {
            return nil
        }
        guard let utc = utcInstant(year: y, month: mo, day: d, hour: h, minute: mi, second: s) else { return nil }
        return utc.addingTimeInterval(-Double(offsetSeconds))
    }

    /// The stadium's zone; no id or an unknown one means UTC.
    static func timeZone(_ identifier: String?) -> TimeZone {
        if let identifier, let zone = TimeZone(identifier: identifier) { return zone }
        return TimeZone(secondsFromGMT: 0) ?? .current
    }

    /// `count` ASCII digits of `bytes` starting at `from`; nil when any of them is not a digit or the range is short.
    static func number(_ bytes: [UInt8], _ from: Int, _ count: Int) -> Int? {
        guard from >= 0, from + count <= bytes.count else { return nil }
        var value = 0
        for i in from..<(from + count) {
            let b = bytes[i]
            guard b >= 0x30, b <= 0x39 else { return nil }
            value = value * 10 + Int(b - 0x30)
        }
        return value
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
    }
}
