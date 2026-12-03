import Foundation
import Observation
import WatchConnectivity
import WidgetKit
import PofudukCore

/// What the watch is doing to get a forecast of its own.
enum FetchStatus: Equatable {
    case idle
    case working
    case problem(WatchFetchProblem)
}

/// The last `WatchGlance`: the one the iPhone sent or the one the watch fetched itself, whichever is newer, kept on
/// the watch so it can be shown without the iPhone. It is stored in the App Group, so the watch-face complication
/// reads the same copy.
@MainActor
@Observable
final class GlanceStore {
    private(set) var glance: WatchGlance?
    private(set) var fetchStatus: FetchStatus = .idle
    /// DEBUG screenshots only: a demo scenario is shown and nothing is read from or written to the device.
    private(set) var isScenario = false
    /// DEBUG screenshots only: the complication gallery instead of the screen.
    private(set) var showsComplicationGallery = false
    private var fixedNow: Date?
    private var lastFailedAttempt: Date?
    private let defaults: UserDefaults
    private let fetcher: WatchWeatherFetcher?

    init(defaults: UserDefaults = SharedGlance.defaults, fetcher: WatchWeatherFetcher? = nil) {
        self.defaults = defaults
        self.fetcher = fetcher
        glance = SharedGlance.read(from: defaults)
    }

    /// The clock the screen uses (real time, except in a screenshot scenario).
    func now(_ clock: Date) -> Date { fixedNow ?? clock }

    /// The iPhone sent a summary.
    func receive(_ data: Data) {
        guard !isScenario, let received = try? WatchGlance.decode(data) else { return }
        if accept(received, encoded: data) { scheduleBackgroundRefresh() }
    }

    /// A late or repeated delivery never replaces a newer reading (and a repeat doesn't redraw the complication).
    @discardableResult
    private func accept(_ received: WatchGlance, encoded: Data? = nil) -> Bool {
        if let current = glance, received.generatedAt <= current.generatedAt { return false }
        guard let data = encoded ?? (try? received.encoded()) else { return false }
        glance = received
        // A summary has arrived, so an earlier "could not fetch" no longer applies.
        if fetchStatus != .working { fetchStatus = .idle }
        defaults.set(data, forKey: SharedGlance.storageKey)
        refreshComplication()
        return true
    }

    /// "Verilerimi sil" on the iPhone: the summary, the forecast cache and the last place are forgotten.
    func clear() {
        guard !isScenario else { return }
        glance = nil
        fetchStatus = .idle
        lastFailedAttempt = nil
        defaults.removeObject(forKey: SharedGlance.storageKey)
        refreshComplication()
        if let fetcher { Task { await fetcher.reset() } }
    }

    // MARK: - The watch fetches by itself

    /// When the app is opened: fetch only if what is stored is not fresh (an iPhone summary that is still fresh is shown).
    /// `userInitiated`: a button was pressed, so the five-minute pause after a failure does not apply.
    func refresh(userInitiated: Bool = false, askPermission: Bool = false) async {
        guard !isScenario, let fetcher, fetchStatus != .working else { return }
        let now = Date()
        guard userInitiated || WatchOwnFetch.isNeeded(glance: glance, lastFailedAttempt: lastFailedAttempt, now: now) else { return }
        fetchStatus = .working
        let outcome = await fetcher.fetch(askPermission: askPermission, background: false, now: now)
        finish(outcome)
    }

    /// The system woke the app (`.backgroundTask(.appRefresh)`): refresh the last place's forecast and the complication.
    func backgroundRefresh() async {
        guard !isScenario, let fetcher, fetchStatus != .working else { return }
        let now = Date()
        if WatchOwnFetch.isNeeded(glance: glance, lastFailedAttempt: lastFailedAttempt, now: now) {
            fetchStatus = .working
            finish(await fetcher.fetch(askPermission: false, background: true, now: now))
        } else {
            scheduleBackgroundRefresh()
        }
    }

    private func finish(_ outcome: WatchWeatherFetcher.Outcome) {
        switch outcome {
        case .glance(let fetched):
            lastFailedAttempt = nil
            accept(fetched)
            fetchStatus = .idle
        case .problem(let problem):
            lastFailedAttempt = Date()
            fetchStatus = .problem(problem)
        }
        scheduleBackgroundRefresh()
    }

    private func scheduleBackgroundRefresh() {
        guard !isScenario else { return }
        WatchRefreshScheduler.schedule(after: glance)
    }

    func showScenario(_ glance: WatchGlance?, now: Date, status: FetchStatus = .idle, complicationGallery: Bool = false) {
        isScenario = true
        showsComplicationGallery = complicationGallery
        self.glance = glance
        fetchStatus = status
        fixedNow = now
    }

    /// The complication draws from the stored copy: ask it to read it again.
    private func refreshComplication() {
        WidgetCenter.shared.reloadTimelines(ofKind: PofudukComplication.kind)
    }
}

/// Receives the iPhone's application context (WatchConnectivity).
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
