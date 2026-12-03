import SwiftUI
import PofudukCore

@main
struct PofudukWatchApp: App {
    @State private var store: GlanceStore
    private let receiver: WatchSessionReceiver

    init() {
        let store = GlanceStore()
        var showsScenario = false
        #if DEBUG
        // CI screenshots: `-pofuduk.watchScenario <name>` shows a fixed sample (see WatchScenario).
        if let scenario = UserDefaults.standard.string(forKey: "pofuduk.watchScenario").flatMap(WatchScenario.init(rawValue:)) {
            let shown = scenario.make()
            store.showScenario(shown.glance, now: shown.now, complicationGallery: scenario == .complications)
            showsScenario = true
        }
        #endif
        _store = State(initialValue: store)
        receiver = WatchSessionReceiver(store: store)
        if !showsScenario { receiver.start() }
    }

    var body: some Scene {
        let receiver = self.receiver
        WindowGroup {
            RootView(store: store)
        }
        // The iPhone sent a new summary while the app was not running: store it and redraw the complication.
        .backgroundTask(.watchConnectivity) {
            await receiver.applyReceivedContext()
        }
    }
}
