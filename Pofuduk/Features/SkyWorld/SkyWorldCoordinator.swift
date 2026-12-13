import Foundation
import Metal
import os
import PofudukCore

/// Owns everything the Sky World needs while it is open: the progress, rewards, difficulty, the voice and sounds,
/// the island selection, and the 3D scene when the device can draw one. It is made when the world opens and let go
/// when it closes.
@MainActor
final class SkyWorldCoordinator {
    let progress: GameProgressManager
    let rewards: RewardManager
    let difficulty: DifficultyManager
    let audio: GameAudioManager
    let selection = IslandSelectionManager()
    let islands = IslandManager(playableGames: MiniGameCoordinator.playableGames)
    let games: MiniGameCoordinator
    let scene: SkyWorldScene?
    /// The 3D valley of Fırtınadan Kaçış: made for the first storm round, kept for the next ones. None in the flat world.
    private(set) var stormScene: StormEscapeScene?
    /// UI tests (and anyone who prefers it) get the flat world.
    let forcesFlat: Bool
    /// The home screen's speaker button.
    let homeSoundOn: () -> Bool

    init(store: SkyWorldProgressStoring, makeSpeech: @escaping @MainActor () -> SpeechServicing,
         voice: (identifier: String?, pitch: Float, rate: Float), feedback: WeatherAdventureFeedbackPlaying? = nil,
         wants3D: Bool = true, forcesFlat: Bool = false, gameSeed: UInt64? = nil,
         homeSoundOn: @escaping () -> Bool = { true }, isVoiceOverRunning: (() -> Bool)? = nil) {
        let progress = GameProgressManager(store: store)
        let audio = GameAudioManager(makeSpeech: makeSpeech, voice: voice, feedback: feedback,
                                     isVoiceOverRunning: isVoiceOverRunning)
        let rewards = RewardManager(progress: progress)
        let difficulty = DifficultyManager(progress: progress)
        audio.isSoundOn = { progress.progress.isSoundOn && homeSoundOn() }
        self.homeSoundOn = homeSoundOn
        self.progress = progress
        self.audio = audio
        self.rewards = rewards
        self.difficulty = difficulty
        self.forcesFlat = forcesFlat
        games = MiniGameCoordinator(progress: progress, rewards: rewards, difficulty: difficulty, audio: audio, seed: gameSeed)
        let canDraw3D = wants3D && !forcesFlat && !progress.progress.prefersFlatView && MTLCreateSystemDefaultDevice() != nil
        scene = canDraw3D ? SkyWorldScene() : nil
        #if DEBUG
        Logger(subsystem: "com.pofuduk.app", category: "skyworld").notice("Sky World: \(canDraw3D ? "3D" : "flat", privacy: .public)")
        #endif
    }

    func prepareStormScene() {
        if scene != nil, stormScene == nil { stormScene = StormEscapeScene() }
    }

    /// The world is closed: voice, sounds and the per-frame drawing stop.
    func shutDown() {
        audio.close()
        scene?.stop()
    }
}
