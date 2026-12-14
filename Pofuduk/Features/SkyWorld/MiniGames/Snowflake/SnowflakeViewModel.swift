import Foundation
import Observation
import UIKit
import PofudukCore

/// "Kar Tanesi Atölyesi": the workshop's state for the screen. The rules are the core's `SnowflakeEngine`; this class
/// turns its events into Pofuduk's words, sounds and moods, and hands the finished round to the rewards. Nothing here
/// moves fast, so (unlike the flying games) Pofuduk reads every puzzle aloud.
@MainActor
@Observable
final class SnowflakeViewModel {
    private(set) var engine: SnowflakeEngine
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
    /// How the finished crystal is being held.
    private(set) var pose = SnowPose()

    let difficulty: SkyDifficulty
    @ObservationIgnored private let tuning: SnowflakeTuning
    @ObservationIgnored private let fixedSeed: UInt64?
    @ObservationIgnored private let rewards: RewardManager
    @ObservationIgnored private let audio: GameAudioManager
    @ObservationIgnored private let bestScore: () -> Int
    private var reaction: CharacterMood?
    @ObservationIgnored private var reactionUntil: TimeInterval = 0

    /// `timed` is off for a screen reader (nil: ask the system), so nothing runs out while it is being read.
    init(difficulty: SkyDifficulty, easyControls: Bool, seed: UInt64? = nil, rewards: RewardManager, audio: GameAudioManager,
         timed: Bool? = nil, bestScore: @escaping () -> Int) {
        self.difficulty = difficulty
        let tuning = SnowflakeTuning.make(difficulty, easyControls: easyControls,
                                          timed: timed ?? !UIAccessibility.isVoiceOverRunning)
        self.tuning = tuning
        fixedSeed = seed
        self.rewards = rewards
        self.audio = audio
        self.bestScore = bestScore
        engine = SnowflakeEngine(tuning: tuning, seed: seed)
    }

    // MARK: Read by the screen

    var stage: SkyRoundStage { clock.stage }
    var isPlaying: Bool { clock.stage == .playing }
    var maxLives: Int { tuning.lives ?? 0 }
    var hasLives: Bool { tuning.lives != nil }
    var linksRings: Bool { tuning.linksRings }
    var secondsLeft: Int? { engine.timeLeft.map { Int($0.rounded(.up)) } }
    var lookSecondsLeft: Int? { engine.lookLeft.map { Int($0.rounded(.up)) } }
    var infoCard: SkyInfoCard { SkyWorldTexts.snowFact(at: factsSeen + attempt) }

    /// What Pofuduk asks now.
    var prompt: String {
        engine.phase == .looking ? SkyWorldTexts.snowLookPrompt : SkyWorldTexts.snowPrompt(engine.puzzle)
    }

    var mood: CharacterMood {
        if let reaction { return reaction }
        switch engine.phase {
        case .looking: return .thinking
        case .explanation: return .happy
        case .finished: return engine.outcome == .completed ? .celebrating : .happy
        case .puzzle: return .idle
        }
    }

    // MARK: Round

    /// The rules card's "Başla".
    func begin() {
        audio.prepareEffects()
        clock.startWithoutCountdown()
        audio.play(.start)
        sayPrompt()
    }

    func restart() {
        attempt += 1
        engine = SnowflakeEngine(tuning: tuning, seed: fixedSeed.map { $0 &+ UInt64(attempt) })
        clock.restart()
        result = nil
        reward = nil
        reaction = nil
        pose = SnowPose()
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
        // What the pause cut off is said again and the puzzle's clock waits for him, but only once per line:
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
        // Neither the look at the crystal nor the puzzle's time runs while Pofuduk is still talking.
        if gameTime > 0, audio.track.status != .speaking, engine.timeLeft != nil || engine.lookLeft != nil {
            engine.tick(by: gameTime)
            react()
        }
        if reaction != nil, clockNow > reactionUntil { reaction = nil }
    }

    // MARK: Playing

    func pick(_ index: Int) {
        guard isPlaying else { return }
        engine.pick(index)
        react()
    }

    func turnRing(_ ring: Int, by step: Int = 1) {
        guard isPlaying else { return }
        engine.turnRing(ring, by: step)
        react()
    }

    func cycle(_ place: Int) {
        guard isPlaying else { return }
        engine.cycle(place)
        react()
    }

    func check() {
        guard isPlaying else { return }
        engine.check()
        react()
    }

    /// "Hazırım": the crystal has been looked at.
    func ready() {
        guard isPlaying else { return }
        engine.ready()
        react()
    }

    /// "Devam" under a finished crystal.
    func next() {
        guard isPlaying, engine.phase == .explanation else { return }
        engine.next()
        pose = SnowPose()
        if engine.phase == .finished { react() } else { sayPrompt() }
    }

    func turnCrystal(yaw: Double, pitch: Double) {
        pose = pose.turned(yawBy: yaw, pitchBy: pitch)
    }

    func hold(_ newPose: SnowPose) { pose = newPose }

    // MARK: Events

    private func sayPrompt() {
        var lines = [prompt]
        if engine.puzzle == .rings, tuning.linksRings { lines.append(SkyWorldTexts.snowLinkedRings) }
        audio.say(lines)
    }

    /// The hint, with why the answer was wrong in Rahat Keşif: shown and said alike.
    var hintLines: [String] {
        guard let hint = engine.hint else { return [] }
        return difficulty.explainsMistakes ? [hint, SkyWorldTexts.snowWhy(engine.puzzle)] : [hint]
    }

    private func react() {
        for event in engine.drainEvents() {
            switch event {
            case .miss:
                audio.play(.hit)
                audio.haptic(.damage)
                set(.thinking, for: 1.5)
                if !hintLines.isEmpty, engine.outcome == nil { audio.say(hintLines) }
            case .moved:
                audio.play(.tick)
                audio.haptic(.collect)
            case .solved:
                audio.play(.sun)
                audio.haptic(.success)
                set(.celebrating, for: 1.2)
                audio.say([SkyWorldTexts.snowCorrect, SkyWorldTexts.snowFactLine(engine.puzzle)])
            case .hidden:
                sayPrompt()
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
        resultLines = SkyWorldTexts.snowResult(completed: completed, tier: finished.tier)
        audio.say(resultLines + SkyWorldTexts.rewardNews(news, for: finished))
    }

    #if DEBUG
    /// For CI pictures: finishes the puzzle on screen the right way.
    func solveForScreenshot() {
        switch engine.puzzle {
        case .missingArm, .memory:
            ready()
            if let index = engine.options.firstIndex(of: engine.arm) { pick(index) }
        case .rings:
            for ring in engine.turns.indices {
                while engine.phase == .puzzle, engine.turns[ring] != 0 { turnRing(ring) }
            }
        case .symmetry:
            for place in engine.draft.indices {
                while engine.phase == .puzzle, engine.draft[place] != engine.arm.branches[place] { cycle(place) }
            }
            check()
        }
    }
    #endif
}
