import Foundation

extension WatchGlance {
    /// The moment `freshness` turns `.expired` for good: 6 hours after the retrieval, or the start of the next local
    /// day (the summary says "bugün"), whichever comes first.
    public var expiredFrom: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: generatedAt))
        let tooOld = retrievedAt.addingTimeInterval(Self.maxStaleAge)
        return min(tooOld, nextDay ?? tooOld)
    }

    /// Short forms for the complication, where the watch app's sentences don't fit.
    public static let expiredShortMessage = "Güncel veri yok"
    public static let noDataShortMessage = "Veri yok"
}

/// What a watch-face complication (WidgetKit) shows, worked out from the stored `WatchGlance` and the clock.
/// The complication asks no weather service: it reads the same summary as the watch app, and says so when it is old.
public struct WatchComplicationContent: Equatable, Sendable {
    public enum State: String, Sendable {
        /// Inside the forecast's freshness window.
        case fresh
        /// Older than that but still today and under 6 hours: shown with the time it is from.
        case stale
        /// Too old or from another day: no weather.
        case expired
        /// Nothing has arrived from the iPhone yet.
        case noData
    }

    public var state: State
    public var placeName: String
    /// "17°", or "--" when no weather is shown.
    public var temperature: String
    /// "Parçalı bulutlu"; empty when no weather is shown.
    public var conditionTitle: String
    public var condition: WeatherCondition?
    public var isDay: Bool
    /// The iPhone's sentence (today's range and the precipitation outlook); empty when no weather is shown.
    public var summary: String
    /// The part of it that fits a complication and matters most: the precipitation outlook (the last sentence).
    public var outlook: String
    /// "11.40", when the data is old.
    public var staleClock: String?
    public var accessibilityLabel: String

    public init(glance: WatchGlance?, at now: Date) {
        guard let glance else {
            state = .noData
            placeName = "Pofuduk"
            temperature = Self.noTemperature
            conditionTitle = ""
            condition = nil
            isDay = true
            summary = ""
            outlook = ""
            staleClock = nil
            accessibilityLabel = "Pofuduk. \(WatchGlance.noDataMessage)"
            return
        }
        placeName = glance.placeName
        isDay = glance.isDay
        accessibilityLabel = glance.accessibilityLabel(at: now)
        switch glance.freshness(at: now) {
        case .expired:
            state = .expired
            temperature = Self.noTemperature
            conditionTitle = ""
            condition = nil
            summary = ""
            outlook = ""
            staleClock = nil
        case .fresh, .stale:
            let stale = glance.freshness(at: now) == .stale
            state = stale ? .stale : .fresh
            temperature = TurkishFormatting.shortTemperature(glance.temperature)
            conditionTitle = glance.conditionTitle
            condition = glance.condition
            summary = glance.summary
            outlook = Self.outlook(of: glance.summary)
            staleClock = stale ? TurkishFormatting.clockTime(glance.retrievedAt, timeZone: glance.timeZone) : nil
        }
    }

    /// The last sentence. The sentences are split at ". " only, so "Saat 14.00 sonrasında…" stays whole.
    static func outlook(of summary: String) -> String {
        let sentences = summary.components(separatedBy: ". ")
        guard sentences.count > 1, let last = sentences.last else { return summary }
        return last.hasSuffix(".") ? last : last + "."
    }

    public static let noTemperature = "--"

    /// One line for a space that fits about 20 characters: "17° Parçalı bulutlu".
    public var inlineText: String {
        switch state {
        case .fresh: return "\(temperature) \(conditionTitle)"
        case .stale: return "\(temperature) · eski veri \(staleClock ?? "")"
        case .expired: return "Güncel veri yok"
        case .noData: return "Pofuduk: veri yok"
        }
    }

    /// "Eski veri · 11.40" (old data only).
    public var ageLine: String? {
        staleClock.map { "Eski veri · \($0)" }
    }

    /// Rectangular: the line under the place. "17° Parçalı bulutlu", or why there is none.
    public var headline: String {
        switch state {
        case .fresh, .stale: return "\(temperature) \(conditionTitle)"
        case .expired: return WatchGlance.expiredShortMessage
        case .noData: return WatchGlance.noDataShortMessage
        }
    }

    /// Rectangular: the line below the headline: the precipitation outlook (the range is in the app and the headline
    /// is the current reading); for old data its age instead (the sentence is as old).
    public var detail: String {
        switch state {
        case .fresh: return outlook
        case .stale: return ageLine ?? summary
        case .expired, .noData: return ""
        }
    }
}

/// When the complication's content changes by itself, so it never shows a reading as current after it has gone old.
/// The app asks for a new timeline whenever the iPhone sends something; this covers the time in between.
public struct WatchTimelinePlan: Equatable, Sendable {
    /// The first is `now`; then the end of the freshness window and the moment the data stops being shown.
    public var entryDates: [Date]
    /// Ask WidgetKit for a new timeline at this time. `nil`: when the last entry is reached.
    public var reloadAfter: Date?

    /// Nothing to show (no data, or too old): look again in a couple of hours, in case the iPhone sent something.
    public static let idleReload: TimeInterval = 2 * 3600

    public init(glance: WatchGlance?, now: Date) {
        guard let glance, now < glance.expiredFrom else {
            entryDates = [now]
            reloadAfter = now.addingTimeInterval(Self.idleReload)
            return
        }
        var dates = [now]
        if now < glance.expiresAt, glance.expiresAt < glance.expiredFrom { dates.append(glance.expiresAt) }
        dates.append(glance.expiredFrom)
        entryDates = dates
        reloadAfter = nil
    }
}
