import XCTest
import PofudukCore
@testable import Pofuduk

/// The Sky World's screens and managers on top of the tested core rules: opening, choosing an island from the list,
/// the camera requests, playing the storm game, rewards, settings and the data that "Verilerimi sil" erases.
@MainActor
final class SkyWorldViewModelTests: XCTestCase {
    @MainActor
    final class RecordingFeedback: WeatherAdventureFeedbackPlaying {
        private(set) var sounds: [WeatherAdventureSound] = []
        private(set) var haptics: [WeatherAdventureHaptic] = []
        func prepare() {}
        func play(_ sound: WeatherAdventureSound) { sounds.append(sound) }
        func haptic(_ haptic: WeatherAdventureHaptic) { haptics.append(haptic) }
    }

    private let store = InMemorySkyWorldProgressStore()
    private lazy var voice = PreviewSpeechService()
    private lazy var feedback = RecordingFeedback()
    private var closed = 0

    private func makeModel(progress: SkyWorldProgress? = nil, voiceOver: Bool = false) -> SkyWorldViewModel {
        if let progress { store.save(progress) }
        let voice = voice
        let coordinator = SkyWorldCoordinator(store: store, makeSpeech: { () -> SpeechServicing in voice },
                                              voice: (nil, 1, 1), feedback: feedback, wants3D: false, forcesFlat: true, gameSeed: 7,
                                              isVoiceOverRunning: { voiceOver })
        return SkyWorldViewModel(coordinator: coordinator, onClose: { [unowned self] in closed += 1 })
    }

    func testOpeningGreetsAndStartsOnTheSquareWithoutA3DScene() {
        let model = makeModel()
        XCTAssertTrue(model.isFlat, "no GPU needed for the screens")
        XCTAssertTrue(model.isReady, "the flat world needs no loading picture")
        model.begin()
        XCTAssertEqual(model.screen, .square)
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.welcome)
        XCTAssertEqual(model.audio.captionLines, SkyWorldTexts.welcome, "the caption is the spoken text")
        XCTAssertTrue(model.progress.hasSeenWelcome)
        XCTAssertEqual(model.selection.cameraTarget, .character)
    }

    func testChoosingAnIslandFromTheListOpensItsCardAndAsksTheCameraToApproach() {
        let model = makeModel()
        model.begin()
        let before = model.selection.cameraRequest
        model.select(.storm)
        XCTAssertEqual(model.screen, .island(.storm))
        XCTAssertEqual(model.selectedInfo?.island, .storm)
        XCTAssertEqual(model.selection.cameraTarget, .island(.storm))
        XCTAssertGreaterThan(model.selection.cameraRequest, before)
        XCTAssertEqual(voice.spokenSentences, SkyWorldTexts.islandIntro(.storm))
        XCTAssertTrue(model.progress.visited.contains(.storm))
        model.backToSquare()
        XCTAssertEqual(model.screen, .square)
        XCTAssertNil(model.selectedInfo)
        XCTAssertEqual(model.selection.cameraTarget, .overview, "going back cancels the approach")
    }

    func testVoiceOverHearsTheIslandByNameWithWhereTheButtonIs() {
        let model = makeModel()
        model.begin()
        XCTAssertEqual(model.captionAnnouncement, SkyWorldTexts.welcome.joined(separator: " "))
        model.select(.sun)
        let words = model.captionAnnouncement ?? ""
        XCTAssertTrue(words.hasPrefix("\(SkyIsland.sun.name). \(SkyIsland.sun.game.title). "))
        XCTAssertTrue(words.hasSuffix(" Oyna düğmesi aşağıda."))
        model.tapPofuduk()
        XCTAssertFalse(model.captionAnnouncement?.hasSuffix("Oyna düğmesi aşağıda.") ?? true,
                       "only the island's own introduction gets the extra words")
    }

    func testTheIslandListShowsAllFiveWithTheirScoresAndWhichOnesArePlayable() {
        var progress = SkyWorldProgress()
        progress.bestScores["stormEscape.adventure"] = 120
        progress.badges = [.stormMaster]
        let model = makeModel(progress: progress)
        let infos = model.islands
        XCTAssertEqual(infos.map(\.island), SkyIsland.allCases)
        let storm = infos.first { $0.island == .storm }
        XCTAssertEqual(storm?.bestScore, 120)
        XCTAssertEqual(storm?.hasBadge, true)
        XCTAssertEqual(storm?.isPlayable, true)
        XCTAssertEqual(infos.filter(\.isPlayable).count, MiniGameCoordinator.playableGames.count)
        XCTAssertTrue(storm?.spokenSummary.contains("en yüksek puan 120") ?? false)
    }

    func testEveryIslandNowOpensItsGame() {
        for island in SkyIsland.allCases {
            let model = makeModel()
            model.begin()
            model.select(island)
            model.play()
            XCTAssertEqual(model.screen, .playing(island.game))
            XCTAssertNotNil(model.session)
        }
        XCTAssertEqual(MiniGameCoordinator.playableGames, Set(SkyGame.allCases))
    }

    func testAWholeRainbowRescueIsSpokenPlayedAndRewarded() throws {
        let model = makeModel()
        model.begin()
        model.select(.rainbow)
        model.play()
        XCTAssertEqual(model.screen, .playing(.rainbowRescue))
        guard case .rainbow(let game)? = model.session else { return XCTFail("a rescue was made") }
        game.tellStory()
        XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.rainbowStory])
        game.begin()
        XCTAssertTrue(game.isPlaying, "a puzzle has no countdown")
        XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.rainbowStorm, SkyWorldTexts.rainbowPrompt(.order)])
        for stage in RainbowStage.allCases {
            XCTAssertEqual(game.engine.stage, stage)
            game.solveForScreenshot()
            XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.rainbowCorrect, SkyWorldTexts.rainbowFactLine(stage)])
            game.next()
        }
        XCTAssertEqual(game.stage, .finished)
        XCTAssertEqual(game.result?.completed, true)
        XCTAssertTrue(model.progress.badges.contains(.rainbow))
        XCTAssertGreaterThan(model.progress.bestScore(.rainbowRescue), 0)
        XCTAssertEqual(game.mood, .celebrating)
        XCTAssertTrue(model.audio.captionLines.contains(SkyWorldTexts.newBadge(.rainbow)[0]), "he says what was won")
        game.restart()
        XCTAssertEqual(game.stage, .playing)
        XCTAssertNil(game.result)
        XCTAssertEqual(game.engine.stage, .order)
    }

    func testAWholeWaterJourneyIsSpokenPlayedAndRewarded() throws {
        let model = makeModel()
        model.begin()
        model.select(.rainforest)
        model.play()
        XCTAssertEqual(model.screen, .playing(.waterCycle))
        guard case .water(let game)? = model.session else { return XCTFail("a water journey was made") }
        game.begin()
        XCTAssertTrue(game.isPlaying, "a puzzle has no countdown")
        XCTAssertEqual(model.audio.captionLines, [WaterStage.evaporation.question.prompt])
        while game.engine.phase == .question {
            game.choose(game.engine.question.answer)
            while let move = game.engine.openMoves.first { game.perform(move.id) }
            XCTAssertEqual(model.audio.captionLines, [game.engine.stage.explanation])
            game.next()
        }
        XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.waterOrderPrompt])
        for step in WaterStep.allCases { game.place(step) }
        XCTAssertEqual(game.stage, .finished)
        XCTAssertEqual(game.result?.completed, true)
        XCTAssertGreaterThan(game.reward?.starsEarned ?? 0, 0)
        XCTAssertTrue(model.progress.badges.contains(.cloudStar))
        XCTAssertGreaterThan(model.progress.bestScore(.waterCycle), 0)
        game.restart()
        XCTAssertEqual(game.stage, .playing)
        XCTAssertNil(game.result)
        XCTAssertEqual(game.engine.stage, .evaporation)
    }

    func testAPausedJourneyTakesNoAnswer() {
        let model = makeModel()
        model.begin()
        model.select(.rainforest)
        model.play()
        guard case .water(let game)? = model.session else { return XCTFail("a water journey was made") }
        game.begin()
        game.pause()
        game.choose(game.engine.question.answer)
        XCTAssertEqual(game.engine.phase, .question)
        game.resume()
        game.choose(game.engine.question.answer)
        XCTAssertEqual(game.engine.phase, .action)
    }

    /// The realistic voice needs a moment for its first word: the player must not pay for it.
    func testTheQuestionsTimeWaitsForAVoiceThatIsAboutToSpeak() throws {
        var progress = SkyWorldProgress()
        progress.difficulty = .master
        let model = makeModel(progress: progress)
        model.begin()
        model.select(.rainforest)
        model.play()
        guard case .water(let game)? = model.session else { return XCTFail("a water journey was made") }
        voice.dropsUtterances = true   // asked, and nothing is heard yet
        game.begin()
        let limit = try XCTUnwrap(game.engine.timeLeft)
        for _ in 0..<60 { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.engine.timeLeft, limit)
        voice.onEvent?(.started(sentence: 0))
        for _ in 0..<60 { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.engine.timeLeft, limit)
        voice.onEvent?(.voiceUnavailable)
        for _ in 0..<60 { game.step(by: 1.0 / 60) }
        XCTAssertLessThan(try XCTUnwrap(game.engine.timeLeft), limit, "a voice that fell silent does not hold the time")
    }

    func testAQuestionCutOffByAPauseIsAskedAgain() {
        let model = makeModel()
        model.begin()
        model.select(.rainforest)
        model.play()
        guard case .water(let game)? = model.session else { return XCTFail("a water journey was made") }
        game.begin()
        let asked = [game.engine.question.prompt]
        XCTAssertEqual(voice.spokenHistory.last, asked)
        let before = voice.spokenHistory.count
        game.pause()
        game.resume()
        XCTAssertEqual(voice.spokenHistory.count, before + 1)
        XCTAssertEqual(voice.spokenHistory.last, asked)
        game.pause()
        game.resume()
        XCTAssertEqual(voice.spokenHistory.count, before + 1, "once: pausing again must not hold the clock for good")
    }

    func testAWholeSnowWorkshopIsSpokenPlayedAndRewarded() throws {
        let model = makeModel()
        model.begin()
        model.select(.snow)
        model.play()
        XCTAssertEqual(model.screen, .playing(.snowflakeWorkshop))
        guard case .snow(let game)? = model.session else { return XCTFail("a workshop was made") }
        game.begin()
        XCTAssertTrue(game.isPlaying, "a puzzle has no countdown")
        XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.snowPrompt(.missingArm)])
        while game.engine.phase != .finished {
            let puzzle = game.engine.puzzle
            game.solveForScreenshot()
            XCTAssertEqual(game.engine.phase, .explanation, "\(puzzle)")
            XCTAssertEqual(model.audio.captionLines, [SkyWorldTexts.snowCorrect, SkyWorldTexts.snowFactLine(puzzle)])
            game.next()
        }
        XCTAssertEqual(game.stage, .finished)
        XCTAssertEqual(game.result?.completed, true)
        XCTAssertGreaterThan(game.reward?.starsEarned ?? 0, 0)
        XCTAssertTrue(model.progress.badges.contains(.snowCrystal))
        XCTAssertGreaterThan(model.progress.bestScore(.snowflakeWorkshop), 0)
        game.restart()
        XCTAssertEqual(game.stage, .playing)
        XCTAssertNil(game.result)
        XCTAssertEqual(game.engine.puzzle, .missingArm)
    }

    func testAPausedWorkshopTakesNoAnswer() throws {
        let model = makeModel()
        model.begin()
        model.select(.snow)
        model.play()
        guard case .snow(let game)? = model.session else { return XCTFail("a workshop was made") }
        game.begin()
        let right = try XCTUnwrap(game.engine.options.firstIndex(of: game.engine.arm))
        game.pause()
        game.pick(right)
        XCTAssertEqual(game.engine.phase, .puzzle)
        game.resume()
        game.pick(right)
        XCTAssertEqual(game.engine.phase, .explanation)
    }

    func testPlayingTheStarGameMovesOnTheClockAndAFingerSteers() throws {
        let model = makeModel()
        model.begin()
        model.select(.sun)
        model.play()
        XCTAssertEqual(model.screen, .playing(.starCatcher))
        guard case .star(let game)? = model.session else { return XCTFail("a star flight was made") }
        XCTAssertEqual(game.stage, .intro)
        game.drag(dx: 0.5, dy: 0)
        XCTAssertEqual(game.engine.targetX, 0, "nothing steers before the flight")
        game.begin()
        for _ in 0..<(60 * 4) { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.stage, .playing)
        game.drag(dx: 0.5, dy: 0.2)
        game.drag(dx: 0.4, dy: 0.2)
        XCTAssertEqual(game.engine.targetX, 0.4, accuracy: 0.001, "counted from where the finger came down")
        game.endDrag()
        model.pauseForBackground()
        XCTAssertEqual(game.stage, .paused)
        let frozen = game.engine.elapsed
        for _ in 0..<120 { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.engine.elapsed, frozen)
        model.leaveGame()
        XCTAssertEqual(model.screen, .island(.sun))
        XCTAssertNil(model.session)
    }

    func testPlayingTheStormGameAndLeavingItReturnsToTheIslandCard() throws {
        let model = makeModel()
        model.begin()
        model.select(.storm)
        model.play()
        XCTAssertEqual(model.screen, .playing(.stormEscape))
        guard case .storm(let game)? = model.session else { return XCTFail("a storm round was made") }
        XCTAssertEqual(game.stage, .intro)
        game.begin()
        XCTAssertEqual(game.stage, .countdown)
        // Real time passes through the clock: the countdown first, then the round.
        for _ in 0..<(60 * 4) { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.stage, .playing)
        XCTAssertGreaterThan(game.engine.elapsed, 0.2)
        game.pause()
        let frozen = game.engine.elapsed
        for _ in 0..<120 { game.step(by: 1.0 / 60) }
        XCTAssertEqual(game.engine.elapsed, frozen, accuracy: 1e-9, "a pause costs no game time")
        game.resume()
        model.leaveGame()
        XCTAssertEqual(model.screen, .island(.storm))
        XCTAssertNil(model.session)
        XCTAssertEqual(model.audio.captionLines, SkyWorldTexts.afterGame, "he is still on the island's card")
    }

    func testComingBackWelcomesAgainAndKeepsWhatWasDone() {
        let first = makeModel()
        first.begin()
        first.select(.snow)
        let again = makeModel()
        again.begin()
        XCTAssertEqual(again.audio.captionLines, SkyWorldTexts.welcomeBack)
        XCTAssertTrue(again.progress.visited.contains(.snow))
    }

    /// Every game's screen state goes when the player leaves it (nothing piles up over an evening of play).
    func testALeftGameIsLetGo() {
        let model = makeModel()
        model.begin()
        for island in SkyIsland.allCases {
            model.select(island)
            model.play()
            weak var game: AnyObject?
            switch model.session {
            case .star(let it)?: game = it
            case .storm(let it)?: game = it
            case .water(let it)?: game = it
            case .snow(let it)?: game = it
            case .rainbow(let it)?: game = it
            case nil: XCTFail("\(island) made no game")
            }
            XCTAssertNotNil(game)
            model.leaveGame()
            XCTAssertNil(game, "\(island)")
            model.backToSquare()
        }
    }

    func testVoiceOverHearsTheWayAndOneActionThatWayReachesTheGap() {
        let model = makeModel(voiceOver: true)
        model.begin()
        model.select(.storm)
        model.play()
        guard case .storm(let game)? = model.session else { return XCTFail("a storm round was made") }
        XCTAssertTrue(game.guidesByVoice)
        game.begin()
        for _ in 0..<(60 * 4) { game.step(by: 1.0 / 60) }
        XCTAssertGreaterThan(game.guidanceCount, 0)
        XCTAssertFalse(game.guidance.isEmpty)
        if let advice = game.engine.advice, advice.steer != .stay {
            game.nudge(advice.steer == .left ? -1 : 1)
            XCTAssertEqual(game.engine.advice?.steer, .stay)
        }
    }

    func testWordsSaidDuringARoundLeaveTheSky() {
        let model = makeModel()
        model.begin()
        model.select(.storm)
        model.play()
        guard case .storm(let game)? = model.session else { return XCTFail("a storm round was made") }
        game.begin()
        for _ in 0..<(60 * 5) { game.step(by: 1.0 / 60) }
        game.pause()
        for _ in 0..<(60 * 10) { game.step(by: 1.0 / 60) }
        game.resume()
        XCTAssertEqual(model.audio.captionLines, SkyWorldTexts.stormStart, "time on the pause card does not count")
        for _ in 0..<(60 * 3) { game.step(by: 1.0 / 60) }
        // He has not steered, so a bump may have put its own words there since.
        XCTAssertNotEqual(model.audio.captionLines, SkyWorldTexts.stormStart)
    }

    /// Nobody steers: every lost life is put into words, which VoiceOver reads and a muted player sees.
    func testABumpIsPutIntoWords() {
        for island in [SkyIsland.storm, .sun] {
            let model = makeModel()
            model.begin()
            model.select(island)
            model.play()
            var said: [[String]] = []
            func play(_ step: () -> Void) {
                for _ in 0..<(60 * 40) {
                    step()
                    if said.last != model.audio.captionLines { said.append(model.audio.captionLines) }
                }
            }
            switch model.session {
            case .storm(let game)?: game.begin(); play { game.step(by: 1.0 / 60) }
            case .star(let game)?: game.begin(); play { game.step(by: 1.0 / 60) }
            default: XCTFail("\(island) made no flying game")
            }
            let words = island == .storm ? SkyWorldTexts.stormHit : SkyWorldTexts.starHit
            XCTAssertTrue(said.contains(words + [SkyWorldTexts.livesLeft(2)]), "\(island): \(said)")
        }
    }

    /// The cards teach something new on every visit, not the first fact each time.
    func testEveryVisitStartsAtTheNextFactCard() {
        var progress = SkyWorldProgress()
        progress.timesPlayed[SkyGame.stormEscape.rawValue] = 2
        let model = makeModel(progress: progress)
        model.begin()
        model.select(.storm)
        model.play()
        guard case .storm(let game)? = model.session else { return XCTFail("a storm round was made") }
        XCTAssertEqual(game.infoCard, SkyWorldTexts.stormFact(at: 2))
        game.restart()
        XCTAssertEqual(game.infoCard, SkyWorldTexts.stormFact(at: 3))
    }

    func testAWholeEasyStormRoundIsWonAndRewarded() throws {
        var progress = SkyWorldProgress()
        progress.difficulty = .easy
        let model = makeModel(progress: progress)
        model.begin()
        model.select(.storm)
        model.play()
        guard case .storm(let game)? = model.session else { return XCTFail("a storm round was made") }
        game.begin()
        // Steer toward the safe gap of each wave by simply following the engine's own plan (a perfect player).
        var guardSteps = 0
        while game.stage != .finished, guardSteps < 60 * 120 {
            if game.isPlaying, let wave = game.engine.plan.waves.last(where: { $0.time - 1.2 <= game.engine.elapsed }) {
                game.steer(to: wave.safeX)
            }
            game.step(by: 1.0 / 60)
            guardSteps += 1
        }
        XCTAssertEqual(game.stage, .finished, "no lives to lose in Rahat Keşif, so it always ends with the time")
        XCTAssertNotNil(game.result)
        XCTAssertEqual(game.result?.completed, true)
        XCTAssertGreaterThan(game.reward?.starsEarned ?? 0, 0)
        XCTAssertGreaterThan(model.progress.totalStars, 0)
        XCTAssertGreaterThan(model.progress.bestScore(.stormEscape), 0)
        XCTAssertTrue(feedback.sounds.contains(.victory))
        game.restart()
        XCTAssertEqual(game.stage, .countdown)
        XCTAssertNil(game.result)
    }

    func testSettingsAreSavedAndShownBack() {
        let model = makeModel()
        model.selectDifficulty(.master)
        model.update { $0.isSoundOn = false }
        model.update { $0.easyControls = true }
        XCTAssertEqual(store.load().difficulty, .master)
        XCTAssertFalse(store.load().isSoundOn)
        XCTAssertTrue(store.load().easyControls)
        model.begin()
        XCTAssertTrue(voice.spokenSentences.isEmpty, "sound off: nothing is spoken")
        XCTAssertEqual(model.audio.captionLines, SkyWorldTexts.welcome, "but it is all shown as text")
    }

    /// Nothing of the world stays behind once it is closed.
    func testClosingTheWorldLetsItGo() {
        weak var world: SkyWorldViewModel?
        weak var coordinator: SkyWorldCoordinator?
        do {
            let model = makeModel()
            model.begin()
            model.select(.storm)
            model.play()
            model.close()
            world = model
            coordinator = model.coordinator
        }
        XCTAssertNil(world)
        XCTAssertNil(coordinator)
    }

    func testOnlyEarnedAccessoriesCanBeWorn() {
        var progress = SkyWorldProgress()
        progress.unlockedAccessories = [.scarf]
        let model = makeModel(progress: progress)
        model.toggleAccessory(.scarf)
        model.toggleAccessory(.wings)
        XCTAssertEqual(model.progress.equippedAccessories[.neck], .scarf)
        XCTAssertNil(model.progress.equippedAccessories[.back], "wings were never earned")
        model.toggleAccessory(.scarf)
        XCTAssertNil(model.progress.equippedAccessories[.neck])
    }

    func testLeavingFromTheRulesCardAsksNothingAboutPlayingAgain() {
        let model = makeModel()
        model.begin()
        model.select(.storm)
        model.play()
        model.leaveGame()
        XCTAssertEqual(model.screen, .island(.storm))
        XCTAssertEqual(model.audio.captionLines, [])
    }

    func testSwitchingSoundOffStopsHimMidSentence() {
        let model = makeModel()
        model.begin()
        XCTAssertFalse(voice.spokenSentences.isEmpty, "he is greeting")
        model.update { $0.isSoundOn = false }
        XCTAssertTrue(voice.spokenSentences.isEmpty)
        XCTAssertEqual(model.audio.captionLines, SkyWorldTexts.welcome, "the words stay on screen")
    }

    /// With Reduce Motion there is no long flight down from above the clouds.
    func testReduceMotionGoesStraightToTheSquare() async throws {
        let model = makeModel()
        model.systemReducesMotion = true
        XCTAssertTrue(model.reducesMotion)
        model.begin()
        let asked = Date()
        while model.selection.cameraTarget != .overview, Date().timeIntervalSince(asked) < 2 {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(model.selection.cameraTarget, .overview, "without Reduce Motion this takes 2.6 s")
    }

    /// A long evening of play: every game opened and left many times, and nothing stays once the world is closed.
    func testALongEveningOfPlayLeavesNothingBehind() {
        weak var world: SkyWorldViewModel?
        weak var coordinator: SkyWorldCoordinator?
        do {
            let model = makeModel()
            model.begin()
            for _ in 0..<20 {
                for island in SkyIsland.allCases {
                    model.select(island)
                    model.play()
                    model.leaveGame()
                    model.backToSquare()
                }
            }
            model.close()
            world = model
            coordinator = model.coordinator
        }
        XCTAssertNil(world)
        XCTAssertNil(coordinator)
    }

    func testDeletingAllDataErasesTheSkyWorldProgress() async {
        var progress = SkyWorldProgress()
        progress.totalStars = 12
        store.save(progress)
        let container = DependencyContainer(speech: PreviewSpeechService(), skyWorldProgressStore: store,
                                            initialDemoScenario: .sunny)
        await container.deleteAllData()
        XCTAssertNil(store.stored)
    }

    func testClosingTellsTheHomeScreenAndDeletingDataErasesTheProgress() {
        var progress = SkyWorldProgress()
        progress.totalStars = 12
        let model = makeModel(progress: progress)
        model.begin()
        XCTAssertTrue(voice.isKeptReady, "his voice, for as long as the world is open")
        model.close()
        XCTAssertFalse(voice.isKeptReady)
        XCTAssertEqual(closed, 1)
        model.coordinator.progress.erase()   // what "Verilerimi sil" does to the Sky World's store
        XCTAssertEqual(store.load().totalStars, 0)
        XCTAssertNil(store.stored)
    }
}
