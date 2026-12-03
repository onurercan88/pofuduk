import Foundation

/// When the watch fetches the forecast itself. The summary the iPhone sent is shown while it is fresh; once it is
/// not, the watch asks the weather services directly, so the iPhone is not needed to open the app. Both sources
/// write the same stored `WatchGlance` (the newest one wins), which is also what the complication reads.
public enum WatchOwnFetch {
    /// After a failed attempt, no new one before this: opening the app again and again must not hammer the services.
    public static let retryInterval: TimeInterval = 5 * 60
    /// The earliest the watch asks the system for a background refresh (the system picks the actual time).
    public static let minimumBackgroundGap: TimeInterval = 15 * 60

    /// Fetch when there is nothing to show or what there is is no longer fresh (stale and expired both count: a
    /// fresh reading is worth more than an old one with a warning). A failed attempt just now rules it out.
    public static func isNeeded(glance: WatchGlance?, lastFailedAttempt: Date?, now: Date) -> Bool {
        if let failed = lastFailedAttempt {
            let since = now.timeIntervalSince(failed)
            if since >= 0, since < retryInterval { return false }
        }
        guard let glance else { return true }
        return glance.freshness(at: now) != .fresh
    }

    /// When to ask for the next background refresh: as the stored reading stops being fresh, but never sooner than
    /// `minimumBackgroundGap` from now.
    public static func nextBackgroundRefresh(glance: WatchGlance?, now: Date) -> Date {
        let earliest = now.addingTimeInterval(minimumBackgroundGap)
        guard let glance, glance.expiresAt > earliest else { return earliest }
        return glance.expiresAt
    }
}

/// Why the watch could not get a forecast itself, in words for its small screen.
public enum WatchFetchProblem: Equatable, Sendable {
    /// The location permission has not been asked yet: Pofuduk explains first, then the system asks.
    case needsPermission
    case permissionDenied
    case servicesDisabled
    case locationUnavailable
    /// The place is known, the weather services did not answer.
    case forecastUnavailable

    public init(issue: LocationIssue) {
        switch issue {
        case .permissionDenied: self = .permissionDenied
        case .servicesDisabled: self = .servicesDisabled
        case .gpsUnavailable, .ipUnavailable, .noManualPlace: self = .locationUnavailable
        }
    }

    public var message: String {
        switch self {
        case .needsPermission:
            return "Havayı anlatabilmem için konumuna ihtiyacım var. Konumun yalnızca hava durumu için kullanılır."
        case .permissionDenied:
            return "Konum izni kapalı. Ayarlar'da Konum Servisleri'nden Pofuduk'a izin verebilirsin."
        case .servicesDisabled:
            return "Saatinde konum servisleri kapalı. Ayarlar'dan açabilirsin."
        case .locationUnavailable:
            return "Şu an konumunu bulamadım."
        case .forecastUnavailable:
            return "Şu an hava durumunu alamadım."
        }
    }

    public var actionTitle: String {
        self == .needsPermission ? "Konuma izin ver" : "Tekrar dene"
    }

    /// The button starts the system's permission prompt (otherwise it just tries again).
    public var asksForPermission: Bool { self == .needsPermission }
}
