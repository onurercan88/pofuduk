import XCTest
@testable import PofudukCore

/// Lives, shield, points, clock and movement of "Pofuduk'un Hava Macerası", on an empty sky with things placed by hand.
final class WeatherAdventureRulesTests: XCTestCase {
    private let aspect = 1.5

    private func emptyGame(_ change: (inout WeatherAdventureConfiguration) -> Void = { _ in }) -> WeatherAdventureEngine {
        var configuration = WeatherAdventureConfiguration.standard
        change(&configuration)
        var engine = WeatherAdventureEngine(configuration: configuration, aspect: aspect, seed: 1)
        engine.clearSky()
        return engine
    }

    private func thing(_ kind: WeatherAdventureKind, id: Int, at arrival: TimeInterval, lane: Int = 1,
                       speed: Double = 0.5) -> WeatherAdventureObject {
        WeatherAdventureObject(id: id, kind: kind, lane: lane, arrival: arrival, speed: speed, appearsAt: 0)
    }

    func testAGameStartsWithFullTimeThreeLivesAndNoPoints() {
        let engine = WeatherAdventureEngine(aspect: aspect, seed: 1)
        XCTAssertEqual(engine.secondsLeft, 45)
        XCTAssertEqual(engine.lives, 3)
        XCTAssertEqual(engine.score.total, 0)
        XCTAssertFalse(engine.hasShield)
        XCTAssertEqual(engine.lane, 1)
        XCTAssertNil(engine.outcome)
    }

    func testSurvivingFortyFiveSecondsIsAWinWorthFivePointsASecond() {
        var engine = emptyGame()
        _ = engine.advance(by: 44.5)
        XCTAssertNil(engine.outcome)
        XCTAssertEqual(engine.secondsLeft, 1)
        let events = engine.advance(by: 5)
        XCTAssertEqual(events, [.finished(.victory)])
        XCTAssertEqual(engine.outcome, .victory)
        XCTAssertEqual(engine.elapsed, 45)
        XCTAssertEqual(engine.secondsLeft, 0)
        XCTAssertEqual(engine.score.survivedSeconds, 45)
        XCTAssertEqual(engine.score.total, 225)
        XCTAssertEqual(engine.advance(by: 5), [])
        XCTAssertFalse(engine.move(1))
    }

    func testAHitTakesOneLifeAndAnObstacleInAnotherLaneDoesNothing() {
        var engine = emptyGame()
        engine.place(thing(.hail, id: 1, at: 1, lane: 0))
        engine.place(thing(.hail, id: 2, at: 3, lane: 1))
        XCTAssertEqual(engine.advance(by: 2), [])
        XCTAssertEqual(engine.lives, 3)
        let events = engine.advance(by: 2)
        XCTAssertEqual(events, [.damaged(livesLeft: 2, id: 2)])
        XCTAssertEqual(engine.lives, 2)
        XCTAssertEqual(engine.livesLost, 1)
    }

    func testAfterAHitNothingElseHurtsForALittleOverASecond() {
        var engine = emptyGame()
        engine.place(thing(.hail, id: 1, at: 1))
        engine.place(thing(.ice, id: 2, at: 1.5))
        _ = engine.advance(by: 1.6)
        XCTAssertEqual(engine.lives, 2)
        engine.place(thing(.hail, id: 3, at: 2.8))
        _ = engine.advance(by: 1.5)
        XCTAssertEqual(engine.lives, 1)
    }

    func testOneObstacleNeverTakesTwoLives() {
        // A strike that lasts far longer than the protection after a hit.
        var engine = emptyGame { $0.lightningStrike = 1; $0.invulnerability = 0.1 }
        engine.place(thing(.lightning, id: 1, at: 1))
        _ = engine.advance(by: 3)
        XCTAssertEqual(engine.lives, 2)
    }

    func testLightningIsAnnouncedBeforeItStrikesAndOnlyStrikesItsLane() {
        var engine = emptyGame()
        engine.place(WeatherAdventureObject(id: 7, kind: .lightning, lane: 1, arrival: 2, speed: 0.5, appearsAt: 0.9))
        let early = engine.advance(by: 1.5)
        XCTAssertEqual(early, [.lightningWarning(lane: 1, id: 7)])
        XCTAssertEqual(engine.lives, 3)
        XCTAssertTrue(engine.move(1))
        _ = engine.advance(by: 1.5)
        XCTAssertEqual(engine.lives, 3)
    }

    func testThreeHitsEndTheGameAtOnce() {
        var engine = emptyGame()
        for (id, time) in [(1, 1.0), (2, 3.0), (3, 5.0)] { engine.place(thing(.stormCloud, id: id, at: time)) }
        let events = engine.advance(by: 20)
        XCTAssertEqual(events.last, .finished(.gameOver))
        XCTAssertEqual(engine.lives, 0)
        XCTAssertEqual(engine.outcome, .gameOver)
        XCTAssertLessThan(engine.elapsed, 6)
        XCTAssertEqual(engine.characterState, .gameOver)
        XCTAssertEqual(engine.result?.livesLost, 3)
    }

    func testTheUmbrellaTakesOneHitInsteadOfALife() {
        var engine = emptyGame()
        engine.place(thing(.umbrella, id: 1, at: 1))
        engine.place(thing(.hail, id: 2, at: 2))
        engine.place(thing(.hail, id: 3, at: 4))
        XCTAssertEqual(engine.advance(by: 1.3), [.shieldGained(id: 1)])
        XCTAssertTrue(engine.hasShield)
        XCTAssertEqual(engine.advance(by: 1.5), [.shieldUsed(id: 2)])
        XCTAssertFalse(engine.hasShield)
        XCTAssertEqual(engine.lives, 3)
        XCTAssertEqual(engine.shieldsUsed, 1)
        _ = engine.advance(by: 2)
        XCTAssertEqual(engine.lives, 2)
    }

    func testUmbrellasDoNotStack() {
        var engine = emptyGame()
        engine.place(thing(.umbrella, id: 1, at: 1))
        engine.place(thing(.umbrella, id: 2, at: 2))
        engine.place(thing(.hail, id: 3, at: 3))
        engine.place(thing(.hail, id: 4, at: 5))
        _ = engine.advance(by: 7)
        XCTAssertEqual(engine.shieldsUsed, 1)
        XCTAssertEqual(engine.lives, 2)
    }

    func testAStarIsTenPointsAndASunTwentyFive() {
        var engine = emptyGame { $0.pointsPerSecond = 0 }
        engine.place(thing(.star, id: 1, at: 1))
        engine.place(thing(.sun, id: 2, at: 2))
        XCTAssertEqual(engine.advance(by: 1.2), [.collected(.star, points: 10, id: 1)])
        XCTAssertEqual(engine.score.total, 10)
        XCTAssertEqual(engine.characterState, .happy)
        XCTAssertEqual(engine.advance(by: 1.2), [.collected(.sun, points: 25, id: 2)])
        XCTAssertEqual(engine.score.total, 35)
        XCTAssertEqual(engine.score.stars, 1)
        XCTAssertEqual(engine.score.suns, 1)
        XCTAssertTrue(engine.visibleObjects.isEmpty, "a collected star is gone")
    }

    func testTheScoreOnlyGoesUp() {
        var score = WeatherAdventureScore()
        score.survive(seconds: 12)
        score.survive(seconds: -3)
        score.survive(seconds: 4)
        XCTAssertEqual(score.survivedSeconds, 12)
        XCTAssertEqual(score.collect(.hail), 0)
        score.collect(.star)
        XCTAssertEqual(score.total, 12 * 5 + 10)
        var broken = WeatherAdventureConfiguration.standard
        broken.starPoints = -50
        var other = WeatherAdventureScore(configuration: broken)
        other.collect(.star)
        XCTAssertEqual(other.total, 0)
    }

    func testPofudukStaysInThreeLanesAndSlidesBetweenThem() {
        var engine = emptyGame()
        XCTAssertTrue(engine.move(-1))
        XCTAssertFalse(engine.move(-1), "already at the left edge")
        XCTAssertEqual(engine.lane, 0)
        XCTAssertEqual(engine.playerX, 1, "he slides, he doesn't jump")
        _ = engine.advance(by: 0.06)
        XCTAssertEqual(engine.playerX, 0.5, accuracy: 0.08)
        XCTAssertEqual(engine.characterState, .movingLeft)
        // Quick taps in the middle of a slide: he always ends in the lane asked for.
        for direction in [1, 1, 1, -1, 1, -1] { engine.move(direction) }
        XCTAssertEqual(engine.lane, 1)
        var last = engine.playerX
        for _ in 0..<60 {
            _ = engine.advance(by: 1.0 / 60)
            XCTAssertLessThan(abs(engine.playerX - last), 0.2)
            XCTAssertTrue((0...2).contains(engine.playerX))
            last = engine.playerX
        }
        XCTAssertEqual(engine.playerX, 1)
        XCTAssertEqual(engine.characterState, .idle)
    }

    func testAFingerMovesPofudukExactlyAsFarAsItGoes() {
        var engine = emptyGame()
        XCTAssertTrue(engine.drag(by: -0.3))
        XCTAssertEqual(engine.target, 0.7, accuracy: 1e-9)
        _ = engine.advance(by: 0.02)
        XCTAssertEqual(engine.playerX, 0.7, accuracy: 1e-9, "he stays on the finger")
        XCTAssertEqual(engine.characterState, .movingLeft)
        _ = engine.advance(by: 0.2)
        XCTAssertEqual(engine.playerX, 0.7, accuracy: 1e-9, "no snapping into a lane afterwards")
        XCTAssertEqual(engine.characterState, .idle)
        XCTAssertTrue(engine.drag(by: -5))
        XCTAssertEqual(engine.target, 0)
        XCTAssertFalse(engine.drag(by: -0.1), "already at the left edge")
        XCTAssertFalse(engine.drag(by: .nan))
    }

    func testTheFastestFingerGoesThroughAThingNotOverIt() {
        var engine = emptyGame()
        engine.place(thing(.hail, id: 1, at: 1))
        XCTAssertTrue(engine.drag(by: 1))
        _ = engine.advance(by: 1)
        XCTAssertEqual(engine.lives, 3)
        XCTAssertTrue(engine.drag(by: -2))
        _ = engine.advance(by: 0.1)
        XCTAssertEqual(engine.lives, 2)
    }

    func testTheArrowsGoToTheNextLaneFromBetweenTwo() {
        var engine = emptyGame()
        engine.drag(by: 0.4)
        XCTAssertTrue(engine.move(1))
        XCTAssertEqual(engine.target, 2)
        engine.drag(by: -0.6)
        XCTAssertTrue(engine.move(-1))
        XCTAssertEqual(engine.target, 1)
    }

    func testDraggingOutOfTheWayOfAnObstacleIsADodge() {
        var engine = emptyGame()
        engine.place(thing(.hail, id: 1, at: 0.5))
        engine.drag(by: 0.3)
        XCTAssertNotEqual(engine.characterState, .dodging, "still under it")
        engine.drag(by: 0.3)
        XCTAssertEqual(engine.characterState, .dodging)
    }

    func testLeavingTheLaneOfAnIncomingObstacleIsADodge() {
        var engine = emptyGame()
        engine.place(thing(.hail, id: 1, at: 0.5))
        engine.move(1)
        XCTAssertEqual(engine.characterState, .dodging)
    }

    func testAGustPushesOneLaneAndTheControlsKeepWorking() {
        var engine = emptyGame()
        engine.blow(WeatherAdventureWind(id: 1, direction: 1, time: 2))
        let events = engine.advance(by: 2.1)
        XCTAssertEqual(events, [.windWarning(direction: 1), .windPushed(direction: 1)])
        XCTAssertEqual(engine.lane, 2)
        XCTAssertTrue(engine.move(-1))
        XCTAssertEqual(engine.lane, 1)
    }

    func testNothingHappensWithoutTimeAndBadTimeIsIgnored() {
        var engine = emptyGame()
        XCTAssertEqual(engine.advance(by: 0), [])
        XCTAssertEqual(engine.advance(by: -10), [])
        XCTAssertEqual(engine.advance(by: .infinity), [])
        XCTAssertEqual(engine.elapsed, 0)
    }

    func testEveryCharacterStateHasAFaceOfTheExistingCharacter() {
        XCTAssertEqual(WeatherAdventureCharacterState.hit.mood, .surprised)
        XCTAssertEqual(WeatherAdventureCharacterState.happy.mood, .happy)
        XCTAssertEqual(WeatherAdventureCharacterState.gameOver.mood, .sad)
        XCTAssertEqual(WeatherAdventureCharacterState.victory.mood, .celebrating)
    }

    // MARK: - Scaling

    func testTheFieldScalesWithThePhone() {
        for (width, height) in [(343.0, 430.0), (370.0, 560.0), (406.0, 660.0)] {
            let layout = WeatherAdventureLayout(width: width, height: height)
            XCTAssertEqual(layout.x(lane: 1), width / 2, accuracy: 0.001)
            XCTAssertEqual(layout.x(lane: 0), width / 6, accuracy: 0.001)
            XCTAssertEqual(layout.x(lane: 2), width * 5 / 6, accuracy: 0.001)
            XCTAssertEqual(layout.points(lanes: 0.5), width / 6, accuracy: 0.001)
            XCTAssertEqual(layout.y(fraction: 0), height)
            XCTAssertEqual(layout.y(fraction: 1), 0)
            // Pofuduk's whole hit box stays inside the field in the outer lanes.
            let half = layout.points(lanes: WeatherAdventureCollision.playerSize.width) / 2
            XCTAssertGreaterThanOrEqual(layout.x(lane: 0) - half, 0)
            XCTAssertLessThanOrEqual(layout.x(lane: 2) + half, width)
        }
    }

    func testCollisionFollowsTheShapeOfTheField() {
        let short = WeatherAdventureCollision(aspect: 1.2)
        let tall = WeatherAdventureCollision(aspect: 2.0)
        let hail = thing(.hail, id: 1, at: 5, speed: 0.5)
        // On a tall field the same cloud is a smaller part of the height, so it is dangerous for a shorter time.
        XCTAssertGreaterThan(short.dangerWindow(hail).before, tall.dangerWindow(hail).before)
        XCTAssertTrue(short.touches(hail, at: 5, playerX: 1))
        XCTAssertFalse(short.touches(hail, at: 5, playerX: 0), "the neighbouring lane is safe")
        XCTAssertFalse(tall.touches(hail, at: 4, playerX: 1))
        XCTAssertEqual(WeatherAdventureCollision(aspect: .nan).aspect, 1.5)
    }

    func testEveryObstacleLeavesTheNeighbouringLaneSafe() {
        for kind in WeatherAdventureKind.allCases where kind.isHazard {
            for isLarge in [false, true] {
                let reach = (kind.size(isLarge: isLarge).width + WeatherAdventureCollision.playerSize.width) / 2
                XCTAssertLessThan(reach + 0.07, 1, "\(kind) with a storm cloud's sway")
            }
        }
    }

    func testIceHasSlidIntoItsLaneBeforeItReachesPofuduk() {
        let ice = WeatherAdventureObject(id: 1, kind: .ice, lane: 2, startLane: 1, arrival: 3, speed: 0.4, appearsAt: 0)
        XCTAssertEqual(ice.x(at: 0.8, playerLine: 0.83), 1, accuracy: 0.001)
        XCTAssertEqual(ice.x(at: 2, playerLine: 0.83), 2, accuracy: 0.001)
        XCTAssertEqual(ice.x(at: 3, playerLine: 0.83), 2, accuracy: 0.001)
    }
}
