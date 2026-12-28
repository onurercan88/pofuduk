import Foundation
import Observation
import UIKit
import PofudukCore

/// "Pofuduk'un Hava Macerası" on the home screen: the one place that holds its state. The rules are
/// `WeatherAdventureSession` (core); this runs the clock, the voice, the effects and the best score.
@MainActor
@Observable
final class WeatherAdventureViewModel {
    private(set) var stage: WeatherAdventureStage = .normalHome
    // What the bar above the field shows; assigned only when it changes, not every frame.
    private(set) var secondsLeft = 0
    private(set) var lives = 0
    private(set) var score = 0
    private(set) var hasShield = false
    private(set) var countdownLabel: String?
    private(set) var result: WeatherAdventureResult?
    private(set) var bestScore = 0
    /// Progress of the voice through the start screen's or the result's sentences.
    private(set) var track = SubtitleTrack()
    /// Lives as long as the game is open: made when it opens, released when it closes.
    private(set) var scene: WeatherAdventureScene?

    /// The app's sound switch.
    @ObservationIgnored var isSoundOn: () -> Bool = { true }
    /// Size of the field on screen, in points (its shape decides how fast things pass).
    @ObservationIgnored private(set) var fieldWidth = 360.0
    @ObservationIgnored private(set) var fieldHeight = 540.0

    @ObservationIgnored private var session: WeatherAdventureSession
    @ObservationIgnored private let scores: WeatherAdventureScoreManager
    @ObservationIgnored private let makeSpeech: @MainActor () -> SpeechServicing
    @ObservationIgnored private let feedback: WeatherAdventureFeedbackPlaying
    @ObservationIgnored private let seed: UInt64?
    @ObservationIgnored private let isVoiceOverRunning: () -> Bool
    @ObservationIgnored private var speech: SpeechServicing?
    @ObservationIgnored private var voice: (identifier: String?, pitch: Float, rate: Float) =
        (nil, VoiceTone.pofuduk.pitchMultiplier, SpeechService.defaultRate)
    @ObservationIgnored private var lastFrameTime: TimeInterval?
    @ObservationIgnored private var resultTask: Task<Void, Never>?
    /// Pause between the closing jingle and Pofuduk's words.
    @ObservationIgnored var resultSpeechDelay: Duration = .milliseconds(900)

    init(configuration: WeatherAdventureConfiguration = .standard, scoreStore: WeatherAdventureScoreStore,
         makeSpeech: @escaping @MainActor () -> SpeechServicing, feedback: WeatherAdventureFeedbackPlaying? = nil,
         seed: UInt64? = nil, isVoiceOverRunning: (() -> Bool)? = nil) {
        session = WeatherAdventureSession(configuration: configuration)
        scores = WeatherAdventureScoreManager(store: scoreStore)
        self.makeSpeech = makeSpeech
        self.feedback = feedback ?? WeatherAdventureFeedback()
        self.seed = seed
        self.isVoiceOverRunning = isVoiceOverRunning ?? { UIAccessibility.isVoiceOverRunning }
        bestScore = scores.bestScore
    }

    var isPanelOpen: Bool { stage.isPanelOpen }
    var engine: WeatherAdventureEngine? { session.engine }
    var characterState: WeatherAdventureCharacterState { session.characterState }
    var maxLives: Int { session.configuration.maxLives }
    var playerLine: Double { session.configuration.playerLine }
    var isSpeaking: Bool { track.status == .speaking }

    // MARK: - Invitation

    @discardableResult
    func invite() -> Bool {
        guard session.invite() else { return false }
        sync()
        return true
    }

    func decline() {
        guard session.decline() else { return }
        sync()
    }

    /// "Hadi oynayalım!": the character area becomes the game, on its start screen.
    func accept(voice identifier: String?, pitch: Float, rate: Float) {
        guard session.accept() else { return }
        voice = (identifier, pitch, rate)
        bestScore = scores.bestScore
        result = nil
        scene = WeatherAdventureScene(model: self)
        sync()
        say(WeatherAdventureTexts.ready)
    }

    // MARK: - Playing

    /// "Başla" and "Tekrar Oyna".
    func play() {
        let events = session.start(aspect: WeatherAdventureLayout(width: fieldWidth, height: fieldHeight).aspect,
                                   seed: seed)
        guard session.stage == .countdown else { return }
        silence()
        feedback.prepare()
        if isSoundOn(), !isVoiceOverRunning() { speech?.prepare() }   // for the result
        result = nil
        lastFrameTime = nil
        scene?.reset()
        handle(events)
        sync()
    }

    func move(_ direction: Int) {
        guard session.move(direction) else { return }
        sync()
    }

    /// A finger on the field went `points` further across. The scene draws it on its next frame.
    func drag(by points: Double) {
        guard fieldWidth > 0 else { return }
        session.drag(acrossFieldBy: points / fieldWidth)
    }

    func pause() {
        guard session.pause() else { return }
        lastFrameTime = nil
        sync()
    }

    func resume() {
        let events = session.resume()
        guard session.stage == .countdown else { return }
        feedback.prepare()
        lastFrameTime = nil
        handle(events)
        sync()
    }

    /// Back to the normal home screen: the scene and the game's voice are let go.
    func quit() {
        guard session.quit() else { return }
        silence()
        speech?.keepReady(false)
        speech = nil
        feedback.close()
        scene?.releaseResources()
        scene = nil
        result = nil
        sync()
    }

    /// The app leaves the foreground, or something else covers the game.
    func appBecameInactive() {
        if stage == .countdown || stage == .playing { pause() } else if isPanelOpen { silence() }
    }

    func fieldChanged(width: Double, height: Double) {
        guard width > 1, height > 1 else { return }
        fieldWidth = width
        fieldHeight = height
    }

    /// "Verilerimi sil" took the record away.
    func reloadBestScore() { bestScore = scores.bestScore }

    // MARK: - Clock

    /// Called by the scene for every frame. A long gap (the app was away) counts as one short frame at most.
    func frame(at time: TimeInterval) {
        let seconds = lastFrameTime.map { min(max(time - $0, 0), 0.1) } ?? 0
        lastFrameTime = time
        advance(by: seconds)
    }

    func advance(by seconds: TimeInterval) {
        guard stage == .countdown || stage == .playing else { return }
        let events = session.advance(by: seconds)
        handle(events)
        sync()
    }

    private func handle(_ events: [WeatherAdventureEvent]) {
        for event in events {
            switch event {
            case .countdown: play(.tick)
            case .started: play(.start)
            case .collected(let kind, _, _):
                play(kind == .sun ? .sun : .star)
                feedback.haptic(.collect)
            case .shieldGained:
                play(.shield)
                feedback.haptic(.shield)
            case .shieldUsed:
                play(.shield)
                feedback.haptic(.damage)
            case .damaged:
                play(.hit)
                feedback.haptic(.damage)
            case .finished(let outcome): finish(outcome)
            case .lightningWarning, .windWarning, .windPushed: break
            }
            if let words = WeatherAdventureTexts.announcement(event), isVoiceOverRunning() {
                UIAccessibility.post(notification: .announcement, argument: words)
            }
        }
        scene?.show(events)
    }

    private func finish(_ outcome: WeatherAdventureOutcome) {
        play(outcome == .victory ? .victory : .gameOver)
        feedback.haptic(outcome == .victory ? .success : .failure)
        if let finished = session.result {
            let recorded = scores.record(finished)
            result = recorded
            bestScore = recorded.bestScore
        }
        let lines = WeatherAdventureTexts.resultMessage(outcome)
        track.load(lines)
        resultTask?.cancel()
        resultTask = Task { [weak self] in
            guard let delay = self?.resultSpeechDelay else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.stage == .gameOver || self.stage == .victory else { return }
            self.say(lines)
        }
    }

    private func sync() {
        if stage != session.stage { stage = session.stage }
        let engine = session.engine
        let seconds = engine?.secondsLeft ?? Int(session.configuration.duration)
        if secondsLeft != seconds { secondsLeft = seconds }
        let left = engine?.lives ?? session.configuration.maxLives
        if lives != left { lives = left }
        let points = engine?.score.total ?? 0
        if score != points { score = points }
        let shield = engine?.hasShield ?? false
        if hasShield != shield { hasShield = shield }
        if countdownLabel != session.countdownLabel { countdownLabel = session.countdownLabel }
    }

    // MARK: - Sound and voice

    private func play(_ sound: WeatherAdventureSound) {
        if isSoundOn() { feedback.play(sound) }
    }

    /// Speaks and marks the words; silent without sound, a Turkish voice, or while VoiceOver is reading.
    private func say(_ lines: [String]) {
        speech?.stop()
        track.load(lines)
        guard isSoundOn(), !isVoiceOverRunning() else { return }
        let service = speech ?? makeSpeech()
        service.keepReady(true)   // until `quit`
        speech = service
        guard service.hasTurkishVoice else { return }
        service.setVoice(voice.identifier)
        service.setPitch(voice.pitch)
        service.onEvent = { [weak self] event in self?.handle(event) }
        service.speak(lines, rate: voice.rate)
    }

    func silence() {
        resultTask?.cancel()
        speech?.stop()
    }

    private func handle(_ event: SpeechEvent) {
        switch event {
        case .started(let i): track.didStart(sentenceAt: i)
        case .willSpeak(let range, let i): track.willSpeak(range, sentenceAt: i)
        case .finished(let i): track.didFinish(sentenceAt: i)
        case .paused: track.didPause()
        case .resumed: track.didResume()
        case .cancelled, .voiceUnavailable: track.didStop()
        }
    }
}
