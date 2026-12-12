import Foundation
import PofudukCore

/// A round in progress. One case per playable game; the other four islands join as their games are finished.
enum MiniGameSession {
    case storm(StormEscapeViewModel)

    var game: SkyGame {
        switch self {
        case .storm: return .stormEscape
        }
    }
}

/// Which island games exist and how a round of one is made (always from the player's chosen mode).
@MainActor
final class MiniGameCoordinator {
    private let progress: GameProgressManager
    private let rewards: RewardManager
    private let difficulty: DifficultyManager
    private let audio: GameAudioManager
    private let seed: UInt64?

    init(progress: GameProgressManager, rewards: RewardManager, difficulty: DifficultyManager, audio: GameAudioManager, seed: UInt64? = nil) {
        self.progress = progress
        self.rewards = rewards
        self.difficulty = difficulty
        self.audio = audio
        self.seed = seed
    }

    /// Games that can be played now.
    static let playableGames: Set<SkyGame> = [.stormEscape]

    func isPlayable(_ game: SkyGame) -> Bool { Self.playableGames.contains(game) }

    func makeSession(for game: SkyGame) -> MiniGameSession? {
        switch game {
        case .stormEscape:
            let progress = progress
            let model = StormEscapeViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                             rewards: rewards, audio: audio,
                                             bestScore: { progress.progress.bestScore(.stormEscape) })
            return .storm(model)
        case .starCatcher, .waterCycle, .snowflakeWorkshop, .rainbowRescue:
            return nil
        }
    }
}
