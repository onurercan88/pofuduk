import Foundation
import Observation
import WatchConnectivity
import WidgetKit
import PofudukCore

/// The last `WatchGlance` the iPhone sent, kept on the watch so it can be shown without the iPhone.
/// It is stored in the App Group, so the watch-face complication reads the same copy.
@MainActor
@Observable
final class GlanceStore {
    private(set) var glance: WatchGlance?
    /// DEBUG screenshots only: a demo scenario is shown and nothing is read from or written to the device.
    private(set) var isScenario = false
    /// DEBUG screenshots only: the complication gallery instead of the screen.
    private(set) var showsComplicationGallery = false
    private var fixedNow: Date?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = SharedGlance.defaults) {
        self.defaults = defaults
        glance = SharedGlance.read(from: defaults)
    }

    /// The clock the screen uses (real time, except in a screenshot scenario).
    func now(_ clock: Date) -> Date { fixedNow ?? clock }

    func receive(_ data: Data) {
        guard !isScenario, let received = try? WatchGlance.decode(data) else { return }
        // A late or repeated delivery never replaces a newer reading (and a repeat doesn't redraw the complication).
        if let current = glance, received.generatedAt <= current.generatedAt { return }
        glance = received
        defaults.set(data, forKey: SharedGlance.storageKey)
        refreshComplication()
    }

    /// "Verilerimi sil" on the iPhone.
    func clear() {
        guard !isScenario else { return }
        glance = nil
        defaults.removeObject(forKey: SharedGlance.storageKey)
        refreshComplication()
    }

    func showScenario(_ glance: WatchGlance?, now: Date, complicationGallery: Bool = false) {
        isScenario = true
        showsComplicationGallery = complicationGallery
        self.glance = glance
        fixedNow = now
    }

    /// The complication draws from the stored copy: ask it to read it again.
    private func refreshComplication() {
        WidgetCenter.shared.reloadTimelines(ofKind: PofudukComplication.kind)
    }
}

/// Receives the iPhone's application context (WatchConnectivity). The watch asks no weather service itself.
final class WatchSessionReceiver: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let store: GlanceStore

    init(store: GlanceStore) {
        self.store = store
        super.init()
    }

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The system wakes the app in the background when the iPhone sent something (`.backgroundTask(.watchConnectivity)`).
    /// Returns once what was sent is stored and the complication has been asked to redraw, so the app is not
    /// suspended before that.
    func applyReceivedContext() async {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        var waited = 0
        while session.activationState != .activated, waited < 50 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        guard session.activationState == .activated else { return }
        await apply(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        // What arrived while the watch app was not running.
        let context = session.receivedApplicationContext
        Task { await apply(context) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { await apply(applicationContext) }
    }

    private func apply(_ context: [String: Any]) async {
        let store = self.store
        if context[WatchGlance.clearKey] != nil {
            await MainActor.run { store.clear() }
            return
        }
        guard let data = context[WatchGlance.contextKey] as? Data else { return }
        await MainActor.run { store.receive(data) }
    }
}
