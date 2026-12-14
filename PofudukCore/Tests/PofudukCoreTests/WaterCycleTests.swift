import XCTest
@testable import PofudukCore

final class WaterCycleTests: XCTestCase {
    private func engine(_ difficulty: SkyDifficulty = .adventure, seed: UInt64 = 1) -> WaterCycleEngine {
        WaterCycleEngine(tuning: .make(difficulty), seed: seed)
    }

    private func wrongOption(_ engine: WaterCycleEngine) -> String {
        engine.options.first { !engine.isAnswer($0) && !engine.ruledOut.contains($0.id) }!.id
    }

    private func carryAll(_ engine: inout WaterCycleEngine) {
        while let move = engine.openMoves.first { engine.perform(move.id) }
    }

    /// Answers, carries and goes on up to (not including) the ordering.
    private func playStages(_ engine: inout WaterCycleEngine) {
        while engine.phase == .question {
            engine.choose(engine.question.answer.id)
            carryAll(&engine)
            engine.next()
        }
    }

    // MARK: The journey

    func testTheStepsAreInTheOrderOfTheCycle() {
        XCTAssertEqual(WaterStage.allCases, [.evaporation, .rising, .condensation, .cloud, .rain, .ground])
        XCTAssertEqual(WaterStep.allCases.map(\.title), ["Buharlaşma", "Yoğuşma", "Yağış", "Toplanma"])
    }

    func testAPerfectJourneyIsCompletedWithGold() {
        var e = engine()
        for stage in WaterStage.allCases {
            XCTAssertEqual(e.stage, stage)
            XCTAssertEqual(e.phase, .question)
            XCTAssertTrue(e.choose(stage.question.answer.id))
            XCTAssertEqual(e.phase, .action)
            carryAll(&e)
            XCTAssertEqual(e.phase, .explanation)
            e.next()
        }
        XCTAssertEqual(e.phase, .ordering)
        XCTAssertNil(e.result(difficulty: .adventure))
        for step in WaterStep.allCases { XCTAssertTrue(e.place(step)) }
        XCTAssertEqual(e.outcome, .completed)
        XCTAssertEqual(e.stepsDone, WaterCycleEngine.stepCount)
        XCTAssertEqual(e.firstTries, 6)
        let moves = WaterStage.allCases.reduce(0) { $0 + $1.action.required }
        XCTAssertEqual(e.score, 6 * 100 + moves * 10 + 4 * 25 + 100)
        let result = e.result(difficulty: .adventure)
        XCTAssertEqual(result?.game, .waterCycle)
        XCTAssertEqual(result?.tier, .gold)
        XCTAssertEqual(result?.completed, true)
        XCTAssertEqual(result?.metrics.puzzlesSolved, 1)
        XCTAssertTrue(SkyDailyTask.waterCycle.isMet(by: result!))
    }

    func testFinishingTheJourneyEarnsTheCloudStarBadge() {
        var e = engine()
        playStages(&e)
        WaterStep.allCases.forEach { e.place($0) }
        var progress = SkyWorldProgress()
        let outcome = SkyRewardEngine.apply(e.result(difficulty: .adventure)!, to: &progress, day: "2026-12-12")
        XCTAssertEqual(outcome.newBadges, [.cloudStar])
        XCTAssertTrue(outcome.newAccessories.contains(.rainCoat))
    }

    // MARK: Questions

    func testEveryQuestionHasOneRightAnswerAndThreeDifferentWrongOnes() {
        for stage in WaterStage.allCases {
            let question = stage.question
            let all = [question.answer] + question.distractors
            XCTAssertEqual(all.count, 4, stage.title)
            XCTAssertEqual(Set(all.map(\.id)).count, 4, stage.title)
            XCTAssertEqual(Set(all.map(\.text)).count, 4, stage.title)
            XCTAssertTrue(question.prompt.hasSuffix("?"), stage.title)
        }
    }

    func testTheModeDecidesHowManyOptionsAndTheAnswerIsAlwaysAmongThem() {
        for (difficulty, count) in [(SkyDifficulty.easy, 3), (.adventure, 3), (.master, 4)] {
            for seed: UInt64 in 1...8 {
                let e = engine(difficulty, seed: seed)
                XCTAssertEqual(e.options.count, count)
                XCTAssertEqual(e.options.filter { e.isAnswer($0) }.count, 1)
            }
        }
    }

    func testTheSameSeedShufflesTheSameWayAndOtherSeedsDoNot() {
        XCTAssertEqual(engine(seed: 7).options, engine(seed: 7).options)
        XCTAssertGreaterThan(Set((1...20).map { engine(seed: $0).options.map(\.id) }).count, 1)
    }

    func testAWrongAnswerGivesAHintRulesItOutAndCostsALife() {
        var e = engine()
        let wrong = wrongOption(e)
        XCTAssertFalse(e.choose(wrong))
        XCTAssertEqual(e.phase, .question)
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hint, WaterStage.evaporation.question.hint)
        XCTAssertTrue(e.ruledOut.contains(wrong))
        XCTAssertTrue(e.drainEvents().contains(.miss(livesLeft: 2)))
        XCTAssertFalse(e.choose(wrong), "a ruled out option does nothing")
        XCTAssertEqual(e.lives, 2)
        XCTAssertTrue(e.choose(e.question.answer.id))
        XCTAssertEqual(e.score, WaterCycleEngine.laterTryPoints)
        XCTAssertEqual(e.firstTries, 0)
        XCTAssertNil(e.hint)
    }

    func testAnUnknownOptionDoesNothing() {
        var e = engine()
        XCTAssertFalse(e.choose("nonsense"))
        XCTAssertEqual(e.mistakes, 0)
    }

    func testInRahatKesifNothingCanBeLost() {
        var e = engine(.easy)
        e.choose(wrongOption(e))
        e.choose(wrongOption(e))
        XCTAssertNil(e.lives)
        XCTAssertNil(e.outcome)
        XCTAssertEqual(e.options.count - e.ruledOut.count, 1, "only the right one is left")
        XCTAssertNil(e.timeLeft)
    }

    func testThreeMissesEndAMacerasJourney() {
        var e = engine()
        e.choose(wrongOption(e))
        e.choose(wrongOption(e))
        e.choose(e.question.answer.id)
        carryAll(&e)
        e.next()
        e.choose(wrongOption(e))
        XCTAssertEqual(e.outcome, .outOfLives)
        XCTAssertEqual(e.phase, .finished)
        XCTAssertFalse(e.choose(e.question.answer.id))
        let result = e.result(difficulty: .adventure)
        XCTAssertEqual(result?.completed, false)
        XCTAssertEqual(result?.tier, SkyTier.none)
        XCTAssertFalse(SkyDailyTask.waterCycle.isMet(by: result!))
    }

    func testMistakesLowerTheTier() {
        for (misses, tier) in [(1, SkyTier.gold), (2, .silver), (3, .silver), (4, .bronze)] {
            var e = engine(.easy)
            var left = misses
            while e.phase == .question {
                for _ in 0..<min(left, 2) {
                    e.choose(wrongOption(e))
                    left -= 1
                }
                e.choose(e.question.answer.id)
                carryAll(&e)
                e.next()
            }
            WaterStep.allCases.forEach { e.place($0) }
            XCTAssertEqual(e.result(difficulty: .easy)?.tier, tier, "\(misses) misses")
        }
    }

    // MARK: Time (Usta)

    func testOnlyUstaHasAClockAndEasyControlsOrAScreenReaderRemoveIt() {
        XCTAssertNil(WaterCycleTuning.make(.easy).timeLimit)
        XCTAssertNil(WaterCycleTuning.make(.adventure).timeLimit)
        XCTAssertEqual(WaterCycleTuning.make(.master).timeLimit, 20)
        XCTAssertNil(WaterCycleTuning.make(.master, easyControls: true).timeLimit)
        XCTAssertNil(WaterCycleTuning.make(.master, timed: false).timeLimit)
        XCTAssertGreaterThan(WaterCycleTuning.make(.adventure, easyControls: true).dropRadius,
                             WaterCycleTuning.make(.adventure).dropRadius)
    }

    func testRunningOutOfTimeIsAMissAndTheTimeStartsAgain() {
        var e = engine(.master)
        e.tick(by: 19)
        XCTAssertEqual(e.timeLeft!, 1, accuracy: 1e-9)
        XCTAssertEqual(e.mistakes, 0)
        e.tick(by: 2)
        XCTAssertEqual(e.mistakes, 1)
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hint, SkyWorldTexts.waterTimeUp)
        XCTAssertEqual(e.timeLeft, 20)
        e.choose(e.question.answer.id)
        XCTAssertEqual(e.score, WaterCycleEngine.laterTryPoints, "not the first try any more")
    }

    func testTheClockStandsStillWhileThePiecesAreCarried() {
        var e = engine(.master)
        e.choose(e.question.answer.id)
        XCTAssertNil(e.timeLeft)
        e.tick(by: 100)
        XCTAssertEqual(e.mistakes, 0)
    }

    func testUstaGivesNoHint() {
        var e = engine(.master)
        e.choose(wrongOption(e))
        XCTAssertEqual(e.hint, SkyWorldTexts.waterThinkAgain)
    }

    // MARK: Pieces

    func testTheClimbGoesOneBubbleAfterTheOther() {
        var e = engine()
        e.choose(e.question.answer.id)
        carryAll(&e)
        e.next()
        e.choose(e.question.answer.id)
        XCTAssertEqual(e.openMoves.map(\.id), [0])
        XCTAssertFalse(e.perform(2))
        XCTAssertTrue(e.perform(0))
        XCTAssertEqual(e.openMoves.map(\.id), [1])
        XCTAssertFalse(e.perform(0))
    }

    func testOnePlaceIsEnoughAtTheEnd() {
        var e = engine()
        while e.stage != .ground {
            e.choose(e.question.answer.id)
            carryAll(&e)
            e.next()
        }
        e.choose(e.question.answer.id)
        XCTAssertEqual(e.openMoves.count, 3, "river, lake or soil")
        XCTAssertTrue(e.perform(2))
        XCTAssertEqual(e.phase, .explanation)
        XCTAssertTrue(e.openMoves.isEmpty)
    }

    func testNothingCanBeCarriedBeforeTheAnswer() {
        var e = engine()
        XCTAssertTrue(e.openMoves.isEmpty)
        XCTAssertFalse(e.perform(0))
    }

    func testAPieceCountsOnlyWhenLetGoNearItsPlace() {
        var e = engine()
        e.choose(e.question.answer.id)
        let move = e.openMoves[1]
        XCTAssertEqual(e.landing(of: move.id, at: move.to, width: 375, height: 260), move.id)
        XCTAssertEqual(e.landing(of: move.id, at: WaterSpot(move.to.x + 0.15, move.to.y), width: 375, height: 260), move.id)
        XCTAssertNil(e.landing(of: move.id, at: WaterSpot(move.to.x + 0.17, move.to.y), width: 375, height: 260))
        XCTAssertNil(e.landing(of: move.id, at: move.from, width: 375, height: 260))
        XCTAssertNil(e.landing(of: 9, at: move.to, width: 375, height: 260))
    }

    func testTheLastDropGoesToWhicheverPlaceItIsLetGoAt() {
        var e = engine()
        while e.stage != .ground {
            e.choose(e.question.answer.id)
            carryAll(&e)
            e.next()
        }
        e.choose(e.question.answer.id)
        let lake = e.openMoves[1]
        XCTAssertEqual(e.landing(of: 0, at: lake.to, width: 375, height: 260), lake.id)
        XCTAssertNil(e.landing(of: 0, at: lake.from, width: 375, height: 260))
    }

    /// Every piece and place is inside the scene, clear of Pofuduk's corner, far enough apart to tap, and far enough
    /// from its destination that it has to be carried (on a small phone's scene).
    func testTheScenesCanBePlayedWithAFinger() {
        let width = 375.0, height = 260.0
        func distance(_ a: WaterSpot, _ b: WaterSpot) -> Double {
            hypot((a.x - b.x) * width, (a.y - b.y) * height)
        }
        let reach = WaterCycleTuning.make(.easy, easyControls: true).dropRadius * width
        for stage in WaterStage.allCases {
            let moves = stage.action.moves
            for move in moves {
                for spot in [move.from, move.to] {
                    XCTAssertTrue((0.1...0.9).contains(spot.x) && (0.1...0.86).contains(spot.y), "\(stage) \(spot)")
                    XCTAssertFalse(spot.x < 0.25 && spot.y > 0.72, "Pofuduk's corner: \(stage) \(spot)")
                }
                XCTAssertGreaterThan(distance(move.from, move.to), reach, "\(stage) move \(move.id)")
            }
            let spots = stage.action.isOrdered ? moves.map(\.to) : (stage == .ground ? moves.map(\.to) : moves.map(\.from))
            for (i, a) in spots.enumerated() {
                for b in spots.dropFirst(i + 1) { XCTAssertGreaterThan(distance(a, b), 60, "\(stage)") }
            }
        }
    }

    // MARK: Ordering

    func testTheCardsAreShuffledAndAWrongOneIsAMiss() {
        for seed: UInt64 in 1...40 {
            var e = engine(seed: seed)
            playStages(&e)
            XCTAssertNotEqual(e.orderCards, WaterStep.allCases)
            XCTAssertEqual(Set(e.orderCards), Set(WaterStep.allCases))
        }
        var e = engine()
        playStages(&e)
        XCTAssertFalse(e.place(.precipitation))
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hint, SkyWorldTexts.waterOrderHint)
        XCTAssertEqual(e.wrongCards, [.precipitation])
        XCTAssertFalse(e.place(.precipitation))
        XCTAssertEqual(e.lives, 2, "the same wrong card again costs nothing")
        XCTAssertTrue(e.place(.evaporation))
        XCTAssertNil(e.hint)
        XCTAssertTrue(e.wrongCards.isEmpty, "every card is open again for the next place")
        XCTAssertFalse(e.place(.evaporation), "already in place")
        XCTAssertEqual(e.lives, 2)
    }

    // MARK: Texts and clock

    func testThePuzzleBeginsWithoutACountdown() {
        var clock = SkyRoundClock()
        clock.startWithoutCountdown()
        XCTAssertEqual(clock.stage, .playing)
        clock.pause()
        XCTAssertEqual(clock.tick(by: 1), 0)
        clock.resume()
        XCTAssertEqual(clock.tick(by: 1), 1)
    }

    func testEveryStepIsShownAndSpoken() {
        for stage in WaterStage.allCases {
            XCTAssertTrue(SkyWorldTexts.allSpoken.contains(stage.question.prompt))
            XCTAssertTrue(SkyWorldTexts.allSpoken.contains(stage.explanation))
        }
        XCTAssertFalse(SkyWorldTexts.waterResult(completed: false, tier: .none).isEmpty)
        XCTAssertEqual(SkyWorldTexts.waterFact(at: 7), SkyWorldTexts.waterInfoCards[2])
    }
}
