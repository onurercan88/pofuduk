import Foundation

/// Demo mode: made-up rain, sleet and snow drifting east, so the screen can be seen without a network.
/// The Android app draws the same (`RainMapSample.kt`).
public enum RainMapSample {
    private struct Shower {
        var kind: RainMapKind
        var longitude: Double
        var latitude: Double
        var width: Double
        var height: Double
        /// Millimetres in an hour, in the middle.
        var peak: Double
    }

    private static let showers = [
        Shower(kind: .rain, longitude: 27.2, latitude: 40.8, width: 2.4, height: 1.1, peak: 3),
        Shower(kind: .rain, longitude: 29.6, latitude: 37.2, width: 1.8, height: 0.9, peak: 6),
        Shower(kind: .rain, longitude: 33.0, latitude: 41.3, width: 1.6, height: 0.7, peak: 1.2),
        Shower(kind: .sleet, longitude: 35.6, latitude: 39.6, width: 1.1, height: 0.8, peak: 1.5),
        Shower(kind: .snow, longitude: 39.4, latitude: 39.6, width: 2.0, height: 1.0, peak: 2.4),
    ]
    private static let driftPerHour = 0.09
    private static let hourLevels = [0.2, 0.5, 1, 2.5, 5, 10]
    private static let periodLevels = [0.2, 1, 2.5, 5, 10, 20]
    private static let totalLevels = [0.2, 2.5, 5, 10, 25, 50]

    public static func content(now: Date) -> RainMapContent {
        let hour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        // Periods begin at 00, 06, 12 and 18 o'clock in Turkey (UTC+3).
        let turkey = 3.0 * 3600, period = 6.0 * 3600
        let first = Date(timeIntervalSince1970: ((now.timeIntervalSince1970 + turkey) / period).rounded(.down) * period - turkey)
        func frame(_ start: Date, hours: Int, levels: [Double]) -> RainMapFrame {
            let middle = start.addingTimeInterval(Double(hours) * 1800).timeIntervalSince(hour) / 3600
            return RainMapFrame(start: start, hours: hours, areas: areas(hoursOn: middle, hours: hours, levels: levels))
        }
        return RainMapContent(
            publishedAt: now, bounds: RainMap.coverage, attribution: "Örnek veri — gerçek tahmin değil",
            hours: (0..<RainMap.hoursShown).map { frame(hour.addingTimeInterval(Double($0) * 3600), hours: 1, levels: hourLevels) },
            hourLevels: hourLevels,
            periods: (0..<RainMap.periodsShown).map { frame(first.addingTimeInterval(Double($0) * period), hours: 6, levels: periodLevels) },
            periodLevels: periodLevels,
            total: frame(first, hours: 24, levels: totalLevels), totalLevels: totalLevels)
    }

    private static func areas(hoursOn: Double, hours: Int, levels: [Double]) -> [RainMapArea] {
        // A shower that moves on leaves less at each place, over a wider strip.
        let amount = Double(hours).squareRoot(), stretch = Double(hours) * driftPerHour / 2
        return showers.flatMap { shower in
            levels.enumerated().compactMap { level, millimetres in
                let part = shower.peak * amount / millimetres
                guard part > 1 else { return nil }
                let size = log(part).squareRoot() * 0.62
                let ring = (0..<36).map { step in
                    let angle = Double(step) / 36 * 2 * .pi
                    // Not quite round.
                    let wobble = 1 + 0.12 * sin(3 * angle + shower.longitude) + 0.06 * cos(5 * angle)
                    return Coordinate(
                        latitude: clamped(shower.latitude + shower.height * size * wobble * sin(angle), RainMap.coverage.south, RainMap.coverage.north),
                        longitude: clamped(shower.longitude + hoursOn * driftPerHour + (shower.width + stretch) * size * wobble * cos(angle),
                                           RainMap.coverage.west, RainMap.coverage.east))
                }
                return RainMapArea(kind: shower.kind, level: level, shapes: [[ring]])
            }
        }
    }

    private static func clamped(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max(value, low), high) }
}
