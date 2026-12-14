import XCTest
@testable import PofudukCore

final class StormEscapeTests: XCTestCase {
    private let step = StormEscapeEngine.tick

    // MARK: Plan

    func testPlansAreRepeatableForASeedAndDifferAcrossSeeds() {
        let tuning = StormEscapeTuning.make(.adventure)
        XCTAssertEqual(StormEscapePlanner.make(tuning: tuning, seed: 5), StormEscapePlanner.make(tuning: tuning, seed: 5))
        XCTAssertNotEqual(StormEscapePlanner.make(tuning: tuning, seed: 5), StormEscapePlanner.make(tuning: tuning, seed: 6))
    }

    func testDifficultyShapesTheRound() {
        let easy = StormEscapeTuning.make(.easy), adventure = StormEscapeTuning.make(.adventure), master = StormEscapeTuning.make(.master)
        XCTAssertNil(easy.lives)
        XCTAssertEqual(adventure.lives, 3)
        XCTAssertEqual(master.lives, 3)
        XCTAssertGreaterThan(easy.approachTime, adventure.approachTime)
        XCTAssertGreaterThan(adventure.approachTime, master.approachTime)
        XCTAssertGreaterThan(easy.lightningWarning, master.lightningWarning)
        XCTAssertEqual(easy.windChance, 0, "no gusts in Rahat Keşif")
        XCTAssertTrue(easy.assist)
        XCTAssertTrue(StormEscapeTuning.make(.adventure, easyControls: true).assist, "the player's own easy-control switch")
        XCTAssertFalse(adventure.assist)
        for tuning in [easy, adventure, master] { XCTAssertLessThan(tuning.windPush, tuning.playerSpeed * 0.5) }
        let planCounts = [easy, adventure, master].map { StormEscapePlanner.make(tuning: $0, seed: 3).hazards.count }
        XCTAssertLessThan(planCounts[0], planCounts[2], "the master round has more to dodge")
    }

    func testEveryPlanHasObjectsOfEveryKindOverManySeeds() {
        var kinds: Set<StormHazardKind> = []
        var pickups: Set<StormPickupKind> = []
        for seed in 1...30 {
            let plan = StormEscapePlanner.make(tuning: .make(.adventure), seed: UInt64(seed))
            XCTAssertFalse(plan.waves.isEmpty)
            kinds.formUnion(plan.hazards.map(\.kind))
            pickups.formUnion(plan.pickups.map(\.kind))
        }
        XCTAssertEqual(kinds, [.lightning, .hail, .stormCloud])
        XCTAssertEqual(pickups, [.star, .sun, .shield, .energy])
    }

    func testTheValleyGetsBusierAsHeFliesOn() {
        for difficulty in SkyDifficulty.allCases {
            var early = 0, late = 0
            for seed in 1...30 {
                let plan = StormEscapePlanner.make(tuning: .make(difficulty), seed: UInt64(seed))
                let third = plan.tuning.duration / 3
                early += plan.hazards.filter { $0.arrival < third }.count
                late += plan.hazards.filter { $0.arrival >= 2 * third }.count
                XCTAssertTrue(plan.winds.allSatisfy { $0.start > plan.tuning.firstWave }, "\(difficulty) \(seed)")
            }
            XCTAssertGreaterThan(Double(late), Double(early) * 1.2, "\(difficulty)")
        }
    }

    // MARK: Fairness

    /// A player who knows nothing in advance beyond the open gap, and reacts late: only after the previous row has
    /// passed plus the planner's reaction allowance. Even so, nothing may touch him.
    private func lateBotRun(_ difficulty: SkyDifficulty, seed: UInt64) -> StormEscapeEngine {
        var engine = StormEscapeEngine(tuning: .make(difficulty), seed: seed)
        let waves = engine.plan.waves
        var nextWave = 0
        var target = 0.0
        while engine.outcome == nil {
            if nextWave < waves.count {
                let wave = waves[nextWave]
                let start = nextWave == 0 ? StormEscapePlanner.reaction
                    : waves[nextWave - 1].time + StormEscapePlanner.tail + StormEscapePlanner.reaction
                if engine.elapsed >= start { target = wave.safeX }
                if engine.elapsed > wave.time + StormEscapePlanner.tail { nextWave += 1 }
            }
            engine.steer(to: target)
            engine.advance(by: step)
        }
        return engine
    }

    func testALateReactingPlayerIsNeverHitOnAnyDifficulty() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 1...25 {
                let engine = lateBotRun(difficulty, seed: UInt64(seed))
                XCTAssertEqual(engine.hits, 0, "\(difficulty) seed \(seed)")
                XCTAssertEqual(engine.outcome, .completed, "\(difficulty) seed \(seed)")
            }
        }
    }

    func testTheOpenGapNeverLiesWithinReachOfAHazard() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 1...15 {
                let plan = StormEscapePlanner.make(tuning: .make(difficulty), seed: UInt64(seed))
                for hazard in plan.hazards {
                    let wave = plan.waves.first { $0.time == hazard.arrival }!
                    let nearest = min(abs(hazard.xPosition(at: hazard.contactStart) - wave.safeX),
                                      abs(hazard.xPosition(at: hazard.contactEnd) - wave.safeX))
                    XCTAssertGreaterThan(nearest, hazard.halfWidth + plan.tuning.effectiveHalfWidth, "\(difficulty) \(seed)")
                }
            }
        }
    }

    func testGapsNeverLieFartherApartThanPofudukCanFlyInTime() {
        for difficulty in SkyDifficulty.allCases {
            let plan = StormEscapePlanner.make(tuning: .make(difficulty), seed: 11)
            for (a, b) in zip(plan.waves, plan.waves.dropFirst()) {
                let seconds = b.time - a.time - StormEscapePlanner.tail - StormEscapePlanner.reaction - StormEscapePlanner.lead
                XCTAssertGreaterThan(seconds, 0, "\(difficulty): time left to fly")
                XCTAssertLessThanOrEqual(abs(b.safeX - a.safeX), plan.tuning.playerSpeed * seconds + 1e-9)
            }
            XCTAssertTrue(plan.winds.allSatisfy { abs($0.push) < plan.tuning.playerSpeed })
        }
    }

    // MARK: Lives, shield, easy mode

    func testRahatKesifCannotBeLostEvenStandingStill() {
        for seed in 1...6 {
            var engine = StormEscapeEngine(tuning: .make(.easy), seed: UInt64(seed))
            engine.advance(by: 45)
            XCTAssertEqual(engine.outcome, .completed)
            XCTAssertNil(engine.lives)
            XCTAssertGreaterThan(engine.hits, 0, "standing still in the middle does get bumped")
            XCTAssertEqual(engine.result(difficulty: .easy)?.completed, true)
        }
    }

    func testStandingStillInMacerasModeLosesTheThreeLives() {
        var engine = StormEscapeEngine(tuning: .make(.adventure), seed: 4)
        engine.advance(by: 60)
        XCTAssertEqual(engine.outcome, .caught)
        XCTAssertEqual(engine.lives, 0)
        let result = engine.result(difficulty: .adventure)
        XCTAssertEqual(result?.completed, false)
        XCTAssertEqual(result?.tier, SkyTier.none)
        XCTAssertLessThan(engine.elapsed, 50, "ends as soon as the last life goes")
    }

    private func engine(hazards: [StormHazard] = [], pickups: [StormPickup] = [], winds: [StormWind] = [],
                        difficulty: SkyDifficulty = .adventure) -> StormEscapeEngine {
        let tuning = StormEscapeTuning.make(difficulty)
        return StormEscapeEngine(plan: StormEscapePlan(tuning: tuning, hazards: hazards, winds: winds, pickups: pickups, waves: []))
    }

    private func hail(_ id: Int, at x: Double, arrival: TimeInterval) -> StormHazard {
        StormHazard(id: id, kind: .hail, arrival: arrival, x: x, halfWidth: 0.07, contactDuration: 0.22, drift: 0, warning: 0)
    }

    func testAHitCostsOneLifeAndOneHazardNeverHitsTwice() {
        var e = engine(hazards: [hail(1, at: 0, arrival: 1)])
        e.advance(by: 1.5)
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hits, 1)
        XCTAssertTrue(e.drainEvents().contains(.hit(livesLeft: 2)))
    }

    /// The drawn Pofuduk is about 0.27 to each side: a hailstone through his body counts, one past his edge does not.
    func testWhatCrossesHisBodyCountsAndAGrazeDoesNot() {
        var through = engine(hazards: [hail(1, at: 0.2, arrival: 1)])
        through.advance(by: 1.5)
        XCTAssertEqual(through.hits, 1)
        var graze = engine(hazards: [hail(1, at: 0.3, arrival: 1)])
        graze.advance(by: 1.5)
        XCTAssertEqual(graze.hits, 0)
    }

    func testAnotherHitDuringTheGraceTimeIsIgnored() {
        var e = engine(hazards: [hail(1, at: 0, arrival: 1), hail(2, at: 0, arrival: 1.4)])
        e.advance(by: 2)
        XCTAssertEqual(e.hits, 1, "1.4 s of grace after a hit")
    }

    func testTheUmbrellaShieldTakesOneHitInsteadOfALife() {
        var e = engine(hazards: [hail(1, at: 0, arrival: 3)],
                       pickups: [StormPickup(id: 9, kind: .shield, arrival: 1, x: 0, radius: 0.13)])
        e.advance(by: 1.1)
        XCTAssertTrue(e.hasShield)
        e.advance(by: 2.5)
        XCTAssertFalse(e.hasShield)
        XCTAssertEqual(e.lives, 3)
        XCTAssertEqual(e.shieldsUsed, 1)
        let events = e.drainEvents()
        XCTAssertTrue(events.contains(.shieldGained) && events.contains(.shieldBlocked))
        XCTAssertFalse(events.contains(.hit(livesLeft: 2)))
    }

    func testEnergyProtectsForAFewSeconds() {
        var e = engine(hazards: [hail(1, at: 0, arrival: 2), hail(2, at: 0, arrival: 8)],
                       pickups: [StormPickup(id: 9, kind: .energy, arrival: 1, x: 0, radius: 0.13)])
        e.advance(by: 2.5)
        XCTAssertEqual(e.hits, 0)
        XCTAssertTrue(e.isProtected)
        e.advance(by: 6)
        XCTAssertEqual(e.hits, 1, "after the energy ran out (3 s)")
    }

    func testStepsAsideAndStarsAddUpTheScore() {
        var e = engine(hazards: [hail(1, at: 0, arrival: 1)],
                       pickups: [StormPickup(id: 5, kind: .star, arrival: 0.6, x: 0.5, radius: 0.13),
                                 StormPickup(id: 6, kind: .sun, arrival: 1.4, x: 0.5, radius: 0.13)])
        e.steer(to: 0.5)
        e.advance(by: 2)
        XCTAssertEqual(e.hits, 0)
        XCTAssertEqual(e.stars, 1)
        XCTAssertEqual(e.suns, 1)
        XCTAssertEqual(e.score, 10 + 25 + 2 * 2)
        XCTAssertTrue(e.visiblePickups.isEmpty)
    }

    func testAPickupFarFromPofudukIsLeftBehind() {
        var e = engine(pickups: [StormPickup(id: 5, kind: .star, arrival: 1, x: 0.9, radius: 0.13)])
        e.advance(by: 2)
        XCTAssertEqual(e.stars, 0)
    }

    func testEasyControlsShrinkTheHitAreaAndReachFurtherForPickups() {
        let normal = StormEscapeTuning.make(.adventure)
        let assisted = StormEscapeTuning.make(.adventure, easyControls: true)
        XCTAssertLessThan(assisted.effectiveHalfWidth, normal.effectiveHalfWidth)
        XCTAssertGreaterThan(assisted.pickupReachScale, normal.pickupReachScale)
    }

    // MARK: Lightning, wind, steering

    func testLightningLightsItsSpotBeforeItStrikes() {
        let bolt = StormHazard(id: 1, kind: .lightning, arrival: 3, x: 0.6, halfWidth: 0.1, contactDuration: 0.35, drift: 0, warning: 1.2)
        var e = engine(hazards: [bolt])
        e.advance(by: 1.7)
        XCTAssertEqual(e.visibleHazards.first?.phase, .approaching)
        e.advance(by: 0.3)
        XCTAssertEqual(e.visibleHazards.first?.phase, .warning)
        XCTAssertTrue(e.drainEvents().contains(.lightningWarning(hazard: 1)))
        e.advance(by: 1.2)
        XCTAssertEqual(e.visibleHazards.first?.phase, .active)
        XCTAssertTrue(e.drainEvents().contains(.lightningStrike(hazard: 1)))
        XCTAssertEqual(e.hits, 0, "it struck somewhere else")
    }

    func testStandingOnTheMarkedSpotIsAHit() {
        let bolt = StormHazard(id: 1, kind: .lightning, arrival: 1, x: 0, halfWidth: 0.1, contactDuration: 0.35, drift: 0, warning: 1)
        var e = engine(hazards: [bolt])
        e.advance(by: 1.1)
        XCTAssertEqual(e.hits, 1)
    }

    func testWindSlowsTheFlightAgainstItButNeverStopsIt() {
        var windy = engine(winds: [StormWind(id: 1, start: 0, end: 10, push: 1.2)], difficulty: .master)
        var calm = engine(difficulty: .master)
        windy.steer(to: -1)
        calm.steer(to: -1)
        windy.advance(by: 0.25)
        calm.advance(by: 0.25)
        XCTAssertEqual(calm.playerX, -0.75, accuracy: 0.02)
        XCTAssertEqual(windy.playerX, -0.45, accuracy: 0.02, "(speed 3.0 - gust 1.2) x 0.25 s")
        XCTAssertLessThan(windy.playerX, 0, "the player is stronger than the gust")
        let place = windy.playerX
        windy.steer(to: place)
        windy.advance(by: 1)
        XCTAssertEqual(windy.playerX, place + StormEscapeEngine.windLean, accuracy: 0.03, "left alone, he is carried")
        windy.steer(to: place - StormEscapeEngine.windLean)
        windy.advance(by: 1)
        XCTAssertEqual(windy.playerX, place, accuracy: 0.03, "holding a place against the gust is possible")
    }

    func testAGustCarriesAPofudukWhoIsNotSteering() {
        var game = engine(winds: [StormWind(id: 1, start: 1, end: 2, push: -0.9)])
        game.advance(by: 1.9)
        XCTAssertEqual(game.playerX, -StormEscapeEngine.windLean, accuracy: 0.02)
        XCTAssertEqual(game.targetX, 0, "the place he is heading for does not move")
        game.advance(by: 1)
        XCTAssertEqual(game.playerX, 0, accuracy: 0.01)
    }

    /// The arrows and VoiceOver: steer only when the guide says to move ("Burada kal" means leaving him alone).
    func testSteeringOnceIntoEachGapIsStillEnoughWhileTheWindBlows() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 1...50 {
                var game = StormEscapeEngine(tuning: .make(difficulty), seed: UInt64(seed))
                var row = -1
                while game.outcome == nil {
                    if let advice = game.advice, advice.row != row {
                        row = advice.row
                        if advice.steer != .stay { game.steer(to: advice.gapX) }
                    }
                    game.advance(by: 1.0 / 60)
                }
                XCTAssertEqual(game.hits, 0, "\(difficulty) seed \(seed)")
            }
        }
    }

    func testSteeringIsLimitedByTheSpeedAndStaysInTheField() {
        var e = engine()
        e.steer(to: 5)
        XCTAssertEqual(e.targetX, StormEscapeEngine.xLimit)
        e.advance(by: 0.1)
        XCTAssertEqual(e.playerX, StormEscapeTuning.make(.adventure).playerSpeed * 0.1, accuracy: 0.02)
        e.nudge(-1)
        XCTAssertEqual(e.targetX, StormEscapeEngine.xLimit - 0.5, accuracy: 1e-9)
        e.advance(by: 10)
        XCTAssertLessThanOrEqual(e.playerX, StormEscapeEngine.xLimit)
    }

    // MARK: Time and result

    func testTimeMovesOnlyThroughAdvanceAndStopsAtTheEnd() {
        var e = engine()
        XCTAssertEqual(e.elapsed, 0)
        e.advance(by: 0)
        e.advance(by: -3)
        XCTAssertEqual(e.elapsed, 0)
        e.advance(by: 1000)
        XCTAssertEqual(e.elapsed, e.tuning.duration, accuracy: 0.01)
        XCTAssertEqual(e.outcome, .completed)
        XCTAssertEqual(e.secondsLeft, 0)
        XCTAssertTrue(e.drainEvents().contains(.finished(.completed)))
        let frozen = e.elapsed
        e.advance(by: 5)
        XCTAssertEqual(e.elapsed, frozen)
    }

    func testAFlawlessRoundIsGoldAndCountsAs30SecondsSurvived() {
        let e = lateBotRun(.adventure, seed: 2)
        let result = e.result(difficulty: .adventure)
        XCTAssertEqual(result?.tier, .gold)
        XCTAssertEqual(result?.completed, true)
        XCTAssertGreaterThanOrEqual(result?.metrics.secondsSurvived ?? 0, 30)
        XCTAssertTrue(SkyDailyTask.surviveStorm.isMet(by: result!))
        XCTAssertGreaterThanOrEqual(e.score, 50 + 2 * 50 - 2, "no-hit bonus and survival points")
    }

    func testNoResultBeforeTheRoundIsOver() {
        XCTAssertNil(engine().result(difficulty: .easy))
    }
}
