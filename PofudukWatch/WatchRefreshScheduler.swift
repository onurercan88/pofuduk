import Foundation
import PofudukCore
import WatchKit

/// Asks the system for a background refresh around the time the stored reading stops being fresh. The system decides
/// when (and how often) it really runs, so this is best effort; opening the app always fetches.
enum WatchRefreshScheduler {
    /// Matches `.backgroundTask(.appRefresh(...))` in the app.
    static let identifier = "pofuduk.refresh"

    @MainActor
    static func schedule(after glance: WatchGlance?, now: Date = Date()) {
        let date = WatchOwnFetch.nextBackgroundRefresh(glance: glance, now: now)
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: date, userInfo: identifier as NSString) { _ in }
    }
}
