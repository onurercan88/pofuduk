import XCTest
@testable import PofudukCore

final class StarCatcherTests: XCTestCase {
    private let step = StarCatcherEngine.tick

    /// A round with exactly what a test puts into it.
    private func engine(_ difficulty: SkyDifficulty = .adventure, hazards: [StarHazard] = [],
                        pickups: [StarPickup] = [], winds: [StarGust] = []) -> StarCatcherEngine {
        StarCatcherEngine(plan: StarCatcherPlan(tuning: .make(difficulty), hazards: hazards, pickups: pickups,
                                                winds: winds, rows: []))
    }

    private func balloon(_ id: Int, at arrival: TimeInterval, x: Double = 0) -> StarHazard {
        StarHazard(id: id, kind: .balloon, arrival: arrival, x: x, swing: 0, period: 4, phase: 0)
    }

    private func pickup(_ id: Int, _ kind: StarPickupKind, at arrival: TimeInterval, x: Double = 0) -> StarPickup {
        StarPickup(id: id, kind: kind, arrival: arrival, x: x)
    }

    // MARK: Plan

    func testPlansAreRepeatableForASeedAndDifferAcrossSeeds() {
        let tuning = StarCatcherTuning.make(.adventure)
        XCTAssertEqual(StarCatcherPlanner.make(tuning: tuning, seed: 5), StarCatcherPlanner.make(tuning: tuning, seed: 5))
        XCTAssertNotEqual(StarCatcherPlanner.make(tuning: tuning, seed: 5), StarCatcherPlanner.make(tuning: tuning, seed: 6))
    }

    func testDifficultyShapesTheFlight() {
        let easy = StarCatcherTuning.make(.easy), adventure = StarCatcherTuning.make(.adventure), master = StarCatcherTuning.make(.master)
        XCTAssertNil(easy.lives)
        XCTAssertEqual(adventure.lives, 3)
        XCTAssertEqual(master.lives, 3)
        XCTAssertLessThan(easy.fallSpeed, adventure.fallSpeed)
        XCTAssertLessThan(adventure.fallSpeed, master.fallSpeed)
        XCTAssertGreaterThan(easy.duration, master.duration, "the time goes with the mode")
        XCTAssertEqual(easy.windChance, 0, "no gusts in Rahat Keşif")
        XCTAssertTrue(easy.assist)
        XCTAssertFalse(adventure.assist)
        XCTAssertTrue(StarCatcherTuning.make(.adventure, easyControls: true).assist, "the player's own easy-control switch")
        for tuning in [easy, adventure, master] { XCTAssertLessThan(tuning.windPush, tuning.playerSpeed * 0.5) }
        let hazards = [easy, adventure, master].map { StarCatcherPlanner.make(tuning: $0, seed: 3).hazards.count }
        XCTAssertLessThan(hazards[0], hazards[2], "the master flight has more to dodge")
    }

    func testPlansHoldEveryKindAndPlentyOfStarsOverManySeeds() {
        var hazards: Set<StarHazardKind> = []
        var pickups: Set<StarPickupKind> = []
        for seed in 1...30 {
            let plan = StarCatcherPlanner.make(tuning: .make(.adventure), seed: UInt64(seed))
            XCTAssertGreaterThan(plan.rows.count, 10)
            XCTAssertGreaterThan(plan.starCount, 30)
            XCTAssertTrue(plan.pickups.allSatisfy { abs($0.x) <= StarCatcherEngine.xLimit })
            hazards.formUnion(plan.hazards.map(\.kind))
            pickups.formUnion(plan.pickups.map(\.kind))
        }
        XCTAssertEqual(hazards, Set(StarHazardKind.allCases))
        XCTAssertEqual(pickups, Set(StarPickupKind.allCases))
    }

    // MARK: Fairness

    /// A player who holds one height, knows only the open gap and reacts late: he turns to the next gap only after
    /// the row before has drifted past him plus the planner's reaction allowance. Even so, nothing may touch him.
    private func lateBotRun(_ difficulty: SkyDifficulty, seed: UInt64, height: Double) -> StarCatcherEngine {
        var engine = StarCatcherEngine(tuning: .make(difficulty), seed: seed)
        let rows = engine.plan.rows
        let tuning = engine.tuning
        let passage = StarCatcherPlanner.passage(tuning)
        // When a row is level with this player.
        let level: (StarRow) -> TimeInterval = { $0.time - (height - StarCatcherEngine.referenceY) / tuning.fallSpeed }
        var next = 0
        var target = 0.0
        while engine.outcome == nil {
            if next < rows.count {
                let start = next == 0 ? StarCatcherPlanner.reaction
                    : level(rows[next - 1]) + passage / 2 + StarCatcherPlanner.reaction
                if engine.elapsed >= start { target = rows[next].safeX }
                if engine.elapsed > level(rows[next]) + passage / 2 { next += 1 }
            }
            engine.steer(toX: target, y: height)
            engine.advance(by: step)
        }
        return engine
    }

    func testALateReactingPlayerIsNeverHitOnAnyDifficultyAtAnyHeight() {
        for difficulty in SkyDifficulty.allCases {
            for height in [0.2, 0.6, 1.1, 1.6] {
                for seed in 1...6 {
                    let engine = lateBotRun(difficulty, seed: UInt64(seed), height: height)
                    XCTAssertEqual(engine.hits, 0, "\(difficulty) height \(height) seed \(seed)")
                    XCTAssertEqual(engine.outcome, .completed, "\(difficulty) height \(height) seed \(seed)")
                }
            }
        }
    }

    func testTheOpenGapIsNeverWithinTheSwingOfAHazard() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 1...20 {
                let plan = StarCatcherPlanner.make(tuning: .make(difficulty), seed: UInt64(seed))
                for hazard in plan.hazards {
                    let row = plan.rows.first { $0.time == hazard.arrival }!
                    XCTAssertGreaterThan(abs(hazard.x - row.safeX) - hazard.swing, hazard.radius + plan.tuning.hitRadius,
                                         "\(difficulty) \(seed)")
                }
            }
        }
    }

    func testGapsNeverLieFartherApartThanPofudukCanFlyInTime() {
        for difficulty in SkyDifficulty.allCases {
            let plan = StarCatcherPlanner.make(tuning: .make(difficulty), seed: 11)
            for (a, b) in zip(plan.rows, plan.rows.dropFirst()) {
                let seconds = b.time - a.time - StarCatcherPlanner.passage(plan.tuning) - StarCatcherPlanner.reaction
                XCTAssertGreaterThan(seconds, 0, "\(difficulty): time left to fly")
                XCTAssertLessThanOrEqual(abs(b.safeX - a.safeX), plan.tuning.playerSpeed * seconds + 1e-9)
            }
            XCTAssertTrue(plan.winds.allSatisfy { abs($0.push) < plan.tuning.playerSpeed })
        }
    }

    /// The trails are worth following: a player who just heads for the next star can reach gold, and one who never
    /// moves cannot.
    func testFollowingTheStarsIsEnoughForGold() {
        for difficulty in SkyDifficulty.allCases {
            var follower = StarCatcherEngine(tuning: .make(difficulty), seed: 4)
            while follower.outcome == nil {
                let next = follower.plan.pickups.first { follower.height(ofArrival: $0.arrival) > follower.playerY - 0.1 }
                follower.steer(toX: next?.x ?? 0, y: StarCatcherEngine.referenceY)
                follower.advance(by: 1.0 / 30)
            }
            XCTAssertEqual(follower.result(difficulty: difficulty)?.tier, .gold, "\(difficulty)")

            var idle = StarCatcherEngine(tuning: .make(difficulty), seed: 4)
            idle.advance(by: 70)
            XCTAssertLessThan(idle.result(difficulty: difficulty)?.tier ?? .none, .silver, "\(difficulty)")
        }
    }

    // MARK: Lives and easy mode

    func testRahatKesifCannotBeLostEvenStandingStill() {
        for seed in 1...6 {
            var engine = StarCatcherEngine(tuning: .make(.easy), seed: UInt64(seed))
            engine.advance(by: 61)
            XCTAssertEqual(engine.outcome, .completed)
            XCTAssertNil(engine.lives)
        }
    }

    func testAHitCostsOneLifeAndTheGraceTimeSwallowsTheNext() {
        var game = engine(hazards: [balloon(1, at: 1), balloon(2, at: 1.5)])
        game.advance(by: 3)
        XCTAssertEqual(game.lives, 2)
        XCTAssertEqual(game.hits, 1)
        XCTAssertEqual(game.drainEvents(), [.hit(livesLeft: 2)])
    }

    func testThreeHitsEndTheFlightWithoutCompletingIt() {
        var game = engine(hazards: [balloon(1, at: 1), balloon(2, at: 4), balloon(3, at: 7)])
        game.advance(by: 10)
        XCTAssertEqual(game.outcome, .outOfLives)
        XCTAssertEqual(game.lives, 0)
        let result = game.result(difficulty: .adventure)!
        XCTAssertFalse(result.completed)
        XCTAssertEqual(result.tier, .none)
        let frozen = game.elapsed
        game.advance(by: 5)
        XCTAssertEqual(game.elapsed, frozen, "nothing moves after the end")
    }

    func testEasyControlsShrinkTheHitAreaAndReachFurtherForStars() {
        let normal = StarCatcherTuning.make(.adventure), easy = StarCatcherTuning.make(.adventure, easyControls: true)
        XCTAssertLessThan(easy.hitRadius, normal.hitRadius)
        XCTAssertGreaterThan(easy.pickupReach, normal.pickupReach)
    }

    // MARK: Collecting

    func testStarsSunsAndTheRainbowAddUp() {
        var game = engine(pickups: [pickup(1, .star, at: 1), pickup(2, .sun, at: 2), pickup(3, .rainbow, at: 3),
                                    pickup(4, .star, at: 4), pickup(5, .star, at: 11)])
        game.advance(by: 3.5)
        XCTAssertTrue(game.isRainbowTime)
        game.advance(by: 9)
        XCTAssertFalse(game.isRainbowTime, "the rainbow fades")
        XCTAssertEqual(game.stars, 3)
        XCTAssertEqual(game.suns, 1)
        XCTAssertEqual(game.score, 10 + 25 + 20 + 20 + 10, "only the star under the rainbow counts double")
        XCTAssertEqual(game.drainEvents(), [.starCollected, .sunCollected, .rainbowStarted, .starCollected, .starCollected])
    }

    func testAStarFarFromPofudukIsLeftBehind() {
        var game = engine(pickups: [pickup(1, .star, at: 1, x: 0.7)])
        game.advance(by: 4)
        XCTAssertEqual(game.stars, 0)
    }

    func testFlyingUpReachesAStarSooner() {
        var game = engine(pickups: [pickup(1, .star, at: 3)])
        game.steer(toX: 0, y: StarCatcherEngine.yRange.upperBound)
        game.advance(by: 1.9)   // it would reach the starting height only at 3 s
        XCTAssertEqual(game.stars, 1)
    }

    // MARK: Steering and time

    func testSteeringIsLimitedBySpeedAndStaysInTheSky() {
        var game = engine()
        game.steer(toX: 9, y: 9)
        XCTAssertEqual(game.targetX, StarCatcherEngine.xLimit)
        XCTAssertEqual(game.targetY, StarCatcherEngine.yRange.upperBound)
        game.advance(by: 0.1)
        XCTAssertEqual(game.playerX, game.tuning.playerSpeed * 0.1, accuracy: 1e-6)
        game.advance(by: 2)
        XCTAssertEqual(game.playerX, StarCatcherEngine.xLimit, accuracy: 1e-6)
        game.nudge(dx: -1, dy: -1)
        XCTAssertEqual(game.targetX, StarCatcherEngine.xLimit - 0.45, accuracy: 1e-9)
        XCTAssertEqual(game.targetY, StarCatcherEngine.yRange.upperBound - 0.45, accuracy: 1e-9)
    }

    func testAGustSlowsTheFlightAgainstItButNeverStopsIt() {
        var game = engine(winds: [StarGust(id: 1, start: 0, end: 5, push: -0.6)])
        game.steer(toX: 0.6, y: 0.6)
        game.advance(by: 0.2)
        XCTAssertGreaterThan(game.playerX, 0)
        XCTAssertLessThan(game.playerX, game.tuning.playerSpeed * 0.2)
        game.advance(by: 2)
        XCTAssertEqual(game.playerX, 0.6 - StarCatcherEngine.windLean, accuracy: 0.02, "carried a little while it blows")
        game.advance(by: 4)
        XCTAssertEqual(game.playerX, 0.6, accuracy: 0.02, "and there once it has passed")
    }

    func testAGustCarriesAPofudukWhoIsNotSteering() {
        var game = engine(winds: [StarGust(id: 1, start: 1, end: 2, push: 0.6)])
        game.advance(by: 1.9)
        XCTAssertEqual(game.playerX, StarCatcherEngine.windLean, accuracy: 0.02)
        XCTAssertEqual(game.targetX, 0, "the place he is heading for does not move")
        XCTAssertEqual(game.dragStartX, game.targetX, "a touch in the gust does not move it")
        game.advance(by: 1)
        XCTAssertEqual(game.playerX, 0, accuracy: 0.01)
    }

    func testATouchAgainstTheEdgeInAGustDoesNotMoveWhereHeIsHeading() {
        var game = engine(winds: [StarGust(id: 1, start: 1, end: 4, push: 0.6)])
        game.steer(toX: StarCatcherEngine.xLimit, y: 0.6)
        game.advance(by: 2)
        XCTAssertEqual(game.playerX, StarCatcherEngine.xLimit, accuracy: 0.01)
        XCTAssertEqual(game.dragStartX, StarCatcherEngine.xLimit)
    }

    func testOnALongerWayADragCountsFromWhereHeIs() {
        var game = engine()
        game.steer(toX: 0.7, y: 0.6)
        game.advance(by: 0.1)
        XCTAssertEqual(game.dragStartX, game.playerX)
        XCTAssertLessThan(game.playerX, 0.6)
    }

    func testAGustDoesNotPushHimAsideWhileAnObstacleIsLevelWithHim() {
        var game = engine(hazards: [balloon(1, at: 3, x: 0.6)],
                          winds: [StarGust(id: 2, start: 2.6, end: 5, push: 0.6)])
        game.advance(by: 3)
        XCTAssertEqual(game.windOffset, 0)
        XCTAssertEqual(game.playerX, 0, accuracy: 0.01)
        game.advance(by: 1.2)
        XCTAssertEqual(game.playerX, StarCatcherEngine.windLean, accuracy: 0.02, "in the clear again it carries him")
    }

    /// The arrows and VoiceOver: steer only when the guide says to move ("Burada kal" means leaving him alone).
    func testSteeringOnceIntoEachGapIsStillEnoughWhileTheWindBlows() {
        for difficulty in SkyDifficulty.allCases {
            for height in [0.2, 0.6, 1.1, 1.6] {
                for seed in 1...25 {
                    var game = StarCatcherEngine(tuning: .make(difficulty), seed: UInt64(seed))
                    var row = -1
                    while game.outcome == nil {
                        if let advice = game.advice, advice.row != row {
                            row = advice.row
                            game.steer(toX: advice.steer == .stay ? game.targetX : advice.gapX, y: height)
                        }
                        game.advance(by: 1.0 / 60)
                    }
                    XCTAssertEqual(game.hits, 0, "\(difficulty) height \(height) seed \(seed)")
                }
            }
        }
    }

    func testTimeMovesOnlyThroughAdvanceAndStopsAtTheEnd() {
        var game = engine()
        XCTAssertNil(game.result(difficulty: .adventure))
        XCTAssertEqual(game.secondsLeft, 50)
        game.advance(by: 0)
        XCTAssertEqual(game.elapsed, 0)
        game.advance(by: 80)
        XCTAssertEqual(game.outcome, .completed)
        XCTAssertEqual(game.elapsed, 50, accuracy: 0.02)
        XCTAssertEqual(game.secondsLeft, 0)
    }

    func testWordsStayLongEnoughToRead() {
        XCTAssertEqual(SkyWorldTexts.captionSeconds(for: ["Kalkanım seni korudu!"]), 4)
        XCTAssertGreaterThan(SkyWorldTexts.captionSeconds(for: SkyWorldTexts.stormStart), 6)
        XCTAssertLessThan(SkyWorldTexts.captionSeconds(for: SkyWorldTexts.stormStart), 8)
    }

    // MARK: Result

    func testTheTierFollowsTheShareOfStarsCollected() {
        let stars = (1...10).map { pickup($0, .star, at: Double($0)) }
        var all = engine(pickups: stars)
        all.advance(by: 60)
        XCTAssertEqual(all.result(difficulty: .adventure)?.tier, .gold)
        XCTAssertEqual(all.score, 100 + 50, "a flight without a bump earns the bonus")
        XCTAssertEqual(all.result(difficulty: .adventure)?.metrics.starsCollected, 10)

        var none = engine(pickups: stars.map { pickup($0.id, .star, at: $0.arrival, x: 0.8) })
        none.advance(by: 60)
        XCTAssertEqual(none.result(difficulty: .adventure)?.tier, .bronze, "finishing the flight is enough for the badge")
        XCTAssertEqual(none.result(difficulty: .adventure)?.completed, true)

        var half = engine(pickups: stars.map { pickup($0.id, .star, at: $0.arrival, x: $0.id <= 5 ? 0 : 0.8) })
        half.advance(by: 60)
        XCTAssertEqual(half.result(difficulty: .adventure)?.tier, .silver)
    }

    func testTheFlightFeedsTheDailyStarTaskAndEarnsTheSunBadge() {
        var game = engine(pickups: (1...5).map { pickup($0, .star, at: Double($0)) })
        game.advance(by: 60)
        var progress = SkyWorldProgress()
        let outcome = SkyRewardEngine.apply(game.result(difficulty: .adventure)!, to: &progress, day: "d")
        XCTAssertTrue(outcome.completedTasks.contains(.collectStars))
        XCTAssertEqual(outcome.newBadges, [.sun])
        XCTAssertTrue(outcome.newAccessories.contains(.sunglasses))
    }
}
