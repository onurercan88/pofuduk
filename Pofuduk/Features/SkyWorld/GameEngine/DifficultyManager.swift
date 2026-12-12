import Foundation
import PofudukCore

/// The player's chosen mode (never asked from age or birth date) and the numbers each game gets from it.
@MainActor
final class DifficultyManager {
    private let progress: GameProgressManager

    init(progress: GameProgressManager) { self.progress = progress }

    var difficulty: SkyDifficulty { progress.progress.difficulty }
    var easyControls: Bool { progress.progress.easyControls }

    func select(_ difficulty: SkyDifficulty) {
        progress.update { $0.difficulty = difficulty }
    }

    func stormTuning() -> StormEscapeTuning {
        .make(difficulty, easyControls: easyControls)
    }
}
