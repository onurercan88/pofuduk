import Foundation
import Observation
import UIKit
import PofudukCore

/// "Gökkuşağını Kurtar": the rescue's state for the screen. The rules are the core's `RainbowEngine`; this class turns
/// its events into Pofuduk's words, sounds and moods, and hands the finished round to the rewards. Nothing here moves
/// fast, so Pofuduk reads every puzzle aloud.
@MainActor
@Observable
final class RainbowViewModel {
    private(set) var engine: RainbowEngine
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
    @ObservationIgnored private let tuning: RainbowTuning
    @ObservationIgnored private let fixedSeed: UInt64?
    @ObservationIgnored private let rewards: RewardManager
    @ObservationIgnored private let audio: GameAudioManager
    @ObservationIgnored private let bestScore: () -> Int
    private var reaction: CharacterMood?
    @ObservationIgnored private var reactionUntil: TimeInterval = 0
    /// A clue is being heard again: that must not stop the clock.
    @ObservationIgnored private var isRepeating = false

    /// `timed` is off for a screen reader (nil: ask the system), so nothing runs out while it is being read.
    init(difficulty: SkyDifficulty, easyControls: Bool, seed: UInt64? = nil, rewards: RewardManager, audio: GameAudioManager,
         timed: Bool? = nil, bestScore: @escaping () -> Int) {
        self.difficulty = difficulty
        let tuning = RainbowTuning.make(difficulty, easyControls: easyControls,
                                        timed: timed ?? !UIAccessibility.isVoiceOverRunning)
        self.tuning = tuning
        fixedSeed = seed
        self.rewards = rewards
        self.audio = audio
        self.bestScore = bestScore
        engine = RainbowEngine(tuning: tuning, seed: seed)
    }

    // MARK: Read by the screen

    var stage: SkyRoundStage { clock.stage }
    var isPlaying: Bool { clock.stage == .playing }
    var maxLives: Int { tuning.lives ?? 0 }
    var hasLives: Bool { tuning.lives != nil }
    var showsShape: Bool { tuning.showsShape }
    var isSecondBow: Bool { tuning.secondBow }
    var secondsLeft: Int? { engine.timeLeft.map { Int($0.rounded(.up)) } }
    var lookSecondsLeft: Int? { engine.lookLeft.map { Int($0.rounded(.up)) } }
    var infoCard: SkyInfoCard { SkyWorldTexts.rainbowFact(at: factsSeen + attempt) }

    /// What Pofuduk asks now.
    var prompt: String {
        engine.phase == .looking ? SkyWorldTexts.rainbowLookPrompt : SkyWorldTexts.rainbowPrompt(engine.stage)
    }

    /// What has to be known besides the question.
    var note: String? {
        guard engine.phase == .puzzle else { return nil }
        if engine.stage == .missing, tuning.secondBow { return SkyWorldTexts.rainbowSecondBow }
        if engine.stage == .clues, engine.clues.contains(where: { if case .before = $0 { return true } else { return false } }) {
            return SkyWorldTexts.rainbowBesideNote
        }
        return nil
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

    /// The rules card shows the whole rainbow and Pofuduk names its colours.
    func tellStory() {
        guard clock.stage == .intro else { return }
        audio.say([SkyWorldTexts.rainbowStory])
    }

    /// The rules card's "Başla".
    func begin() {
        audio.prepareEffects()
        clock.startWithoutCountdown()
        audio.play(.start)
        sayPrompt(after: [SkyWorldTexts.rainbowStorm])
    }

    func restart() {
        attempt += 1
        engine = RainbowEngine(tuning: tuning, seed: fixedSeed.map { $0 &+ UInt64(attempt) })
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
        // Neither the look at the row nor the puzzle's time runs while Pofuduk is still putting the question.
        let isAsking = audio.track.status == .speaking && !isRepeating
        if gameTime > 0, !isAsking, engine.timeLeft != nil || engine.lookLeft != nil {
            engine.tick(by: gameTime)
            react()
        }
        if reaction != nil, clockNow > reactionUntil { reaction = nil }
    }

    // MARK: Playing

    func pick(_ color: RainbowColor) {
        guard isPlaying else { return }
        engine.pick(color)
        react()
    }

    func takeBack(_ index: Int) {
        guard isPlaying else { return }
        engine.takeBack(index)
        react()
    }

    func check() {
        guard isPlaying else { return }
        engine.check()
        react()
    }

    /// "Hazırım": the row has been looked at.
    func ready() {
        guard isPlaying else { return }
        engine.ready()
        react()
    }

    /// "Devam" under a repaired quarter.
    func next() {
        guard isPlaying, engine.phase == .explanation else { return }
        engine.next()
        if engine.phase == .finished { react() } else { sayPrompt() }
    }

    /// A tap on a clue reads it again.
    func hear(_ clue: RainbowClue) {
        guard isPlaying else { return }
        isRepeating = true
        audio.say([clue.text])
    }

    // MARK: Events

    private func say(_ lines: [String]) {
        isRepeating = false
        audio.say(lines)
    }

    private func sayPrompt(after opening: [String] = []) {
        var lines = opening + [prompt]
        if let note { lines.append(note) }
        // Read out too, for players who cannot read yet.
        if engine.stage == .clues { lines += engine.clues.map(\.text) }
        say(lines)
    }

    /// The hint, with why the answer was wrong in Rahat Keşif: shown and said alike.
    var hintLines: [String] {
        guard let hint = engine.hint else { return [] }
        return difficulty.explainsMistakes ? [hint, SkyWorldTexts.rainbowWhy(engine.stage)] : [hint]
    }

    private func react() {
        for event in engine.drainEvents() {
            switch event {
            case .miss:
                audio.play(.hit)
                audio.haptic(.damage)
                set(.thinking, for: 1.5)
                if !hintLines.isEmpty, engine.outcome == nil { say(hintLines) }
            case .placed, .takenBack:
                audio.play(.tick)
                audio.haptic(.collect)
            case .solved:
                audio.play(.sun)
                audio.haptic(.success)
                set(.celebrating, for: 1.2)
                say([SkyWorldTexts.rainbowCorrect, SkyWorldTexts.rainbowFactLine(engine.stage)])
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
        resultLines = SkyWorldTexts.rainbowResult(completed: completed, tier: finished.tier)
        say(resultLines + SkyWorldTexts.rewardNews(news, for: finished))
    }

    #if DEBUG
    /// For CI pictures: finishes the puzzle on screen the right way.
    func solveForScreenshot() {
        ready()
        while engine.phase == .puzzle, let next = engine.nextSlot { pick(engine.target[next]) }
        if engine.stage == .clues { check() }
    }
    #endif
}
