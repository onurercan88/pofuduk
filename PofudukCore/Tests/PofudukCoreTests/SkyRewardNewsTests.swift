import XCTest
@testable import PofudukCore

/// What Pofuduk says about new rewards, the record the cards show and Usta's score goals.
final class SkyRewardNewsTests: XCTestCase {
    private func result(_ game: SkyGame, score: Int, difficulty: SkyDifficulty = .adventure) -> SkyGameResult {
        SkyGameResult(game: game, difficulty: difficulty, score: score, completed: true, tier: .gold)
    }

    func testNewThingsAreSaidAndNothingIsSaidWithoutThem() {
        var progress = SkyWorldProgress()
        let first = result(.starCatcher, score: 100)
        let outcome = SkyRewardEngine.apply(first, to: &progress, day: "d")
        let lines = SkyWorldTexts.rewardNews(outcome, for: first)
        XCTAssertTrue(lines.contains(SkyWorldTexts.newBadge(.sun)[0]))
        XCTAssertTrue(lines.contains(SkyWorldTexts.newAccessory(.sunglasses)[0]))
        let again = SkyRewardEngine.apply(result(.starCatcher, score: 50), to: &progress, day: "d")
        XCTAssertFalse(again.leveledUp)
        XCTAssertTrue(SkyWorldTexts.rewardNews(again, for: result(.starCatcher, score: 50)).isEmpty)
    }

    func testSeveralAccessoriesShareOneWardrobeSentenceAndALevelIsNamed() {
        var outcome = SkyRewardOutcome()
        outcome.newAccessories = [.sunglasses, .beanie]
        outcome.levelBefore = 1
        outcome.levelAfter = 2
        XCTAssertEqual(SkyWorldTexts.rewardNews(outcome, for: result(.starCatcher, score: 1)),
                       [SkyWorldTexts.newAccessory(.sunglasses)[0], SkyWorldTexts.newAccessory(.beanie)[0],
                        SkyWorldTexts.newAccessory(.beanie)[1]] + SkyWorldTexts.levelUp(2))
    }

    func testANewBestMeansTheRecordTheCardsShow() {
        var progress = SkyWorldProgress()
        SkyRewardEngine.apply(result(.stormEscape, score: 500, difficulty: .master), to: &progress, day: "d")
        let easier = SkyRewardEngine.apply(result(.stormEscape, score: 100, difficulty: .easy), to: &progress, day: "d")
        XCTAssertFalse(easier.isNewBest, "500 is still the record on the island card")
        XCTAssertEqual(progress.bestScore(.stormEscape, .easy), 100, "kept for its own difficulty too")
        let better = SkyRewardEngine.apply(result(.stormEscape, score: 510, difficulty: .easy), to: &progress, day: "d")
        XCTAssertTrue(better.isNewBest)
    }

    func testTheFlatPofudukDoesNotWearTwiceWhatHisWeatherLookShows() {
        let all = SkyAccessory.allCases
        func drawn(_ theme: WeatherTheme) -> Set<SkyAccessory> {
            Set(SkyOutfit.drawn(all, on: CharacterAppearance(mood: .happy, theme: theme)))
        }
        XCTAssertEqual(drawn(.cloudy), Set(all))
        XCTAssertEqual(drawn(.sunny), Set(all).subtracting([.sunglasses]))
        XCTAssertEqual(drawn(.snowy), Set(all).subtracting([.scarf]))
        XCTAssertEqual(drawn(.rainy), Set(all).subtracting([.umbrella]))
        XCTAssertEqual(drawn(.stormy), Set(all).subtracting([.umbrella, .beanie, .rainbowHat]))
    }

    func testOnlyUstaHasAScoreGoal() {
        for game in SkyGame.allCases {
            XCTAssertNil(SkyScoreGoal.goal(for: game, difficulty: .easy))
            XCTAssertNil(SkyScoreGoal.goal(for: game, difficulty: .adventure))
            let goal = SkyScoreGoal.master(game)
            XCTAssertGreaterThan(goal, 0)
            XCTAssertTrue(SkyScoreGoal.isReached(by: result(game, score: goal, difficulty: .master)))
            XCTAssertFalse(SkyScoreGoal.isReached(by: result(game, score: goal - 1, difficulty: .master)))
            XCTAssertFalse(SkyScoreGoal.isReached(by: result(game, score: goal + 1000)))
            let lines = SkyWorldTexts.rewardNews(SkyRewardOutcome(), for: result(game, score: goal, difficulty: .master))
            XCTAssertEqual(lines, [SkyWorldTexts.goalReachedLine])
        }
    }

    func testThePuzzleGoalsAllowOneSecondTryButNotTwo() {
        for game in [SkyGame.waterCycle, .snowflakeWorkshop, .rainbowRescue] {
            let perfect = SkyScoreGoal.bestPuzzleScore(game)
            let oneSecondTry = perfect - SnowflakeEngine.flawlessBonus - (SnowflakeEngine.firstTryPoints - SnowflakeEngine.laterTryPoints)
            XCTAssertEqual(SkyScoreGoal.master(game), oneSecondTry)
            XCTAssertGreaterThan(SkyScoreGoal.master(game), oneSecondTry - SnowflakeEngine.laterTryPoints)
        }
    }

    func testTheArcadeGoalsCanBeReachedInAnUstaRound() {
        var starShort = 0
        var stormShort = 0
        for seed in 1...300 {
            let stars = StarCatcherPlanner.make(tuning: .make(.master), seed: UInt64(seed))
            let starBest = 50 + stars.pickups.reduce(0) { $0 + ($1.kind == .star ? 10 : ($1.kind == .sun ? 25 : 20)) }
            if starBest < SkyScoreGoal.master(.starCatcher) { starShort += 1 }
            let tuning = StormEscapeTuning.make(.master)
            let storm = StormEscapePlanner.make(tuning: tuning, seed: UInt64(seed))
            let stormBest = 50 + Int(tuning.duration) * 2
                + storm.pickups.reduce(0) { $0 + ($1.kind == .star ? 10 : ($1.kind == .sun ? 25 : 0)) }
            if stormBest < SkyScoreGoal.master(.stormEscape) { stormShort += 1 }
        }
        XCTAssertEqual(starShort, 0)
        XCTAssertLessThanOrEqual(stormShort, 3, "almost every round offers enough")
    }
}
