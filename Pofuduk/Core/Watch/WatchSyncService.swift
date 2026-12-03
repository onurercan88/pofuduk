import Foundation
import WatchConnectivity
import WeatherKit
import PofudukCore

/// Sends the last forecast summary (`WatchGlance`) to the paired Apple Watch app.
/// WatchConnectivity's application context keeps only the newest value, which is what the watch needs; the watch
/// shows it while it is fresh (marked old when it is) and fetches a forecast of its own once it is not.
final class WatchSyncService: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchSyncService()

    private let lock = NSLock()
    private var pending: [String: Any]?
    private var attribution: WatchAppleAttribution?

    /// Call once at launch: activation is asynchronous, and what was queued before it finishes is sent after.
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// A watch app is installed, or it is not known yet (the session is still activating).
    var mightHaveWatchApp: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState != .activated || (session.isPaired && session.isWatchAppInstalled)
    }

    /// Installed on the paired watch. Decides whether a background refresh is worth it. Known only after activation,
    /// which may not have finished when iOS starts the app for a background refresh, so the last known answer
    /// (remembered on the device, a plain yes/no) is used until then.
    var isWatchAppInstalled: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated else { return Self.defaults.bool(forKey: Self.installedKey) }
        return rememberInstalled(session.isPaired && session.isWatchAppInstalled)
    }

    private static let installedKey = "pofuduk.watchAppInstalled"
    private static var defaults: UserDefaults { .standard }

    @discardableResult
    private func rememberInstalled(_ installed: Bool) -> Bool {
        Self.defaults.set(installed, forKey: Self.installedKey)
        return installed
    }

    func send(_ glance: WatchGlance) {
        guard let data = try? glance.encoded() else { return }
        queue([WatchGlance.contextKey: data])
    }

    /// "Verilerimi sil": the watch forgets what it stored.
    func clear() {
        queue([WatchGlance.clearKey: Date().timeIntervalSince1970])
    }

    /// Apple Weather mark + legal page, for the watch (it has no WeatherKit entitlement). Fetched once per launch.
    func appleAttribution() async -> WatchAppleAttribution? {
        if let cached = lock.withLock({ attribution }) { return cached }
        guard let found = try? await WeatherService.shared.attribution else { return nil }
        let result = WatchAppleAttribution(serviceName: found.serviceName, markLightURL: found.combinedMarkLightURL,
                                           markDarkURL: found.combinedMarkDarkURL, legalPageURL: found.legalPageURL)
        lock.withLock { attribution = result }
        return result
    }

    private func queue(_ context: [String: Any]) {
        lock.withLock { pending = context }
        push()
    }

    private func push() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard rememberInstalled(session.isPaired && session.isWatchAppInstalled),
              let context = lock.withLock({ pending }) else { return }
        try? session.updateApplicationContext(context)
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        push()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        push()
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // The user switched to another watch: activate for the new one.
        session.activate()
    }
}
