import Foundation
import Observation
import PofudukCore

/// "Yıldız Avcısı": the flight's state for the screen. The rules are the core's `StarCatcherEngine`; this class feeds
/// it game time (through `SkyRoundClock`, so pauses and the countdown cost nothing), turns its events into sounds,
/// captions and Pofuduk's moods, and hands the finished flight to the rewards.
@MainActor
@Observable
final class StarCatcherViewModel {
    private(set) var engine: StarCatcherEngine
    private(set) var clock = SkyRoundClock()
    private(set) var result: SkyGameResult?
    private(set) var reward: SkyRewardOutcome?
    private(set) var bestBefore = 0
    /// What Pofuduk says about the round (without the news, which the card lists).
    private(set) var resultLines: [String] = []
    private(set) var attempt = 0
    /// Rounds of this game finished before this screen opened: each visit starts at the next card.
    @ObservationIgnored var factsSeen = 0
    private(set) var hitUntil: TimeInterval = 0
    private(set) var clockNow: TimeInterval = 0
    private(set) var mood: CharacterMood = .idle
    /// VoiceOver: which way the next gap lies. The count moves even when the words repeat.
    private(set) var guidance = ""
    private(set) var guidanceCount = 0

    let difficulty: SkyDifficulty
    @ObservationIgnored private let tuning: StarCatcherTuning
    @ObservationIgnored private let fixedSeed: UInt64?
    @ObservationIgnored private let rewards: RewardManager
    @ObservationIgnored private let audio: GameAudioManager
    @ObservationIgnored private let bestScore: () -> Int
    @ObservationIgnored private var moodUntil: TimeInterval = 0
    @ObservationIgnored private var lastAdvice: SkyGuide.Advice?
    @ObservationIgnored private var guidedAt: TimeInterval = 0
    @ObservationIgnored private var captionAt: TimeInterval = 0
    @ObservationIgnored private var captionUntil: TimeInterval?
    @ObservationIgnored private var bumpSaidAt: TimeInterval = -60
    /// Where Pofuduk was when the finger came down.
    @ObservationIgnored private var dragOrigin: (x: Double, y: Double)?

    init(difficulty: SkyDifficulty, easyControls: Bool, seed: UInt64? = nil, rewards: RewardManager, audio: GameAudioManager,
         bestScore: @escaping () -> Int) {
        self.difficulty = difficulty
        tuning = .make(difficulty, easyControls: easyControls)
        fixedSeed = seed
        self.rewards = rewards
        self.audio = audio
        self.bestScore = bestScore
        engine = StarCatcherEngine(tuning: .make(difficulty, easyControls: easyControls), seed: seed)
    }

    // MARK: Read by the screen

    var stage: SkyRoundStage { clock.stage }
    var guidesByVoice: Bool { audio.usesVoiceOver }
    var isPlaying: Bool { clock.stage == .playing }
    var maxLives: Int { tuning.lives ?? 0 }
    var hasLives: Bool { tuning.lives != nil }
    /// Rahat Keşif shows no countdown of seconds, only how far the flight has come.
    var showsTime: Bool { difficulty.hasTimePressure }
    var isHitFlashing: Bool { clockNow < hitUntil }
    var secondsLeft: Int { engine.secondsLeft }
    var infoCard: SkyInfoCard { SkyWorldTexts.starFact(at: factsSeen + attempt) }
    var accessibilitySummary: String {
        var parts: [String] = []
        if showsTime { parts.append("Kalan süre \(engine.secondsLeft) saniye") }
        parts.append("\(engine.stars) yıldız")
        parts.append("\(engine.suns) güneş parçacığı")
        if let lives = engine.lives { parts.append("\(lives) can") }
        if engine.isRainbowTime { parts.append("gökkuşağı zamanı") }
        return parts.joined(separator: ", ")
    }

    // MARK: Round

    /// The rules card's "Başla".
    func begin() {
        audio.prepareEffects()
        // Captions only during a flight: letting the audio session go after a sentence holds the main thread for
        // about half a second (see SpeechService).
        caption(SkyWorldTexts.starStart)
        clock.start()
        audio.play(.tick)
    }

    func restart() {
        attempt += 1
        engine = StarCatcherEngine(tuning: tuning, seed: fixedSeed.map { $0 &+ UInt64(attempt) })
        clock.restart()
        result = nil
        reward = nil
        mood = .idle
        hitUntil = 0
        lastAdvice = nil
        bumpSaidAt = -60
        dragOrigin = nil
        audio.clearCaption()
        begin()
    }

    func pause() {
        guard clock.stage == .playing || clock.stage == .countdown else { return }
        clock.pause()
        dragOrigin = nil
        audio.stopSpeaking()
    }

    func resume() { clock.resume() }

    /// Called once per frame with real seconds.
    func step(by dt: TimeInterval) {
        let previousLabel = clock.countdownLabel
        var next = clock
        let gameTime = next.tick(by: dt)
        if next != clock { clock = next }   // written back unchanged, it would redraw everything
        clockNow += dt
        if clock.stage == .countdown, clock.countdownLabel != previousLabel, clock.countdownLabel != nil {
            audio.play(clock.countdownLabel == "BAŞLA!" ? .start : .tick)
        }
        if gameTime > 0, engine.outcome == nil {
            engine.advance(by: gameTime)
            for event in engine.drainEvents() { react(to: event) }
            guide()
        }
        if clock.stage == .paused { captionUntil? += dt }   // the pause card hides the words, so they wait
        if let until = captionUntil, clockNow > until {
            captionUntil = nil
            audio.clearCaption()
        }
        if clockNow > moodUntil, mood != .idle, engine.outcome == nil { mood = .idle }
        if engine.outcome != nil, clock.stage != .finished { finish() }
    }

    // MARK: Steering

    /// A finger moving on the sky: Pofuduk goes where it goes, counted from where he was (so the finger never has to
    /// cover him). Distances are in the sky's own units, up positive.
    func drag(dx: Double, dy: Double) {
        guard isPlaying else { return }
        // Not simply where he is: the wind holds him aside, and a touch must not move where he is heading.
        let origin = dragOrigin ?? (x: engine.dragStartX, y: engine.playerY)
        dragOrigin = origin
        engine.steer(toX: origin.x + dx, y: origin.y + dy)
    }

    func endDrag() { dragOrigin = nil }

    func nudge(dx: Int, dy: Int) {
        guard isPlaying else { return }
        if audio.usesVoiceOver, dx != 0 {
            engine.guidedNudge(dx)   // the advised way goes all the way into the gap
        } else {
            engine.nudge(dx: dx, dy: dy, step: tuning.assist ? 0.55 : 0.45)
        }
    }

    /// Says the way when it changes, and again after a moment while there is still a step to take.
    private func guide() {
        guard audio.usesVoiceOver, clockNow - captionAt > 1.5, let advice = engine.advice else { return }   // let a sentence be heard
        let overdue = advice.steer != .stay && clockNow - guidedAt > 2
        guard advice != lastAdvice || overdue else { return }
        lastAdvice = advice
        guidedAt = clockNow
        guidance = advice.steer.words
        guidanceCount += 1
    }

    // MARK: Events

    private func react(to event: StarEvent) {
        switch event {
        case .hit(let livesLeft):
            audio.play(.hit)
            audio.haptic(.damage)
            hitUntil = clockNow + 0.5
            set(.surprised, for: 1.0)
            sayBump(SkyWorldTexts.starHit, livesLeft: livesLeft)
        case .starCollected:
            audio.play(.star)
            audio.haptic(.collect)
            set(.happy, for: 0.6)
        case .sunCollected:
            audio.play(.sun)
            audio.haptic(.collect)
            set(.celebrating, for: 0.8)
        case .rainbowStarted:
            audio.play(.shield)
            audio.haptic(.success)
            caption(SkyWorldTexts.starRainbow)
            set(.celebrating, for: 1.2)
        case .finished:
            break
        }
    }

    /// A bump is also put into words (VoiceOver reads them; with the sound off they are what is noticed). A lost life
    /// is always told; without lives not more often than every few seconds. The last one is told by the result.
    private func sayBump(_ words: [String], livesLeft: Int?) {
        if let livesLeft {
            guard livesLeft > 0 else { return }
            caption(words + [SkyWorldTexts.livesLeft(livesLeft)])
        } else if clockNow - bumpSaidAt > 8 {
            caption(words)
        } else {
            return
        }
        bumpSaidAt = clockNow
    }

    private func caption(_ lines: [String]) {
        audio.show(lines)
        captionAt = clockNow
        captionUntil = clockNow + SkyWorldTexts.captionSeconds(for: lines)
    }

    private func set(_ new: CharacterMood, for seconds: TimeInterval) {
        mood = new
        moodUntil = clockNow + seconds
    }

    private func finish() {
        clock.finish()
        guard let outcome = engine.outcome, let finished = engine.result(difficulty: difficulty) else { return }
        bestBefore = bestScore()
        result = finished
        let news = rewards.record(finished)
        reward = news
        let completed = outcome == .completed
        mood = completed ? .celebrating : .happy
        audio.play(completed ? .victory : .gameOver)
        audio.haptic(completed ? .success : .failure)
        captionUntil = nil   // the result's words stay on the card
        resultLines = SkyWorldTexts.starResult(completed: completed, tier: finished.tier)
        audio.say(resultLines + SkyWorldTexts.rewardNews(news, for: finished))
    }
}
