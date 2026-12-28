import Foundation
import Observation
import PofudukCore

/// Text + voice questions. Owns conversation context; hands answers to the home screen for speech.
@MainActor
@Observable
final class ConversationViewModel {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let fromUser: Bool
        let text: String
    }

    var inputText = ""
    private(set) var history: [Message] = []
    private(set) var isThinking = false
    private(set) var isListening = false
    private(set) var microphoneMessage: String?

    /// The last question could not be matched to anything: the suggestions stay visible under the answer then.
    private(set) var lastQuestionNotUnderstood = false
    /// Topic of the previous question: its own suggestion is not offered again.
    private(set) var lastTopic: WeatherTopic?

    /// Questions worth asking now: time of day and forecast decide (Core: `QuestionSuggestionEngine`).
    var suggestions: [String] {
        QuestionSuggestionEngine().suggestions(now: now(), timeZone: currentPlace()?.timeZone ?? .current,
                                               snapshot: snapshot(), lastTopic: lastTopic)
    }

    // Wiring set by HomeViewModel.
    @ObservationIgnored var snapshot: () -> WeatherSnapshot? = { nil }
    @ObservationIgnored var currentPlace: () -> Place? = { nil }
    /// The home place is not known yet, but being looked for.
    @ObservationIgnored var isFindingPlace: () -> Bool = { false }
    /// How long a question waits for that.
    @ObservationIgnored var placePatience: Duration = .seconds(10)
    @ObservationIgnored var demoScenario: () -> MockWeatherData.Scenario? = { nil }
    /// The answer, the question, whether it is about the home place (false: the question named another one), and which one
    /// that was when he looked (nil: none was known).
    @ObservationIgnored var onAnswer: (Briefing, String, Bool, Place?) -> Void = { _, _, _, _ in }
    @ObservationIgnored var willListen: () -> Void = {}

    @ObservationIgnored private var manager = ConversationManager()
    @ObservationIgnored private let service: WeatherQueryService
    @ObservationIgnored private let recognizer: SpeechRecognizing
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var listenTimeout: Task<Void, Never>?
    /// Counts microphone sessions: a cancelled one (also one still waiting for permission) may not come back.
    @ObservationIgnored private var listenAttempt = 0

    init(service: WeatherQueryService, recognizer: SpeechRecognizing, now: @escaping () -> Date) {
        self.service = service
        self.recognizer = recognizer
        self.now = now
    }

    var canSend: Bool { !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking }

    func send() async {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        inputText = ""
        await ask(text)
    }

    func ask(_ text: String) async {
        cancelListening()   // a suggestion tapped or a question typed while listening: that one is asked, not both
        history.append(Message(fromUser: true, text: text))
        isThinking = true
        var query = manager.interpret(text, now: now())
        lastQuestionNotUnderstood = query.topic == .unknown
        lastTopic = query.topic.isSmallTalk ? lastTopic : query.topic
        // "Kadıköy'de hava nasıl?": no offline list knows the name, so it is looked up. When nothing matches a sure
        // name, the answer says so instead of speaking for another place; a word that was only a guess ("piknik için")
        // is dropped and the question answered as it is.
        var missing: String?
        if let mention = query.placeMention {
            let guess = query.placeMentionIsGuess
            let place = await service.findPlace(named: mention, exactly: guess)
            manager.resolveMention(with: place)
            query.placeMention = nil
            if let place {
                query.namedPlace = place
                query.province = nil
            } else if !guess {
                missing = mention
            }
        }
        // Asked before the place is found: "Önce bir konum seçmen gerekiyor." would be wrong.
        if missing == nil, query.needsCurrentPlace {
            for _ in 0..<100 where isFindingPlace() { try? await Task.sleep(for: placePatience / 100) }
        }
        let home = currentPlace()
        let answer: Briefing
        if let missing {
            answer = service.placeNotFound(missing)
        } else {
            answer = await service.answer(query, currentPlace: home, demoScenario: demoScenario())
        }
        isThinking = false
        history.append(Message(fromUser: false, text: answer.fullText))
        onAnswer(answer, text, missing == nil && query.province == nil && query.namedPlace == nil, home)
    }

    /// Context is tied to a place; switching location starts a fresh conversation.
    func resetContext() { manager.reset() }

    func clearHistory() {
        history = []
        inputText = ""
        lastTopic = nil
        lastQuestionNotUnderstood = false
        manager.reset()
    }

    // MARK: - Microphone

    func toggleListening() async {
        if isListening { finishListening(); return }
        microphoneMessage = nil
        listenAttempt += 1
        let attempt = listenAttempt
        let authorized = await recognizer.requestAuthorization()
        guard attempt == listenAttempt else { return }   // something else took over meanwhile
        guard authorized else {
            microphoneMessage = "Sesli soru için mikrofon ve konuşma tanıma izni gerekiyor. Yazarak da sorabilirsin."
            return
        }
        willListen()
        isListening = true
        do {
            try await recognizer.start { [weak self] text, isFinal in
                guard let self, self.isListening, attempt == self.listenAttempt else { return }
                // An error ends recognition with empty text; keep what was heard until then.
                if !text.isEmpty || !isFinal { self.inputText = text }
                if isFinal { self.finishListening() }
            }
        } catch {
            guard attempt == listenAttempt else { return }
            isListening = false
            recognizer.stop()
            microphoneMessage = "Şu an konuşma tanıma kullanılamıyor. Yazarak sorabilirsin."
            return
        }
        // Tapped again, or taken over, while the microphone was still starting.
        guard isListening, attempt == listenAttempt else {
            if !isListening { recognizer.stop() }
            return
        }
        if !recognizer.isOnDeviceSupported {
            microphoneMessage = "Bu cihazda konuşman tanınmak üzere Apple'a gönderilir."
        }
        listenTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.finishListening()
        }
    }

    /// Closes the microphone without sending, because something else (a game, another screen) takes over and the
    /// button that would end listening is out of sight. What was heard so far stays in the question field.
    func cancelListening() {
        listenAttempt += 1
        guard isListening else { return }   // stopping the recognizer also closes the shared audio session
        isListening = false
        listenTimeout?.cancel()
        microphoneMessage = nil
        recognizer.stop()
    }

    private func finishListening() {
        guard isListening else { return }
        isListening = false
        listenTimeout?.cancel()
        recognizer.stop()
        if canSend {
            Task { await send() }
        } else if inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            microphoneMessage = "Seni duyamadım. Tekrar dener misin? Yazarak da sorabilirsin."
        }
    }
}
