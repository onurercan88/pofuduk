import Foundation
import PofudukCore

/// Plays one rendered sentence.
@MainActor
protocol VoicePlaying: AnyObject {
    /// The sample being heard.
    var position: Int { get }
    /// Heard to its end. Not the same as standing still: a phone call stops the player too.
    var isFinished: Bool { get }
    func play(_ sentence: VoiceSentence) -> Bool
    func pause()
    func resume() -> Bool
    func stop()
}

/// The audio session, shared with `SpeechService`: whoever claimed it last may close it.
@MainActor
protocol SpokenSession: AnyObject {
    func claim(for owner: AnyObject)
    func open() async
    func close(for owner: AnyObject)
}

/// What the app switches about "Gerçekçi ses"; the speaking itself goes through `SpeechServicing`.
@MainActor
protocol RealisticVoiceControlling: AnyObject {
    /// The setting, as it was stored.
    var isOn: Bool { get set }
    var isUsable: Bool { get }
    var onUsableChange: (() -> Void)? { get set }
    /// The user changed the setting: "on" also tries again after an error.
    func turn(_ on: Bool)
    /// Gets ready to speak soon. Does nothing while the voice is off or the app is in the background.
    func prepare()
}

/// Speaks with Pofuduk's own voice when the user turned it on, and with the phone's voice otherwise. Whatever goes wrong with the
/// first, the second goes on from that sentence; the next `speak` tries again.
@MainActor
final class RealisticSpeechService: SpeechServicing, RealisticVoiceControlling {
    var onEvent: ((SpeechEvent) -> Void)?
    var isOn = false
    /// Kept for as long as this object lives (see `followApp`).
    var observers: [NSObjectProtocol] = []

    private enum Speaker {
        case none
        /// The phone's voice, from this sentence on; `hasStarted`: something was heard already.
        case system(from: Int, hasStarted: Bool)
        case voice(Run)
    }

    /// One `speak` of the realistic voice.
    @MainActor
    private final class Run {
        let sentences: [String]
        let texts: [SpokenWordsText]
        let rate: Float
        var order: VoiceRun
        var rendered: [Int: VoiceSentence] = [:]
        var rendering: Task<Void, Never>?
        var nextToRender = 0
        var clock: Task<Void, Never>?
        var isSessionOpen = false
        var isPaused = false
        /// The sentence being heard, or the next one.
        var current = 0
        var playing: VoiceSentence?
        var nextWord = 0
        /// Something was heard already.
        var hasStarted = false
        /// Seconds: waiting for the next sentence, silence left before it, and the player standing still at `position`.
        var waited = 0.0, silence = 0.0, stoodStill = 0.0
        var position = 0
        /// Being late says something about the phone: the model was loaded, and nobody interrupted.
        var isFair: Bool

        init(_ sentences: [String], _ texts: [SpokenWordsText], rate: Float, isFair: Bool) {
            self.sentences = sentences
            self.texts = texts
            self.rate = rate
            self.isFair = isFair
            order = VoiceRun(sentences: sentences.count)
        }

        func end() {
            rendering?.cancel()
            clock?.cancel()
        }
    }

    private let system: SpeechServicing
    /// Also makes the sound of the videos to share.
    let voice: RealisticVoicing
    private let player: VoicePlaying
    private let session: SpokenSession
    private let isAppInBackground: @MainActor () -> Bool
    private let tickLength: Duration?
    /// The quiz and the games keep the phone busy, so a voice that is late there says nothing about the phone: only this object
    /// draws its conclusion (`health`).
    private let isGame: Bool
    private var health = VoiceHealth()
    /// The last one made with `forGame`.
    private weak var game: RealisticSpeechService?
    private var speaker = Speaker.none
    private var closing: Task<Void, Never>?

    /// - Parameter tickLength: nil in tests, which call `tick` themselves.
    init(system: SpeechServicing, voice: RealisticVoicing, player: VoicePlaying, session: SpokenSession,
         isAppInBackground: @escaping @MainActor () -> Bool, tickLength: Duration? = .milliseconds(25), isGame: Bool = false) {
        self.system = system
        self.voice = voice
        self.player = player
        self.session = session
        self.isAppInBackground = isAppInBackground
        self.tickLength = tickLength
        self.isGame = isGame
        system.onEvent = { [weak self] in self?.systemReported($0) }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// For the quiz and the games, which speak without touching the home screen's subtitles: the same voice, loaded once, and the
    /// setting as it is now.
    func forGame(system: SpeechServicing, player: VoicePlaying) -> RealisticSpeechService {
        let service = RealisticSpeechService(system: system, voice: voice, player: player, session: session,
                                             isAppInBackground: isAppInBackground, tickLength: tickLength, isGame: true)
        service.isOn = isOn
        game = service
        return service
    }

    // MARK: - The setting

    var isUsable: Bool { voice.isUsable }

    var onUsableChange: (() -> Void)? {
        get { voice.onUsableChange }
        set { voice.onUsableChange = newValue }
    }

    func turn(_ on: Bool) {
        stop()   // what is being said belongs to the other voice
        isOn = on
        game?.isOn = on
        if on {
            voice.retry()
            prepare()
        } else {
            voice.remove()
        }
    }

    func prepare() {
        if mayTryVoice, !isAppInBackground() { voice.prepare() }
    }

    func keepReady(_ isKept: Bool) { voice.keepLoaded(isKept, for: self) }

    // MARK: - SpeechServicing

    private var mayTryVoice: Bool { isOn && voice.isUsable && health.isUsable }
    var hasTurkishVoice: Bool { system.hasTurkishVoice || mayTryVoice }
    var activeVoice: VoiceOption? { system.activeVoice }
    func turkishVoices() -> [VoiceOption] { system.turkishVoices() }
    func setVoice(_ identifier: String?) { system.setVoice(identifier) }
    func setPitch(_ pitch: Float) { system.setPitch(pitch) }

    /// The file for a giggle while this voice is the one speaking. Recorded, so it is heard at once, whether the model is loaded or not.
    func recording(of laugh: String) -> String? {
        isOn && voice.isUsable ? TapReaction.recording(of: laugh) : nil
    }

    /// Not into the middle of a sentence. `system` asks for the recording.
    func playEffect(_ text: String) {
        if case .voice = speaker { return }
        system.playEffect(text)
    }

    func speak(_ sentences: [String], rate: Float) {
        stop()
        guard !sentences.isEmpty else { return }
        guard mayTryVoice, !isAppInBackground() else { return speakWithSystem(sentences, rate: rate) }
        let texts = sentences.map(SpokenWords.spoken)
        guard texts.allSatisfy({ Self.knowsLetters(of: $0, rate: Self.factor(rate)) }) else {
            return speakWithSystem(sentences, rate: rate)
        }
        let run = Run(sentences, texts, rate: rate, isFair: voice.isLoaded)
        speaker = .voice(run)
        openSession(for: run)
        renderNext(of: run)
        guard let tickLength else { return }
        run.clock = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: tickLength)
                guard !Task.isCancelled, let self else { return }
                let now = ContinuousClock.now
                self.tick(min((now - last) / .seconds(1), 0.1))   // time in which this thread stood still does not count
                last = now
            }
        }
    }

    func pause() {
        switch speaker {
        case .none: break
        case .system: system.pause()
        case .voice(let run):
            guard run.hasStarted, !run.isPaused else { return }   // before the first sound there is nothing to pause
            run.isPaused = true
            keptUp()   // so far, and the app may not come back
            run.isFair = false
            player.pause()
            onEvent?(.paused)
        }
    }

    func resume() {
        switch speaker {
        case .none: break
        case .system: system.resume()
        case .voice(let run):
            guard run.isPaused else { return }
            run.isPaused = false
            openSession(for: run)
            onEvent?(.resumed)
        }
    }

    /// Reports `.cancelled` at once, and only once.
    func stop() {
        guard case .voice(let run) = speaker else {
            system.stop()
            speaker = .none
            return
        }
        silence(run)
        speaker = .none
        if run.hasStarted { keptUp() }   // for as long as anyone listened
        system.stop()
        // Not at once: the next answer usually follows right away. This object stays until then, also when its game is over.
        closing = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            session.close(for: self)
        }
        onEvent?(.cancelled)
    }

    // MARK: - The app and the phone (see `followApp`)

    /// A call, Siri, or headphones that were pulled out. The user goes on when they want to. What was not heard yet is dropped:
    /// it would begin on the loudspeaker.
    func soundWasInterrupted() {
        let hasStarted: Bool
        switch speaker {
        case .none: return
        case .system(_, let started): hasStarted = started
        case .voice(let run): hasStarted = run.hasStarted
        }
        hasStarted ? pause() : stop()
    }

    func appEnteredBackground() {
        soundWasInterrupted()
        voice.release()
    }

    func memoryIsLow() {
        if isUsingVoice || game?.isUsingVoice == true { return }
        voice.release()
    }

    private var isUsingVoice: Bool {
        if case .voice = speaker { return true }
        return false
    }

    // MARK: - One tick

    /// - Parameter seconds: since the last tick.
    func tick(_ seconds: Double) {
        guard case .voice(let run) = speaker, !run.isPaused, !isAppInBackground() else { return }
        renderNext(of: run)
        guard run.isSessionOpen else {
            run.waited += seconds
            if run.waited >= VoiceRun.startPatience { fallBack(run, after: .silence) }
            return
        }
        if let sentence = run.playing { return listen(to: sentence, of: run, seconds) }
        if run.silence > 0 {
            run.silence -= seconds
            if run.silence > 0 { return }
        } else {
            run.waited += seconds
        }
        // A game goes on meanwhile: there his words come soon or in the phone's voice.
        switch run.order.next(waited: run.waited, isLoading: !isGame && !voice.isLoaded) {
        case .wait: break
        case .play(let i): play(i, of: run)
        case .system(_, let isLate): fallBack(run, after: isLate ? .slowness : .error)
        case .done: finish(run)
        }
    }

    private func play(_ i: Int, of run: Run) {
        guard let sentence = run.rendered.removeValue(forKey: i), player.play(sentence) else { return fallBack(run, after: .silence) }
        run.playing = sentence
        run.nextWord = 0
        run.position = 0
        run.stoodStill = 0
        run.hasStarted = true
        onEvent?(.started(sentence: i))
    }

    private func listen(to sentence: VoiceSentence, of run: Run, _ seconds: Double) {
        let isFinished = player.isFinished
        let position = isFinished ? Int.max : player.position
        while run.nextWord < sentence.words.count, sentence.words[run.nextWord].sample <= position {
            run.nextWord += 1
            onEvent?(.willSpeak(sentence.words[run.nextWord - 1].subtitle, sentence: run.current))
            guard isSpeaking(run) else { return }
        }
        if isFinished {
            let i = run.current
            run.playing = nil
            run.order.played(i)
            run.current = i + 1
            run.waited = 0
            run.silence = VoicePlayback.sentencePause
            if run.current == run.sentences.count { finish(run) }
            onEvent?(.finished(sentence: i))
        } else if position != run.position {
            run.position = position
            run.stoodStill = 0
        } else {
            run.stoodStill += seconds
            // Starting takes longer than going on (Bluetooth), and the player may count before anything is heard.
            let patience = position < VoicePlayback.playbackRate / 4 ? VoiceRun.startPatience : VoiceRun.stallPatience
            if run.stoodStill > patience { fallBack(run, after: .silence) }
        }
    }

    private func finish(_ run: Run) {
        run.end()
        speaker = .none
        voice.proven()
        keptUp()
        session.close(for: self)
    }

    private enum Trouble {
        case error
        /// The sentence is there, but the player or the audio session does not go on.
        case silence
        /// The sentence was not ready in time.
        case slowness
    }

    /// The phone's voice says the rest, a sentence that broke off from its beginning.
    private func fallBack(_ run: Run, after trouble: Trouble) {
        silence(run)
        if trouble != .error, run.isFair {
            if isGame { health.late() } else { voice.late(isTooSlow: trouble == .slowness) }
        } else if trouble == .slowness, !isGame, !run.hasStarted {
            voice.startedLate()
        }
        speakWithSystem(run.sentences, from: run.current, rate: run.rate)
        if trouble == .slowness, !isGame { prepare() }   // the next one comes sooner, or it turns out that this phone is too slow
    }

    private func keptUp() {
        health.onTime()
        voice.onTime()
    }

    // MARK: - Pieces

    private func openSession(for run: Run) {
        closing?.cancel()
        session.claim(for: self)
        run.isSessionOpen = false
        run.waited = 0
        Task { [weak self] in
            await self?.session.open()
            guard let self, self.isSpeaking(run), !run.isPaused else { return }
            run.isSessionOpen = true
            run.waited = 0   // how long the session took (Bluetooth) says nothing about the sentence
            run.stoodStill = 0
            if run.playing != nil, !self.player.resume() { self.fallBack(run, after: .error) }
        }
    }

    /// One sentence at a time, a little ahead of what is being heard.
    private func renderNext(of run: Run) {
        let i = run.nextToRender
        guard run.rendering == nil, run.order.mayRender(i), !isAppInBackground() else { return }
        run.nextToRender = i + 1
        run.rendering = Task { [weak self, voice] in
            let sentence = try? await voice.render(run.texts[i], rate: Self.factor(run.rate))
            guard let self, self.isSpeaking(run) else { return }
            run.rendering = nil
            guard let sentence else {
                run.order.failed(i)
                run.nextToRender = run.sentences.count   // the phone's voice takes over there
                return
            }
            run.rendered[i] = sentence
            run.order.rendered(i)
            self.renderNext(of: run)
        }
    }

    private func silence(_ run: Run) {
        run.end()
        player.stop()
    }

    private func isSpeaking(_ run: Run) -> Bool {
        if case .voice(let current) = speaker { return current === run }
        return false
    }

    private func speakWithSystem(_ sentences: [String], from first: Int = 0, rate: Float) {
        speaker = .system(from: first, hasStarted: false)
        system.speak(Array(sentences[first...]), rate: rate)
    }

    private func systemReported(_ event: SpeechEvent) {
        guard case .system(let first, _) = speaker else { return }
        switch event {
        case .started(let i):
            speaker = .system(from: first, hasStarted: true)
            onEvent?(.started(sentence: first + i))
        case .willSpeak(let range, let i): onEvent?(.willSpeak(range, sentence: first + i))
        case .finished(let i): onEvent?(.finished(sentence: first + i))
        case .voiceUnavailable:
            session.close(for: self)   // nobody took it over
            onEvent?(event)
        default: onEvent?(event)
        }
    }

    /// The user's speed, 1 = normal.
    private static func factor(_ rate: Float) -> Double { Double(rate / SpeechService.defaultRate) }

    private static func knowsLetters(of text: SpokenWordsText, rate: Double) -> Bool {
        let pieces = VoiceChunker.pieces(text.text, speed: VoicePlayback.modelSpeed(rate: rate))
        return !pieces.isEmpty && pieces.allSatisfy { VoiceAlphabet.ids($0.text) != nil }
    }
}
