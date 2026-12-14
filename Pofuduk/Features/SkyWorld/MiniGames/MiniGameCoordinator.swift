import Foundation
import PofudukCore

/// A round in progress. One case per game.
enum MiniGameSession {
    case star(StarCatcherViewModel)
    case storm(StormEscapeViewModel)
    case water(WaterCycleViewModel)
    case snow(SnowflakeViewModel)
    case rainbow(RainbowViewModel)

    var game: SkyGame {
        switch self {
        case .star: return .starCatcher
        case .storm: return .stormEscape
        case .water: return .waterCycle
        case .snow: return .snowflakeWorkshop
        case .rainbow: return .rainbowRescue
        }
    }

    /// How the finished round went (nil: left before the end).
    @MainActor
    var wasCompleted: Bool? {
        switch self {
        case .star(let game): return game.result?.completed
        case .storm(let game): return game.result?.completed
        case .water(let game): return game.result?.completed
        case .snow(let game): return game.result?.completed
        case .rainbow(let game): return game.result?.completed
        }
    }

    /// Past the rules card: a round was at least begun.
    @MainActor
    var wasStarted: Bool {
        switch self {
        case .star(let game): return game.stage != .intro
        case .storm(let game): return game.stage != .intro
        case .water(let game): return game.stage != .intro
        case .snow(let game): return game.stage != .intro
        case .rainbow(let game): return game.stage != .intro
        }
    }

    /// The app went away or something covers the screen.
    @MainActor
    func pause() {
        switch self {
        case .star(let game): game.pause()
        case .storm(let game): game.pause()
        case .water(let game): game.pause()
        case .snow(let game): game.pause()
        case .rainbow(let game): game.pause()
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
    static let playableGames: Set<SkyGame> = Set(SkyGame.allCases)

    func isPlayable(_ game: SkyGame) -> Bool { Self.playableGames.contains(game) }

    func makeSession(for game: SkyGame) -> MiniGameSession? {
        let progress = progress
        let seen = progress.progress.timesPlayed[game.rawValue] ?? 0
        switch game {
        case .starCatcher:
            let model = StarCatcherViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                             rewards: rewards, audio: audio,
                                             bestScore: { progress.progress.bestScore(.starCatcher) })
            model.factsSeen = seen
            return .star(model)
        case .stormEscape:
            let model = StormEscapeViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                             rewards: rewards, audio: audio,
                                             bestScore: { progress.progress.bestScore(.stormEscape) })
            model.factsSeen = seen
            return .storm(model)
        case .waterCycle:
            let model = WaterCycleViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                            rewards: rewards, audio: audio,
                                            bestScore: { progress.progress.bestScore(.waterCycle) })
            model.factsSeen = seen
            return .water(model)
        case .snowflakeWorkshop:
            let model = SnowflakeViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                           rewards: rewards, audio: audio,
                                           bestScore: { progress.progress.bestScore(.snowflakeWorkshop) })
            model.factsSeen = seen
            return .snow(model)
        case .rainbowRescue:
            let model = RainbowViewModel(difficulty: difficulty.difficulty, easyControls: difficulty.easyControls, seed: seed,
                                         rewards: rewards, audio: audio,
                                         bestScore: { progress.progress.bestScore(.rainbowRescue) })
            model.factsSeen = seen
            return .rainbow(model)
        }
    }
}
