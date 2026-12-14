import Foundation
import Observation
import UIKit
import PofudukCore

/// "Su Döngüsü Macerası": the journey's state for the screen. The rules are the core's `WaterCycleEngine`; this class
/// turns its events into Pofuduk's words, sounds and moods, and hands the finished journey to the rewards. Nothing
/// here moves fast, so (unlike the flying games) Pofuduk reads every question aloud.
@MainActor
@Observable
final class WaterCycleViewModel {
    private(set) var engine: WaterCycleEngine
    private(set) var clock = SkyRoundClock()
    private(set) var result: SkyGameResult?
    private(set) var reward: SkyRewardOutcome?
    private(set) var bestBefore = 0
    /// What Pofuduk says about the round (without the news, which the card lists).
    private(set) var resultLines: [String] = []
    private(set) var attempt = 0
    /// Rounds of this game finished before this screen opened: each visit starts at the next card.
    @ObservationIgnored var factsSeen = 0
    private(set) var clockNow: TimeInterval = 0
    /// Time not yet in `clockNow`.
    @ObservationIgnored private var undrawn: TimeInterval = 0

    let difficulty: SkyDifficulty
    @ObservationIgnored private let tuning: WaterCycleTuning
    @ObservationIgnored private let fixedSeed: UInt64?
    @ObservationIgnored private let rewards: RewardManager
    @ObservationIgnored private let audio: GameAudioManager
    @ObservationIgnored private let bestScore: () -> Int
    private var reaction: CharacterMood?
    @ObservationIgnored private var reactionUntil: TimeInterval = 0

    /// `timed` is off for a screen reader (nil: ask the system), so no question runs out while it is being read.
    init(difficulty: SkyDifficulty, easyControls: Bool, seed: UInt64? = nil, rewards: RewardManager, audio: GameAudioManager,
         timed: Bool? = nil, bestScore: @escaping () -> Int) {
        self.difficulty = difficulty
        let tuning = WaterCycleTuning.make(difficulty, easyControls: easyControls,
                                           timed: timed ?? !UIAccessibility.isVoiceOverRunning)
        self.tuning = tuning
        fixedSeed = seed
        self.rewards = rewards
        self.audio = audio
        self.bestScore = bestScore
        engine = WaterCycleEngine(tuning: tuning, seed: seed)
    }

    // MARK: Read by the screen

    var stage: SkyRoundStage { clock.stage }
    var isPlaying: Bool { clock.stage == .playing }
    var maxLives: Int { tuning.lives ?? 0 }
    var hasLives: Bool { tuning.lives != nil }
    var secondsLeft: Int? { engine.timeLeft.map { Int($0.rounded(.up)) } }
    var infoCard: SkyInfoCard { SkyWorldTexts.waterFact(at: factsSeen + attempt) }

    var mood: CharacterMood {
        if let reaction { return reaction }
        switch engine.phase {
        case .explanation: return .happy
        case .finished: return engine.outcome == .completed ? .celebrating : .happy
        case .question, .action, .ordering: return .idle
        }
    }

    // MARK: Round

    /// The rules card's "Başla".
    func begin() {
        audio.prepareEffects()
        clock.startWithoutCountdown()
        audio.play(.start)
        audio.say([engine.question.prompt])
    }

    func restart() {
        attempt += 1
        engine = WaterCycleEngine(tuning: tuning, seed: fixedSeed.map { $0 &+ UInt64(attempt) })
        clock.restart()
        result = nil
        reward = nil
        reaction = nil
        audio.clearCaption()
        begin()
    }

    /// The caption already said a second time after a pause.
    @ObservationIgnored private var replayed: Int?

    func pause() {
        guard clock.stage == .playing else { return }
        clock.pause()
        audio.stopSpeaking()
    }

    func resume() {
        guard clock.stage == .paused else { return }
        clock.resume()
        // What the pause cut off is said again and the question's clock waits for him, but only once per line:
        // pausing over and over must not hold the time for good.
        guard audio.track.status != .finished, !audio.captionLines.isEmpty, audio.captionCount != replayed else { return }
        audio.say(audio.captionLines)
        replayed = audio.captionCount
    }

    /// Called once per frame with real seconds.
    func step(by dt: TimeInterval) {
        var next = clock
        let gameTime = next.tick(by: dt)
        if next != clock { clock = next }   // written back unchanged, it would redraw everything
        undrawn += dt
        if undrawn > 0.025 {   // 30 pictures a second are enough for this slow motion
            clockNow += undrawn
            undrawn = 0
        }
        // The question's clock waits while Pofuduk is still reading it out.
        if gameTime > 0, audio.track.status != .speaking, engine.timeLeft != nil {
            engine.tick(by: gameTime)
            react()
        }
        if reaction != nil, clockNow > reactionUntil { reaction = nil }
    }

    // MARK: Playing

    func choose(_ option: WaterOption) {
        guard isPlaying else { return }
        engine.choose(option.id)
        react()
    }

    func perform(_ moveID: Int) {
        guard isPlaying else { return }
        engine.perform(moveID)
        react()
    }

    /// A dragged piece is let go: carried if it is near enough to its place.
    func release(_ moveID: Int, at spot: WaterSpot, in size: CGSize) {
        guard let landed = engine.landing(of: moveID, at: spot, width: size.width, height: size.height) else { return }
        perform(landed)
    }

    /// "Devam" under an explanation.
    func next() {
        guard isPlaying, engine.phase == .explanation else { return }
        engine.next()
        audio.say([engine.phase == .ordering ? SkyWorldTexts.waterOrderPrompt : engine.question.prompt])
    }

    func place(_ step: WaterStep) {
        guard isPlaying else { return }
        engine.place(step)
        react()
    }

    // MARK: Events

    private func react() {
        for event in engine.drainEvents() {
            switch event {
            case .correct:
                audio.play(.star)
                audio.haptic(.collect)
                set(.celebrating, for: 1.2)
                audio.say([SkyWorldTexts.waterCorrect, engine.stage.instruction])
            case .miss:
                audio.play(.hit)
                audio.haptic(.damage)
                set(.thinking, for: 1.5)
                if let hint = engine.hint, engine.outcome == nil { audio.say([hint]) }
            case .moved:
                audio.play(.tick)
                audio.haptic(.collect)
            case .actionDone:
                audio.play(.sun)
                audio.haptic(.success)
                audio.say([engine.stage.explanation])
            case .orderStep:
                audio.play(.star)
                audio.haptic(.collect)
                set(.happy, for: 0.8)
            case .finished(let outcome):
                finish(completed: outcome == .completed)
            }
        }
    }

    private func set(_ mood: CharacterMood, for seconds: TimeInterval) {
        reaction = mood
        reactionUntil = clockNow + seconds
    }

    private func finish(completed: Bool) {
        clock.finish()
        guard let finished = engine.result(difficulty: difficulty) else { return }
        bestBefore = bestScore()
        result = finished
        let news = rewards.record(finished)
        reward = news
        reaction = nil
        audio.play(completed ? .victory : .gameOver)
        audio.haptic(completed ? .success : .failure)
        resultLines = SkyWorldTexts.waterResult(completed: completed, tier: finished.tier)
        audio.say(resultLines + SkyWorldTexts.rewardNews(news, for: finished))
    }
}
