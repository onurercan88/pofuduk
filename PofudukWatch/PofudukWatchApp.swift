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
            store.showScenario(shown.glance, now: shown.now)
            showsScenario = true
        }
        #endif
        _store = State(initialValue: store)
        receiver = WatchSessionReceiver(store: store)
        if !showsScenario { receiver.start() }
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
        }
    }
}
