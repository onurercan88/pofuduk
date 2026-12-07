import Foundation

public enum TrafficLevel: Equatable, Sendable {
    case free, moderate, heavy

    public var turkishName: String {
        switch self {
        case .free: return "akıcı"
        case .moderate: return "hafif yoğun"
        case .heavy: return "yoğun"
        }
    }
}

/// A drive time now, optionally next to the same drive at night (no traffic), and what it says about traffic.
public struct TrafficReading: Equatable, Sendable {
    public let nowSeconds: Double
    /// The same drive without traffic (for example a night-time departure), when it is known.
    public let baselineSeconds: Double?
    /// Road distance of the route.
    public let distanceKm: Double

    public init(nowSeconds: Double, baselineSeconds: Double? = nil, distanceKm: Double) {
        self.nowSeconds = nowSeconds
        self.baselineSeconds = baselineSeconds
        self.distanceKm = distanceKm
    }

    /// Extra minutes compared with the baseline; never negative.
    public var delaySeconds: Double? {
        baselineSeconds.map { max(0, nowSeconds - $0) }
    }

    /// Now divided by the baseline (1 = as fast as without traffic).
    public var ratio: Double? {
        guard let baselineSeconds, baselineSeconds > 0 else { return nil }
        return nowSeconds / baselineSeconds
    }

    /// Extra time below which the road is called free whatever the ratio (a short drive 3 min slower is no jam).
    public static let freeBelowDelaySeconds = 300.0
    /// Extra time a "yoğun" needs (a 40 % longer drive that is only 6 min slower is "hafif yoğun").
    public static let heavyFromDelaySeconds = 480.0

    /// Extra time that is never "akıcı": a jam when it is also 15 % longer or more (21 min on a 56 min drive is
    /// 1.38×), "hafif yoğun" on a long drive where it is a small share (25 min on a drive of five hours).
    public static let longDelaySeconds = 1200.0

    /// First guesses from the phone measurements (free: under 15 % or 5 min extra; heavy: from 40 % and 8 min
    /// extra, or 20 min and 15 %; otherwise moderate); to be tuned with more measurements.
    public var level: TrafficLevel? {
        guard let ratio, let delaySeconds else { return nil }
        if delaySeconds >= Self.longDelaySeconds { return ratio >= 1.15 ? .heavy : .moderate }
        if ratio < 1.15 || delaySeconds < Self.freeBelowDelaySeconds { return .free }
        if ratio < 1.4 || delaySeconds < Self.heavyFromDelaySeconds { return .moderate }
        return .heavy
    }

    public var averageSpeedKmh: Double {
        guard nowSeconds > 0 else { return 0 }
        return distanceKm / (nowSeconds / 3600)
    }
}

public enum TrafficDurationFormatter {
    /// "55 dk", "1 sa", "1 sa 30 dk"; under half a minute is "1 dk'dan az".
    public static func format(seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "1 dk'dan az" }
        if minutes < 60 { return "\(minutes) dk" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) sa" : "\(hours) sa \(rest) dk"
    }
}

public enum TrafficTiming {
    /// The next time it is `hour`:00 on the clock of `timeZone`, strictly after `date`. A night-time
    /// departure stands in for "no traffic".
    public static func nextNight(after date: Date, timeZone: TimeZone, hour: Int = 3) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, second: 0),
                                 matchingPolicy: .nextTime) ?? date.addingTimeInterval(24 * 3600)
    }
}
