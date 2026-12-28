import Foundation
import Observation
import UIKit
import PofudukCore

/// One visit to the quiz: runs the countdown, the voice and the statistics. The rules are `QuizSession` (core).
@MainActor
@Observable
final class QuizViewModel {
    /// nil = the start screen.
    private(set) var session: QuizSession?
    private(set) var secondsLeft = 0
    private(set) var fractionLeft = 1.0
    private(set) var urgency: QuizTimerUrgency = .calm
    private(set) var history: QuizHistory
    /// What Pofuduk is saying right now: the progress of the voice through `lines`.
    private(set) var track = SubtitleTrack()
    /// The sentences being said and where each stands on screen.
    private(set) var lines: [QuizSpokenLine] = []
    private(set) var speechCue: SpokenWordCue?
    /// Pofuduk's short happy moment after the joker.
    private(set) var isCheeringJoker = false

    var readsQuestions: Bool {
        didSet {
            defaults.set(readsQuestions, forKey: Self.readKey)
            if !readsQuestions { silence() }
        }
    }
    var givesVoiceFeedback: Bool {
        didSet {
            defaults.set(givesVoiceFeedback, forKey: Self.feedbackKey)
            if !givesVoiceFeedback { silence() }
        }
    }

    static let readKey = "pofuduk.quiz.readQuestions"
    static let feedbackKey = "pofuduk.quiz.voiceFeedback"

    private let engine: MeteorologyQuizEngine?
    private let manager: QuizHistoryManager
    private let speech: SpeechServicing
    private let rate: Float
    private let defaults: UserDefaults
    /// The real clock: the demo mode's frozen time must not freeze the countdown.
    private let now: () -> Date
    private let isVoiceOverRunning: () -> Bool
    private var random: QuizRandom
    private var pace = SpeechPace()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var cheer: Task<Void, Never>?
    @ObservationIgnored private var readingGuard: Task<Void, Never>?
    /// DEBUG UI tests only: the options say which one is right.
    var marksCorrectOption = false

    init(bank: MeteorologyQuestionBank?, historyStore: QuizHistoryStore, speech: SpeechServicing,
         rate: Float, defaults: UserDefaults = .standard, seed: UInt64? = nil,
         now: @escaping () -> Date = { Date() },
         isVoiceOverRunning: (() -> Bool)? = nil) {
        engine = bank.map(MeteorologyQuizEngine.init)
        manager = QuizHistoryManager(store: historyStore)
        history = manager.history
        self.speech = speech
        self.rate = rate
        self.defaults = defaults
        self.now = now
        self.isVoiceOverRunning = isVoiceOverRunning ?? { UIAccessibility.isVoiceOverRunning }
        random = QuizRandom(seed: seed)
        // Until the player chooses, the quiz follows the app's sound switch.
        let soundOn = defaults.object(forKey: "pofuduk.soundOn") == nil || defaults.bool(forKey: "pofuduk.soundOn")
        readsQuestions = defaults.object(forKey: Self.readKey) == nil ? soundOn : defaults.bool(forKey: Self.readKey)
        givesVoiceFeedback = defaults.object(forKey: Self.feedbackKey) == nil ? soundOn : defaults.bool(forKey: Self.feedbackKey)
        speech.onEvent = { [weak self] event in self?.handle(event) }
    }

    var isAvailable: Bool { engine != nil }
    /// Pofuduk is still reading the question.
    var isCountdownWaiting: Bool { session?.isCountdownWaiting == true }
    /// Leaving now would lose a round.
    var isMidGame: Bool {
        guard let session else { return false }
        switch session.phase {
        case .asking, .correct: return session.result == nil
        case .failed, .completed: return false
        }
    }

    var appearance: CharacterAppearance {
        guard let session else {
            return CharacterAppearance(mood: track.status == .speaking ? .speaking : .happy, theme: .cloudy)
        }
        let theme: WeatherTheme = session.isFinalQuestion ? .night : .cloudy
        let mood: CharacterMood
        switch session.phase {
        case .correct, .completed: mood = .celebrating
        case .failed: mood = session.result?.outcome == .timedOut ? .surprised : .sad
        case .asking:
            if urgency == .critical { mood = .warning }
            else if urgency == .attention { mood = .surprised }
            else if isCheeringJoker { mood = .happy }
            else if track.status == .speaking { mood = .speaking }
            else { mood = .idle }
        }
        return CharacterAppearance(mood: mood, theme: theme, speechCue: mood == .speaking ? speechCue : nil)
    }

    /// The missed questions, newest first (questions no longer in the bank are left out).
    var missedQuestions: [QuizQuestion] {
        history.missedQuestionIds.compactMap { engine?.bank.question(id: $0) }
    }

    // MARK: - Playing

    func startGame() {
        guard let engine else { return }
        silence()
        let plan = engine.makeGame(seen: manager.history.seenQuestionIds, using: &random)
        manager.forget(plan.forgottenIds)
        session = QuizSession(questions: plan.questions)
        resetClock()
    }

    /// The whole question is on screen. Silent, its countdown starts now; read aloud, when the reading ends.
    /// A redraw restarts neither.
    func questionAppeared() {
        guard var game = session else { return }
        let events = game.questionAppeared(at: now(), beingRead: canSpeak(readsQuestions))
        guard !events.isEmpty else { return }
        // Anything older stops before the countdown starts listening for the end of the voice.
        speech.stop()
        session = game
        apply(events)
        refreshClock()
        if game.isCountdownWaiting { watchReading() } else { startTicker() }
        say(QuizNarration.question(number: game.number, question: game.current, options: game.visibleOptions),
            if: readsQuestions)
    }

    private func startCountdown() {
        guard var game = session, game.isCountdownWaiting else { return }
        readingGuard?.cancel()
        game.startCountdown(at: now())
        session = game
        refreshClock()
        startTicker()
    }

    /// A voice that falls silent without saying so (no events at all) must not hold the countdown for good. The
    /// patience grows with the sentence, for voices that report no single words, and leaves room for the phone's voice when the
    /// realistic one does not come.
    private func watchReading() {
        readingGuard?.cancel()
        let patience = 5 + VoiceRun.startPatience + 0.15 * Double(track.currentSentence?.count ?? 0)
        readingGuard = Task { [weak self] in
            try? await Task.sleep(for: .seconds(patience))
            guard !Task.isCancelled else { return }
            self?.startCountdown()
        }
    }

    func choose(_ optionId: String) {
        change { $0.answer(optionId, at: now()) }
    }

    func useJoker() {
        guard var game = session else { return }
        let events = game.useJoker(at: now(), using: &random)
        guard !events.isEmpty else { return }
        session = game
        apply(events)
        // The joker ends a reading that was still going on: the countdown runs.
        refreshClock()
        startTicker()
        say(QuizNarration.joker, if: givesVoiceFeedback)
        isCheeringJoker = true
        cheer?.cancel()
        cheer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.isCheeringJoker = false
        }
    }

    func next() {
        guard var game = session else { return }
        silence()
        game.advance()
        session = game
        if game.phase == .asking { resetClock() }
    }

    /// The quiz came on the screen. Its voice stays ready until it is closed, however long the player thinks.
    func screenOpened() { speech.keepReady(true) }

    func screenClosed() {
        backToStart()
        speech.keepReady(false)
    }

    func backToStart() {
        ticker?.cancel()
        cheer?.cancel()
        readingGuard?.cancel()
        session = nil
        silence()
        history = manager.history
    }

    func resetHistory() {
        manager.reset()
        history = manager.history
    }

    // MARK: - Clock

    /// Called a few times a second while a question is open; the time itself comes from the clock.
    func tick() {
        let before = urgency
        change { $0.tick(at: now()) }
        refreshClock()
        if session?.phase == .asking, urgency > before, urgency >= .attention {
            UIAccessibility.post(notification: .announcement,
                                 argument: urgency == .critical ? "Son 5 saniye" : "Son 10 saniye")
        }
    }

    func appDidLeave() {
        session?.appDidLeave(at: now())
        speech.stop()
    }

    func appDidReturn() {
        change { $0.appDidReturn(at: now()) }
        refreshClock()
        // Leaving may have started a countdown that was waiting for the reading.
        if session?.phase == .asking, session?.timer.isRunning == true { startTicker() }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled, self.session?.phase == .asking else { return }
                self.tick()
            }
        }
    }

    private func resetClock() {
        isCheeringJoker = false
        urgency = .calm
        fractionLeft = 1
        secondsLeft = session.map { Int($0.timer.limit) } ?? 0
    }

    private func refreshClock() {
        guard let timer = session?.timer else { return }
        let time = now()
        let seconds = timer.remainingSeconds(at: time)
        if seconds != secondsLeft { secondsLeft = seconds }
        fractionLeft = timer.fractionRemaining(at: time)
        let level = timer.urgency(at: time)
        if level != urgency { urgency = level }
    }

    // MARK: - Events and voice

    private func change(_ step: (inout QuizSession) -> [QuizEvent]) {
        guard var game = session else { return }
        let events = step(&game)
        // Assigned only when something changed, so the countdown's ticks don't redraw the whole screen.
        if game != session { session = game }
        guard !events.isEmpty else { return }
        apply(events)
        ticker?.cancel()
        isCheeringJoker = false
        refreshClock()
        announceOutcome(of: game)
    }

    private func apply(_ events: [QuizEvent]) {
        manager.record(events, at: now())
        history = manager.history
    }

    private func announceOutcome(of game: QuizSession) {
        let question = game.current
        switch game.phase {
        case .correct(let points):
            say(QuizNarration.correct(points: points, isChampion: game.result?.isSuccess == true, question: question),
                if: givesVoiceFeedback)
        case .failed:
            let message = game.result?.outcome == .timedOut ? QuizTexts.timeoutMessage : QuizTexts.wrongMessage
            say(QuizNarration.failure(message: message, question: question), if: givesVoiceFeedback)
        case .asking, .completed:
            break
        }
    }

    /// Silent when switched off, without a Turkish voice, or while VoiceOver is reading.
    private func canSpeak(_ wanted: Bool) -> Bool { wanted && speech.hasTurkishVoice && !isVoiceOverRunning() }

    /// Speaks, marking the words on screen.
    private func say(_ wantedLines: [QuizSpokenLine], if wanted: Bool) {
        speech.stop()
        speechCue = nil
        guard canSpeak(wanted) else {
            lines = []
            track.load([])
            return
        }
        lines = wantedLines
        track.load(wantedLines.map(\.text))
        speech.speak(wantedLines.map(\.text), rate: rate)
    }

    func silence() {
        speech.stop()
        speechCue = nil
        lines = []
        track.load([])
    }

    // MARK: - Words on screen

    private var spokenLine: QuizSpokenLine? {
        guard track.isActive, let index = track.currentIndex, lines.indices.contains(index) else { return nil }
        return lines[index]
    }

    /// Pofuduk is reading what stands at `place`.
    func isReading(_ place: QuizSpokenLine.Place) -> Bool { spokenLine?.place == place }

    /// The word of `shown` (the text at `place`) being said right now.
    func mark(_ shown: String, at place: QuizSpokenLine.Place) -> TextRange? {
        guard let line = spokenLine, line.place == place, track.status == .speaking,
              let word = track.wordRange else { return nil }
        return line.mark(word, in: shown)
    }

    private func handle(_ event: SpeechEvent) {
        switch event {
        case .started(let i): track.didStart(sentenceAt: i)
        case .willSpeak(let range, let i):
            track.willSpeak(range, sentenceAt: i)
            let time = Date()
            if let last = speechCue { pace.observe(word: last.word, startedAt: last.startedAt, nextStartedAt: time) }
            speechCue = HomeViewModel.word(in: track.sentences, sentence: i, range: range).map {
                SpokenWordCue(word: $0, startedAt: time, secondsPerLetter: pace.secondsPerLetter)
            }
        case .finished(let i):
            track.didFinish(sentenceAt: i)
            speechCue = nil
        case .paused: track.didPause()
        case .resumed: track.didResume()
        case .cancelled:
            track.didStop()
            speechCue = nil
        case .voiceUnavailable: track.load([])
        }
        if isCountdownWaiting { followReading(event) }
    }

    /// The countdown runs once the voice is done with the question: finished, stopped, interrupted (a call pauses
    /// it, and the quiz has no button to resume) or missing.
    private func followReading(_ event: SpeechEvent) {
        switch event {
        case .started, .willSpeak, .resumed: watchReading()
        case .finished:
            if track.status == .finished { startCountdown() } else { watchReading() }
        case .paused, .cancelled, .voiceUnavailable: startCountdown()
        }
    }
}
