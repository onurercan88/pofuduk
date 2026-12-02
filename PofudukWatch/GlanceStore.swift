import Foundation
import Observation
import WatchConnectivity
import PofudukCore

/// The last `WatchGlance` the iPhone sent, kept on the watch so it can be shown without the iPhone.
@MainActor
@Observable
final class GlanceStore {
    private(set) var glance: WatchGlance?
    /// DEBUG screenshots only: a demo scenario is shown and nothing is read from or written to the device.
    private(set) var isScenario = false
    private var fixedNow: Date?
    private let defaults: UserDefaults
    private static let storageKey = "pofuduk.watch.glance"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        glance = defaults.data(forKey: Self.storageKey).flatMap { try? WatchGlance.decode($0) }
    }

    /// The clock the screen uses (real time, except in a screenshot scenario).
    func now(_ clock: Date) -> Date { fixedNow ?? clock }

    func receive(_ data: Data) {
        guard !isScenario, let received = try? WatchGlance.decode(data) else { return }
        // A late or repeated delivery never replaces a newer reading.
        if let current = glance, received.generatedAt < current.generatedAt { return }
        glance = received
        defaults.set(data, forKey: Self.storageKey)
    }

    /// "Verilerimi sil" on the iPhone.
    func clear() {
        guard !isScenario else { return }
        glance = nil
        defaults.removeObject(forKey: Self.storageKey)
    }

    func showScenario(_ glance: WatchGlance?, now: Date) {
        isScenario = true
        self.glance = glance
        fixedNow = now
    }
}

/// Receives the iPhone's application context (WatchConnectivity). The watch never asks the network for weather.
final class WatchSessionReceiver: NSObject, WCSessionDelegate {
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

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        // What arrived while the watch app was not running.
        handle(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    private func handle(_ context: [String: Any]) {
        let store = self.store
        if context[WatchGlance.clearKey] != nil {
            Task { @MainActor in store.clear() }
            return
        }
        guard let data = context[WatchGlance.contextKey] as? Data else { return }
        Task { @MainActor in store.receive(data) }
    }
}
