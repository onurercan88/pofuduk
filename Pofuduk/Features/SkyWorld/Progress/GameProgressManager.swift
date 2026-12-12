import Foundation
import Observation
import PofudukCore

/// The player's Sky World progress: kept in memory, saved on every change (on this device only).
@MainActor
@Observable
final class GameProgressManager {
    private(set) var progress: SkyWorldProgress
    @ObservationIgnored private let store: SkyWorldProgressStoring

    init(store: SkyWorldProgressStoring) {
        self.store = store
        progress = store.load()
    }

    func update(_ change: (inout SkyWorldProgress) -> Void) {
        var copy = progress
        change(&copy)
        guard copy != progress else { return }
        progress = copy
        store.save(copy)
    }

    /// "Verilerimi sil" was pressed somewhere else.
    func reload() { progress = store.load() }

    func erase() {
        store.erase()
        progress = SkyWorldProgress()
    }
}
