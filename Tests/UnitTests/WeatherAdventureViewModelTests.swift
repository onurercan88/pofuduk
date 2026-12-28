import XCTest
import PofudukCore
@testable import Pofuduk

/// The mini game on the home screen: invitation, scene, clock, voice, effects, best score. The rules themselves are
/// tested in PofudukCore.
@MainActor
final class WeatherAdventureViewModelTests: XCTestCase {
    final class MemoryScores: WeatherAdventureScoreStore, @unchecked Sendable {
        var best = 0
        func bestScore() -> Int { best }
        func save(bestScore: Int) { best = bestScore }
        func clear() { best = 0 }
    }

    @MainActor
    final class RecordingFeedback: WeatherAdventureFeedbackPlaying {
        private(set) var prepared = 0
        private(set) var sounds: [WeatherAdventureSound] = []
        private(set) var haptics: [WeatherAdventureHaptic] = []
        func prepare() { prepared += 1 }
        func play(_ sound: WeatherAdventureSound) { sounds.append(sound) }
        func haptic(_ haptic: WeatherAdventureHaptic) { haptics.append(haptic) }
    }

    private lazy var speech = PreviewSpeechService()
    private let scores = MemoryScores()

    /// A two second game: nothing reaches Pofuduk that soon, so it is won with 10 points.
    private func makeModel(feedback: RecordingFeedback, voiceOver: Bool = false) -> WeatherAdventureViewModel {
        var configuration = WeatherAdventureConfiguration.standard
        configuration.duration = 2
        let speech = self.speech
        let model = WeatherAdventureViewModel(configuration: configuration, scoreStore: scores,
                                              makeSpeech: { speech }, feedback: feedback, seed: 7,
                                              isVoiceOverRunning: { voiceOver })
        model.resultSpeechDelay = .zero
        return model
    }

    private func start(_ model: WeatherAdventureViewModel) {
        model.invite()
        model.accept(voice: nil, pitch: 1, rate: 0.5)
        model.play()
        model.advance(by: 3.1)
    }

    func testAcceptingOpensTheStartScreenAndReadsIt() {
        let model = makeModel(feedback: RecordingFeedback())
        XCTAssertTrue(model.invite())
        XCTAssertNil(model.scene)
        model.accept(voice: nil, pitch: 1, rate: 0.5)
        XCTAssertEqual(model.stage, .gameReady)
        XCTAssertNotNil(model.scene)
        XCTAssertEqual(speech.spokenSentences, WeatherAdventureTexts.ready)
        XCTAssertEqual(model.lives, 3)
        XCTAssertEqual(model.secondsLeft, 2)
        XCTAssertEqual(model.score, 0)
    }

    func testTheSceneIsMadeOnceAndReleasedOnLeaving() {
        let model = makeModel(feedback: RecordingFeedback())
        start(model)
        let scene = model.scene
        model.accept(voice: nil, pitch: 1, rate: 0.5)
        model.play()
        XCTAssertTrue(model.scene === scene)
        XCTAssertEqual(model.stage, .playing)
        XCTAssertTrue(speech.isKeptReady, "the result is told at once, however long the game was paused")
        model.quit()
        XCTAssertFalse(speech.isKeptReady)
        XCTAssertNil(model.scene)
        XCTAssertEqual(model.stage, .normalHome)
    }

    func testWinningKeepsTheRecordAndSaysSo() async throws {
        let feedback = RecordingFeedback()
        let model = makeModel(feedback: feedback)
        start(model)
        model.advance(by: 3)
        XCTAssertEqual(model.stage, .victory)
        XCTAssertEqual(model.result?.score, 10)
        XCTAssertEqual(model.result?.isNewRecord, true)
        XCTAssertEqual(scores.best, 10)
        XCTAssertEqual(model.bestScore, 10)
        XCTAssertTrue(feedback.sounds.contains(.victory))
        XCTAssertEqual(feedback.haptics.last, .success)
        for _ in 0..<500 where speech.spokenSentences != WeatherAdventureTexts.victory {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(speech.spokenSentences, WeatherAdventureTexts.victory)

        model.play()   // "Tekrar Oyna"
        XCTAssertEqual(model.stage, .countdown)
        XCTAssertNil(model.result)
        XCTAssertEqual(model.score, 0)
        XCTAssertEqual(model.secondsLeft, 2)
    }

    func testLeavingTheAppPausesAndCostsNoTime() {
        let model = makeModel(feedback: RecordingFeedback())
        start(model)
        model.advance(by: 0.5)
        model.appBecameInactive()
        XCTAssertEqual(model.stage, .paused)
        let left = model.secondsLeft
        model.advance(by: 600)
        XCTAssertEqual(model.secondsLeft, left)
        XCTAssertEqual(model.stage, .paused)
        model.resume()
        XCTAssertEqual(model.stage, .countdown)
        XCTAssertEqual(model.countdownLabel, "3")
        model.advance(by: 3.1)
        XCTAssertEqual(model.stage, .playing)
    }

    func testALongGapBetweenFramesIsOneShortStep() {
        let model = makeModel(feedback: RecordingFeedback())
        model.invite()
        model.accept(voice: nil, pitch: 1, rate: 0.5)
        model.play()
        model.frame(at: 100)
        model.frame(at: 700)
        XCTAssertEqual(model.stage, .countdown)
        XCTAssertEqual(model.countdownLabel, "3")
    }

    func testWithTheSoundOffTheGameIsSilentButStillFelt() {
        let feedback = RecordingFeedback()
        let model = makeModel(feedback: feedback)
        model.isSoundOn = { false }
        start(model)
        model.advance(by: 3)
        XCTAssertEqual(model.stage, .victory)
        XCTAssertTrue(feedback.sounds.isEmpty)
        XCTAssertTrue(speech.spokenSentences.isEmpty)
        XCTAssertEqual(feedback.haptics, [.success])
    }

    func testVoiceOverIsNotTalkedOver() {
        let model = makeModel(feedback: RecordingFeedback(), voiceOver: true)
        model.invite()
        model.accept(voice: nil, pitch: 1, rate: 0.5)
        XCTAssertTrue(speech.spokenSentences.isEmpty)
    }

    // MARK: - On the home screen

    private func makeHome(speech: PreviewSpeechService) -> HomeViewModel {
        let suite = "WeatherAdventureViewModelTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 15))!
        let container = DependencyContainer(speech: speech,
                                            location: HomeViewModelTests.StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            adventureScoreStore: scores,
                                            liveRepository: HomeViewModelTests.FailingRepository(),
                                            initialDemoScenario: .sunny, now: { now })
        return HomeViewModel(container: container, defaults: defaults)
    }

    func testTappingPofudukInvitesAndNotNowKeepsTheHomeScreen() async {
        let voice = PreviewSpeechService()
        let home = makeHome(speech: voice)
        await home.onAppear()
        home.stop()
        home.tapCharacter()
        XCTAssertEqual(home.adventure.stage, .invitation)
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.invitation)
        XCTAssertEqual(home.track.sentences, SkyWorldTexts.invitation)
        home.declineGame()
        XCTAssertEqual(home.adventure.stage, .normalHome)
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.declined)
        XCTAssertNotNil(home.snapshot)
    }

    func testTappingPofudukWhileHeSpeaksInvitesAndTheWeatherCanBeHeardAgain() async throws {
        let voice = PreviewSpeechService()
        let home = makeHome(speech: voice)
        await home.onAppear()
        let weather = try XCTUnwrap(home.briefing?.sentences)
        XCTAssertTrue(home.track.isActive, "he is telling the weather")
        home.tapCharacter()
        XCTAssertEqual(home.adventure.stage, .invitation)
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.invitation)
        home.declineGame()
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.declined)
        home.stop()
        home.playOrReplay()
        XCTAssertEqual(voice.spokenSentences.dropFirst(), weather.dropFirst(), "the same weather, without introducing himself again")
    }

    func testTheLoadingPictureStandsBetweenTheLaughAndTheWorld() async throws {
        let home = makeHome(speech: PreviewSpeechService())
        await home.onAppear()
        home.stop()
        home.tapCharacter()
        home.acceptSkyWorld()
        XCTAssertTrue(home.isOpeningSkyWorld, "nothing else can be tapped from here on")
        XCTAssertFalse(home.showsSkyLoading, "he laughs first")
        XCTAssertFalse(home.showSkyWorld)
        for _ in 0..<150 where !home.showSkyWorld { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(home.showSkyWorld)
        XCTAssertTrue(home.showsSkyLoading, "the picture stays until the world is on screen")
        home.skyWorldAppeared()
        XCTAssertFalse(home.showsSkyLoading)
        XCTAssertFalse(home.isOpeningSkyWorld)
        home.closeSkyWorld()
        XCTAssertNil(home.skyWorld)
    }

    func testAcceptingTheSkyWorldKeepsTheHomeScreenAndOpensTheWorld() async {
        let voice = PreviewSpeechService()
        let home = makeHome(speech: voice)
        await home.onAppear()
        home.stop()
        let weather = home.snapshot
        home.tapCharacter()
        XCTAssertEqual(home.adventure.stage, .invitation)
        home.acceptSkyWorld()
        XCTAssertEqual(home.adventure.stage, .normalHome, "the invitation is answered")
        XCTAssertTrue(voice.spokenSentences.isEmpty, "the home voice is quiet")
        home.openSkyWorld()
        XCTAssertTrue(home.showSkyWorld)
        XCTAssertTrue(home.isCovered)
        XCTAssertNotNil(home.skyWorld)
        XCTAssertNotNil(weather)
        XCTAssertNotNil(home.snapshot, "weather and place are untouched")
        home.closeSkyWorld()
        XCTAssertFalse(home.showSkyWorld)
        XCTAssertNil(home.skyWorld)
        XCTAssertNotNil(home.snapshot)
    }

    func testAcceptingKeepsTheWeatherAndStopsTheHomeVoice() async {
        let voice = PreviewSpeechService()
        let home = makeHome(speech: voice)
        await home.onAppear()
        home.stop()
        let weather = home.snapshot
        home.tapCharacter()
        home.acceptGame()
        XCTAssertEqual(home.adventure.stage, .gameReady)
        XCTAssertTrue(voice.spokenSentences.isEmpty)
        XCTAssertEqual(home.track.sentences, home.briefing?.sentences)
        XCTAssertEqual(home.track.currentIndex, 0, "back home he is at the start of the weather, not at its goodbye")
        XCTAssertEqual(home.snapshot, weather)
        home.playOrReplay()
        XCTAssertTrue(voice.spokenSentences.isEmpty, "nothing talks over the game")
        home.adventure.quit()
        XCTAssertEqual(home.adventure.stage, .normalHome)
    }

    func testAQuestionTakesTheInvitationsPlace() async {
        let home = makeHome(speech: PreviewSpeechService())
        await home.onAppear()
        home.stop()
        home.tapCharacter()
        await home.conversation.ask("Yarın hava nasıl?")
        XCTAssertEqual(home.adventure.stage, .normalHome)
    }

    func testDeletingMyDataErasesTheRecord() async {
        scores.best = 480
        let home = makeHome(speech: PreviewSpeechService())
        XCTAssertEqual(home.adventure.bestScore, 480)
        await home.deleteAllData()
        XCTAssertEqual(scores.best, 0)
        XCTAssertEqual(home.adventure.bestScore, 0)
    }
}
