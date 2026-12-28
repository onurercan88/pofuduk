import XCTest
import PofudukCore
@testable import Pofuduk

@MainActor
final class QuizViewModelTests: XCTestCase {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private final class Store: QuizHistoryStore, @unchecked Sendable {
        var history = QuizHistory()
        func load() -> QuizHistory { history }
        func save(_ history: QuizHistory) { self.history = history }
        func clear() { history = QuizHistory() }
    }

    private let clock = Clock()
    private let store = Store()

    private func makeDefaults(soundOn: Bool = true) -> UserDefaults {
        let suite = "QuizViewModelTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(soundOn, forKey: "pofuduk.soundOn")
        return defaults
    }

    private func makeQuiz(speech: PreviewSpeechService, soundOn: Bool = true, voiceOver: Bool = false) throws -> QuizViewModel {
        QuizViewModel(bank: try QuizResources.loadBank(), historyStore: store, speech: speech, rate: 0.5,
                      defaults: makeDefaults(soundOn: soundOn), seed: 1, now: { [clock] in clock.now },
                      isVoiceOverRunning: { voiceOver })
    }

    func testTheAppShipsAll165Questions() throws {
        let bank = try QuizResources.loadBank()
        XCTAssertEqual(bank.count, 165)
        for level in QuizDifficulty.allCases {
            XCTAssertEqual(bank.questions(for: level).count, level.poolSize, level.rawValue)
        }
    }

    func testAQuestionIsReadAnsweredAndRemembered() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        quiz.startGame()
        XCTAssertEqual(quiz.secondsLeft, 30)
        quiz.questionAppeared()
        let question = try XCTUnwrap(quiz.session?.current)
        XCTAssertEqual(speech.spokenSentences.prefix(2), ["Soru 1.", question.question])
        XCTAssertEqual(quiz.track.currentSentence, "Soru 1.")

        clock.advance(4)
        quiz.choose(question.correctOptionId)
        XCTAssertEqual(quiz.session?.phase, .correct(points: 100))
        XCTAssertEqual(quiz.session?.score, 100)
        XCTAssertEqual(speech.spokenSentences.first, "Doğru! 100 puan kazandın.")
        XCTAssertEqual(quiz.history.totalCorrect, 1)
        XCTAssertEqual(quiz.appearance.mood, .celebrating)

        quiz.next()
        XCTAssertEqual(quiz.session?.number, 2)
        XCTAssertEqual(quiz.secondsLeft, 30)
    }

    func testTheWordBeingReadIsMarkedOnScreen() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        quiz.startGame()
        quiz.questionAppeared()
        let session = try XCTUnwrap(quiz.session)
        let option = session.current.options[0]

        speech.onEvent?(.started(sentence: 2))
        XCTAssertTrue(quiz.isReading(.option(option.id)))
        XCTAssertFalse(quiz.isReading(.question))
        // The first word after "A şıkkı: " is the first word of the option.
        let first = String(option.text.prefix { $0 != " " })
        speech.onEvent?(.willSpeak(TextRange(location: "A şıkkı: ".utf16.count, length: first.utf16.count), sentence: 2))
        XCTAssertEqual(quiz.mark(option.text, at: .option(option.id)), TextRange(location: 0, length: first.utf16.count))
        XCTAssertNil(quiz.mark(session.current.question, at: .question))

        quiz.silence()
        XCTAssertFalse(quiz.isReading(.option(option.id)))
    }

    func testTheCountdownWaitsForTheReading() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        quiz.startGame()
        quiz.questionAppeared()
        XCTAssertTrue(quiz.isCountdownWaiting)
        clock.advance(20)
        quiz.tick()
        XCTAssertEqual(quiz.secondsLeft, 30)

        let last = speech.spokenSentences.count - 1
        speech.onEvent?(.started(sentence: last))
        XCTAssertTrue(quiz.isCountdownWaiting)
        speech.onEvent?(.finished(sentence: last))
        XCTAssertFalse(quiz.isCountdownWaiting)
        clock.advance(5)
        quiz.tick()
        XCTAssertEqual(quiz.secondsLeft, 25)
    }

    func testAnInterruptedOrSilentQuestionDoesNotHoldTheCountdown() throws {
        let speech = PreviewSpeechService()
        let interrupted = try makeQuiz(speech: speech)
        interrupted.startGame()
        interrupted.questionAppeared()
        speech.pause()
        XCTAssertFalse(interrupted.isCountdownWaiting)

        let silent = try makeQuiz(speech: PreviewSpeechService(), soundOn: false)
        silent.startGame()
        silent.questionAppeared()
        XCTAssertFalse(silent.isCountdownWaiting)
    }

    func testTheCountdownEndsTheRound() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        quiz.startGame()
        quiz.questionAppeared()
        speech.stop() // the reading is cut short: the countdown runs
        clock.advance(21)
        quiz.tick()
        XCTAssertEqual(quiz.secondsLeft, 9)
        XCTAssertEqual(quiz.urgency, .attention)
        XCTAssertEqual(quiz.appearance.mood, .surprised)
        clock.advance(5)
        quiz.tick()
        XCTAssertEqual(quiz.urgency, .critical)
        XCTAssertEqual(quiz.appearance.mood, .warning)

        clock.advance(10)
        quiz.tick()
        XCTAssertEqual(quiz.session?.phase, .failed)
        XCTAssertEqual(quiz.session?.result?.outcome, .timedOut)
        XCTAssertEqual(quiz.history.timedOutQuestions, 1)
        XCTAssertEqual(quiz.history.resetGames, 1)
        XCTAssertEqual(speech.spokenSentences.first, "Zaman doldu!")

        quiz.startGame()
        XCTAssertEqual(quiz.session?.number, 1)
        XCTAssertEqual(quiz.session?.jokerUsed, false)
    }

    func testTheJokerLeavesTwoOptionsAndSaysSo() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        quiz.startGame()
        quiz.questionAppeared()
        quiz.useJoker()
        XCTAssertEqual(quiz.session?.visibleOptions.count, 2)
        XCTAssertEqual(speech.spokenSentences, [QuizTexts.jokerMessage])
        XCTAssertEqual(quiz.appearance.mood, .happy)
        XCTAssertEqual(quiz.history.jokersUsed, 1)
    }

    func testSilentWithTheSoundOffAndWithVoiceOver() throws {
        for (soundOn, voiceOver) in [(false, false), (true, true)] {
            let speech = PreviewSpeechService()
            let quiz = try makeQuiz(speech: speech, soundOn: soundOn, voiceOver: voiceOver)
            quiz.startGame()
            quiz.questionAppeared()
            quiz.choose(try XCTUnwrap(quiz.session?.current.correctOptionId))
            XCTAssertTrue(speech.spokenHistory.isEmpty, "sound on \(soundOn), VoiceOver \(voiceOver)")
            XCTAssertEqual(quiz.session?.score, 100, "the game plays the same")
        }
    }

    /// The view model outlives its screen, so the screen says when it opens and closes.
    func testTheVoiceStaysReadyWhileTheQuizIsOpen() throws {
        let speech = PreviewSpeechService()
        let quiz = try makeQuiz(speech: speech)
        XCTAssertFalse(speech.isKeptReady)
        quiz.screenOpened()
        quiz.startGame()
        quiz.questionAppeared()
        XCTAssertTrue(speech.isKeptReady)
        quiz.backToStart()
        XCTAssertTrue(speech.isKeptReady, "\"Başlangıca Dön\" stays in the quiz")
        quiz.startGame()
        quiz.screenClosed()
        XCTAssertFalse(speech.isKeptReady)
        XCTAssertNil(quiz.session)
    }

    func testDeleteAllDataClearsTheQuizHistory() async {
        store.history.completedGames = 3
        let container = DependencyContainer(speech: PreviewSpeechService(), quizHistoryStore: store,
                                            initialDemoScenario: .sunny)
        await container.deleteAllData()
        XCTAssertEqual(store.history, QuizHistory())
    }
}
