import Foundation
import Observation
import SwiftUI
import PofudukCore

enum SkyWorldScreen: Equatable {
    /// The Sky Square: Pofuduk in the middle, islands around, the island list below.
    case square
    /// An island was chosen: its card is shown.
    case island(SkyIsland)
    /// A mini game is being played.
    case playing(SkyGame)
}

enum SkyWorldSheet: String, Identifiable {
    case characters, badges, daily, settings
    var id: String { rawValue }
}

/// What the Sky World screen shows and what its buttons do.
@MainActor
@Observable
final class SkyWorldViewModel {
    private(set) var screen: SkyWorldScreen = .square
    private(set) var session: MiniGameSession?
    var sheet: SkyWorldSheet?
    /// False until the 3D world has drawn: the loading picture stays over it. The flat one is there at once.
    private(set) var isReady = false
    /// Set by the screen from the system's Reduce Motion (together with the player's own switch).
    var systemReducesMotion = false {
        didSet { applyMotion() }
    }

    let coordinator: SkyWorldCoordinator
    @ObservationIgnored private let onClose: () -> Void
    @ObservationIgnored private var arrival: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init(coordinator: SkyWorldCoordinator, onClose: @escaping () -> Void) {
        self.coordinator = coordinator
        self.onClose = onClose
        coordinator.scene?.onTap = { [weak self] island in self?.handleSceneTap(island) }
        isReady = coordinator.scene == nil
        coordinator.scene?.onFirstFrames = { [weak self] in self?.markReady() }
        refreshOutfit()
    }

    // MARK: Read by the screen

    var progress: SkyWorldProgress { coordinator.progress.progress }
    var selection: IslandSelectionManager { coordinator.selection }
    var audio: GameAudioManager { coordinator.audio }
    var scene: SkyWorldScene? { coordinator.scene }
    var stormScene: StormEscapeScene? { coordinator.stormScene }
    var isFlat: Bool { scene == nil }
    var reducesMotion: Bool { systemReducesMotion || progress.reducesCameraMotion }
    var isMutedAtHome: Bool { !coordinator.homeSoundOn() }
    var islands: [IslandInfo] { coordinator.islands.islands(for: progress) }
    var selectedInfo: IslandInfo? {
        guard let island = selection.selected else { return nil }
        return coordinator.islands.info(for: island, progress: progress)
    }
    var level: Int { progress.level }
    var nextLevelAt: Int { SkyPlayerLevel.starsForNextLevel(afterStars: progress.totalStars) }
    var isPlaying: Bool {
        if case .playing = screen { return true }
        return false
    }
    var dailyTasks: [DailyTaskStatus] { coordinator.rewards.dailyTasks() }

    // MARK: Opening and closing

    /// The world opens: Pofuduk is excited, the camera comes down from above the clouds, he greets the player.
    func begin() {
        guard !started else { return }
        started = true
        if !isReady {
            Task { [weak self] in   // should no frame ever be reported, the picture still goes
                try? await Task.sleep(for: .seconds(3))
                self?.markReady()
            }
        }
        applyMotion()
        coordinator.audio.prepareEffects()
        let first = !progress.hasSeenWelcome
        coordinator.progress.update { $0.hasSeenWelcome = true }
        scene?.play(.excited, for: 2.4)
        selection.move(to: .character)
        scene?.moveCamera(to: .character)
        audio.say(first ? SkyWorldTexts.welcome : SkyWorldTexts.welcomeBack)
        arrival = Task { [weak self] in
            let wait = (self?.reducesMotion ?? true) ? 0.2 : 2.6
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.screen == .square, self.selection.selected == nil else { return }
            self.moveCamera(to: .overview)
            self.voiceChanged(speaking: self.audio.track.status == .speaking)
        }
    }

    private func markReady() {
        #if DEBUG
        // CI takes a picture of the loading view.
        if UserDefaults.standard.bool(forKey: "pofuduk.skyHoldLoading") { return }
        #endif
        isReady = true
    }

    /// The voice started or finished: the 3D Pofuduk moves his mouth meanwhile.
    func voiceChanged(speaking: Bool) {
        scene?.rest(in: speaking ? .talking : .idle)
    }

    func close() {
        arrival?.cancel()
        session = nil
        coordinator.shutDown()
        onClose()
    }

    /// The app goes to the background or the screen is covered: whatever is going on waits.
    func pauseForBackground() {
        audio.stopSpeaking()
        session?.pause()
    }

    // MARK: Islands

    /// A tap on an island in 3D, or on Pofuduk himself (nil).
    private func handleSceneTap(_ island: SkyIsland?) {
        guard !isPlaying, sheet == nil else { return }
        if let island { select(island) } else { tapPofuduk() }
    }

    /// From the 3D tap or the list: the camera approaches and the card opens.
    func select(_ island: SkyIsland) {
        guard !isPlaying else { return }
        arrival?.cancel()
        screen = .island(island)
        selection.select(island)
        scene?.highlight(island)
        scene?.moveCamera(to: .island(island))
        scene?.fly(to: island)
        refreshOutfit()
        coordinator.progress.update { $0.visited.insert(island) }
        audio.say(SkyWorldTexts.islandIntro(island))
    }

    /// What VoiceOver reads for the caption on the square (Pofuduk's voice stays quiet while it runs). On a newly
    /// chosen island it also names the game and says where the button is.
    var captionAnnouncement: String? {
        guard !audio.captionLines.isEmpty else { return nil }
        let words = audio.captionLines.joined(separator: " ")
        guard let island = selection.selected, audio.captionLines == SkyWorldTexts.islandIntro(island) else { return words }
        return "\(island.name). \(island.game.title). \(words) Oyna düğmesi aşağıda."
    }

    /// Back to the square: the camera cancels whatever it was doing and returns.
    func backToSquare() {
        arrival?.cancel()
        screen = .square
        selection.deselect()
        scene?.highlight(nil)
        scene?.moveCamera(to: .overview)
        scene?.fly(to: nil)
        scene?.rest(in: .idle)
        refreshOutfit()
        audio.say(SkyWorldTexts.backToSquare)
    }

    /// Each tap on him shows something else.
    private static let tapClips: [PofudukAnimation] = [.happy, .jumping, .dancing, .surprised]
    private var taps = 0

    func tapPofuduk() {
        scene?.play(Self.tapClips[taps % Self.tapClips.count], for: 1.8)
        taps += 1
        audio.say([SkyWorldTexts.praise.randomElement() ?? "Çok güzel!"])
    }

    private func moveCamera(to target: SkyCameraTarget) {
        selection.move(to: target)
        scene?.moveCamera(to: target)
    }

    // MARK: Playing

    /// "Oyna" on the island card.
    func play() {
        guard case .island(let island) = screen else { return }
        let game = island.game
        guard let session = coordinator.games.makeSession(for: game) else {
            audio.say(SkyWorldTexts.comingSoon(game))
            return
        }
        audio.stopSpeaking()
        audio.clearCaption()
        coordinator.progress.update { $0.lastPlayed = game }
        if case .storm = session { coordinator.prepareStormScene() }
        scene?.stop()   // the game covers the world
        self.session = session
        screen = .playing(game)
    }

    /// The game's "Meydana dön": the island card is still there.
    func leaveGame() {
        let won = session?.wasCompleted
        let played = session?.wasStarted ?? false
        session = nil
        audio.stopSpeaking()
        audio.clearCaption()
        scene?.resume()
        if let island = selection.selected {
            screen = .island(island)
            scene?.moveCamera(to: .island(island))
            // How the round went still shows on him when the world comes back.
            if let won { scene?.play(won ? .victory : .sad, for: won ? 2.6 : 1.8, then: won ? .dancing : .happy, for: 1.8) }
            if played { audio.say(SkyWorldTexts.afterGame) }
        } else {
            screen = .square
        }
    }

    // MARK: Character, settings

    /// The player's picks, with the chosen island's outfit over them.
    var outfit: [SkyAccessory] {
        SkyOutfit.resolve(equipped: progress.equippedAccessories, island: selection.selected)
    }

    func refreshOutfit() { scene?.setOutfit(outfit) }

    func toggleAccessory(_ item: SkyAccessory) {
        coordinator.progress.update { progress in
            if progress.equippedAccessories[item.slot] == item { progress.unequip(slot: item.slot) } else { _ = progress.equip(item) }
        }
        refreshOutfit()
    }

    func selectDifficulty(_ difficulty: SkyDifficulty) { coordinator.difficulty.select(difficulty) }

    func update(_ change: @escaping (inout SkyWorldProgress) -> Void) {
        coordinator.progress.update(change)
        applyMotion()
        // Sound switched off while he is talking: he stops now, not only from the next line on.
        if !progress.isSoundOn { audio.stopSpeaking() }
    }

    private func applyMotion() {
        scene?.reducesMotion = reducesMotion
        scene?.effectDensity = Float(progress.graphicsQuality.effectDensity(isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled))
    }
}
