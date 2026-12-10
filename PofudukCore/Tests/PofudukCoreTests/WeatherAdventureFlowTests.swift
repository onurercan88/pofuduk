import XCTest
@testable import PofudukCore

/// The path through the game (invitation → countdown → playing → result), the fairness of the sky, the best score.
final class WeatherAdventureFlowTests: XCTestCase {
    private func playingSession(_ configuration: WeatherAdventureConfiguration = .standard) -> WeatherAdventureSession {
        var session = WeatherAdventureSession(configuration: configuration)
        session.invite()
        session.accept()
        _ = session.start(aspect: 1.5, seed: 3)
        _ = session.advance(by: 3.1)
        return session
    }

    func testFromTapToPlaying() {
        var session = WeatherAdventureSession()
        XCTAssertEqual(session.stage, .normalHome)
        XCTAssertTrue(session.invite())
        XCTAssertFalse(session.invite(), "a second tap invites nobody")
        XCTAssertTrue(session.accept())
        XCTAssertEqual(session.stage, .gameReady)
        XCTAssertTrue(session.stage.isPanelOpen)
        XCTAssertNil(session.engine, "no game before \"Başla\"")
        XCTAssertEqual(session.characterState, .ready)

        XCTAssertEqual(session.start(aspect: 1.5), [.countdown("3")])
        XCTAssertEqual(session.start(aspect: 1.5), [], "no second game on top of the first")
        XCTAssertEqual(session.advance(by: 0.8), [.countdown("2")])
        XCTAssertEqual(session.advance(by: 0.8), [.countdown("1")])
        XCTAssertEqual(session.advance(by: 0.8), [.countdown("BAŞLA!")])
        XCTAssertEqual(session.engine?.elapsed, 0, "the clock waits for the countdown")
        XCTAssertFalse(session.move(1), "no moving during the countdown")
        XCTAssertFalse(session.drag(acrossFieldBy: 0.1), "nor with a finger")
        XCTAssertEqual(session.advance(by: 0.6), [.started])
        XCTAssertEqual(session.stage, .playing)
        // A tenth of the field is 0.3 lanes of finger, a little more for Pofuduk.
        XCTAssertTrue(session.drag(acrossFieldBy: -0.1))
        XCTAssertEqual(session.engine?.target ?? 0, 0.625, accuracy: 1e-9)
        XCTAssertTrue(session.move(1))
    }

    func testNotNowGoesBackToTheNormalScreen() {
        var session = WeatherAdventureSession()
        session.invite()
        XCTAssertTrue(session.decline())
        XCTAssertEqual(session.stage, .normalHome)
        XCTAssertFalse(session.accept())
        XCTAssertFalse(session.stage.isPanelOpen)
    }

    func testPauseStopsTheClockAndResumeCountsDownAgain() {
        var session = playingSession()
        _ = session.advance(by: 2)
        let elapsed = session.engine?.elapsed
        let score = session.engine?.score
        XCTAssertTrue(session.pause())
        // Whatever happens meanwhile (the app away for an hour), nothing moves.
        XCTAssertEqual(session.advance(by: 3600), [])
        XCTAssertFalse(session.move(1))
        XCTAssertEqual(session.engine?.elapsed, elapsed)
        XCTAssertEqual(session.engine?.score, score)

        XCTAssertEqual(session.resume(), [.countdown("3")])
        XCTAssertEqual(session.advance(by: 2.4), [.countdown("DEVAM!")])
        XCTAssertEqual(session.engine?.elapsed, elapsed)
        XCTAssertEqual(session.advance(by: 0.6), [.started])
        _ = session.advance(by: 1)
        XCTAssertEqual(session.engine?.elapsed ?? 0, (elapsed ?? 0) + 1, accuracy: 0.001)
    }

    func testPausingTheFirstCountdownStillStartsAFreshGame() {
        var session = WeatherAdventureSession()
        session.invite()
        session.accept()
        _ = session.start(aspect: 1.5)
        XCTAssertTrue(session.pause())
        _ = session.resume()
        XCTAssertEqual(session.advance(by: 2.4), [.countdown("BAŞLA!")])
    }

    func testWinningOpensTheVictoryResultAndANewGameStartsFromZero() {
        var configuration = WeatherAdventureConfiguration.standard
        configuration.duration = 2
        var session = playingSession(configuration)
        let events = session.advance(by: 3)
        XCTAssertEqual(events.last, .finished(.victory))
        XCTAssertEqual(session.stage, .victory)
        XCTAssertEqual(session.result?.outcome, .victory)
        XCTAssertEqual(session.result?.survivedSeconds, 2)
        XCTAssertEqual(session.result?.livesLeft, 3)
        XCTAssertFalse(session.pause(), "a finished game can't be paused")

        XCTAssertEqual(session.start(aspect: 1.5), [.countdown("3")])
        XCTAssertEqual(session.engine?.secondsLeft, 2)
        XCTAssertEqual(session.engine?.lives, 3)
        XCTAssertEqual(session.engine?.score.total, 0)
        XCTAssertEqual(session.engine?.hasShield, false)
        XCTAssertNil(session.result)
    }

    func testLosingOpensTheGameOverResult() {
        var session = playingSession()
        // Standing still in the middle: sooner or later three things hit.
        for _ in 0..<900 where session.stage == .playing { _ = session.advance(by: 0.05) }
        XCTAssertEqual(session.stage, .gameOver)
        XCTAssertEqual(session.result?.livesLeft, 0)
        XCTAssertEqual(session.result?.livesLost, 3)
    }

    func testLeavingTheGameFromAnywhere() {
        var session = playingSession()
        session.pause()
        XCTAssertTrue(session.quit())
        XCTAssertEqual(session.stage, .normalHome)
        XCTAssertNil(session.engine)
        XCTAssertFalse(session.quit())
        XCTAssertTrue(session.invite(), "it can be played again later")
    }

    // MARK: - Difficulty and fairness

    func testTheGameGetsHarderInThreeSteps() {
        let configuration = WeatherAdventureConfiguration.standard
        XCTAssertEqual(configuration.level(at: 0), .easy)
        XCTAssertEqual(configuration.level(at: 14.9), .easy)
        XCTAssertEqual(configuration.level(at: 15), .medium)
        XCTAssertEqual(configuration.level(at: 30), .hard)
        XCTAssertEqual(configuration.level(at: 45), .hard)
        var last = configuration.difficulty(at: 0)
        for second in 1...45 {
            let next = configuration.difficulty(at: Double(second))
            XCTAssertGreaterThanOrEqual(next.fallSpeed, last.fallSpeed - 1e-9, "second \(second)")
            XCTAssertLessThanOrEqual(next.rowInterval, last.rowInterval + 1e-9, "second \(second)")
            last = next
        }
        XCTAssertNil(configuration.difficulty(at: 5).windInterval)
        XCTAssertNotNil(configuration.difficulty(at: 20).windInterval)
    }

    private func wholeSky(seed: UInt64, aspect: Double)
        -> (objects: [WeatherAdventureObject], winds: [WeatherAdventureWind]) {
        let configuration = WeatherAdventureConfiguration.standard
        var spawner = WeatherAdventureSpawner(configuration: configuration,
                                              collision: WeatherAdventureCollision(aspect: aspect), seed: seed)
        return spawner.plan(until: 46)
    }

    func testNoRowBlocksAllThreeLanesAndRewardsLieInTheGaps() {
        let collision = WeatherAdventureCollision(aspect: 1.5)
        for seed in UInt64(1)...40 {
            let sky = wholeSky(seed: seed, aspect: 1.5)
            let hazards = sky.objects.filter(\.kind.isHazard)
            for row in Dictionary(grouping: hazards, by: \.arrival).values {
                XCTAssertLessThanOrEqual(Set(row.map(\.lane)).count, 2, "seed \(seed)")
            }
            for reward in sky.objects where !reward.kind.isHazard {
                XCTAssertFalse(hazards.contains { $0.arrival == reward.arrival && $0.lane == reward.lane }, "seed \(seed)")
            }
            let umbrellas = sky.objects.filter { $0.kind == .umbrella }.map(\.arrival).sorted()
            for pair in zip(umbrellas, umbrellas.dropFirst()) {
                XCTAssertGreaterThanOrEqual(pair.1 - pair.0, 14, "seed \(seed)")
            }
            XCTAssertTrue(sky.objects.allSatisfy { $0.appearsAt > -0.5 }, "nothing starts in mid-air, seed \(seed)")
            for wind in sky.winds {
                for hazard in hazards {
                    let window = collision.dangerWindow(hazard)
                    XCTAssertFalse(wind.time > hazard.arrival - window.before && wind.time < hazard.arrival + window.after,
                                   "a gust while an obstacle passes, seed \(seed)")
                }
            }
        }
    }

    func testThingsComeFasterAndOftenerTowardsTheEnd() {
        var early = 0, late = 0
        var earlySpeed = 0.0, lateSpeed = 0.0
        for seed in UInt64(1)...20 {
            let hail = wholeSky(seed: seed, aspect: 1.5).objects.filter(\.kind.isHazard)
            for object in hail {
                if object.arrival < 15 { early += 1; earlySpeed += object.speed }
                if object.arrival >= 30 && object.arrival < 45 { late += 1; lateSpeed += object.speed }
            }
        }
        XCTAssertGreaterThan(Double(late), Double(early) * 1.5)
        XCTAssertGreaterThan(lateSpeed / Double(late), earlySpeed / Double(early) * 1.3)
    }

    /// A player who only starts to react after one row has passed (and after a gust) never has to be hit.
    func testThereIsAlwaysAWayThrough() {
        for aspect in [1.1, 1.5, 2.0] {
            for seed in UInt64(1)...40 {
                var engine = WeatherAdventureEngine(aspect: aspect, seed: seed)
                let reaction = engine.configuration.reactionTime * 0.9
                var currentRow = -1.0
                var reactAt = 0.0
                var lastMove = -1.0
                var hits = 0
                while engine.outcome == nil {
                    let ahead = engine.visibleObjects.filter {
                        $0.kind.isHazard && $0.arrival + engine.collision.dangerWindow($0).after >= engine.elapsed
                    }
                    if let next = ahead.map(\.arrival).min() {
                        if next != currentRow {
                            currentRow = next
                            reactAt = max(reactAt, engine.elapsed + reaction)
                        }
                        let blocked = Set(ahead.filter { $0.arrival == next }.map(\.lane))
                        if blocked.contains(engine.lane), engine.elapsed >= reactAt,
                           engine.elapsed - lastMove >= engine.configuration.laneChangeDuration {
                            let free = [0, 1, 2].filter { !blocked.contains($0) }
                            if let target = free.min(by: { abs($0 - engine.lane) < abs($1 - engine.lane) }) {
                                engine.move(target - engine.lane)
                                lastMove = engine.elapsed
                            }
                        }
                    }
                    for event in engine.advance(by: 1.0 / 60) {
                        if case .damaged = event { hits += 1 }
                        if case .shieldUsed = event { hits += 1 }
                        if case .windPushed = event { reactAt = engine.elapsed + reaction }
                    }
                }
                XCTAssertEqual(hits, 0, "aspect \(aspect), seed \(seed)")
                XCTAssertEqual(engine.outcome, .victory, "aspect \(aspect), seed \(seed)")
            }
        }
    }

    func testTheSameSeedGivesTheSameSky() {
        XCTAssertEqual(wholeSky(seed: 9, aspect: 1.5).objects, wholeSky(seed: 9, aspect: 1.5).objects)
        XCTAssertNotEqual(wholeSky(seed: 9, aspect: 1.5).objects, wholeSky(seed: 10, aspect: 1.5).objects)
    }

    // MARK: - Best score, words, sounds

    private final class MemoryScoreStore: WeatherAdventureScoreStore, @unchecked Sendable {
        var best = 0
        func bestScore() -> Int { best }
        func save(bestScore: Int) { best = bestScore }
        func clear() { best = 0 }
    }

    private func result(_ score: Int) -> WeatherAdventureResult {
        WeatherAdventureResult(outcome: .victory, score: score, stars: 0, suns: 0, livesLeft: 3, livesLost: 0,
                               shieldsUsed: 0, survivedSeconds: 45)
    }

    func testOnlyABetterScoreBecomesTheRecord() {
        let manager = WeatherAdventureScoreManager(store: MemoryScoreStore())
        var recorded = manager.record(result(240))
        XCTAssertTrue(recorded.isNewRecord)
        XCTAssertEqual(recorded.bestScore, 240)
        recorded = manager.record(result(100))
        XCTAssertFalse(recorded.isNewRecord)
        XCTAssertEqual(recorded.bestScore, 240)
        XCTAssertFalse(manager.record(result(240)).isNewRecord, "an equal score is no record")
        XCTAssertEqual(manager.bestScore, 240)
        XCTAssertFalse(WeatherAdventureScoreManager(store: MemoryScoreStore()).record(result(0)).isNewRecord)
    }

    func testTheRecordIsKeptOnTheDeviceAndCanBeErased() {
        let defaults = UserDefaults(suiteName: "WeatherAdventureFlowTests")!
        defaults.removePersistentDomain(forName: "WeatherAdventureFlowTests")
        let store = UserDefaultsWeatherAdventureScoreStore(defaults: defaults)
        XCTAssertEqual(store.bestScore(), 0)
        store.save(bestScore: 310)
        XCTAssertEqual(UserDefaultsWeatherAdventureScoreStore(defaults: defaults).bestScore(), 310)
        store.save(bestScore: -4)
        XCTAssertEqual(store.bestScore(), 0)
        store.save(bestScore: 20)
        store.clear()
        XCTAssertEqual(store.bestScore(), 0)
    }

    func testTheEndingsSayTheirOwnWords() {
        XCTAssertEqual(WeatherAdventureTexts.resultMessage(.gameOver).joined(separator: " "),
                       "Ahh! Bu kez fırtına beni yakaladı. Bir daha deneyelim mi?")
        XCTAssertEqual(WeatherAdventureTexts.resultMessage(.victory).joined(separator: " "),
                       "Başardık! Gökyüzünü birlikte fethettik. Harika oynadın!")
        // Only one "Harika!" on the way into the game.
        XCTAssertEqual(WeatherAdventureTexts.ready.joined(separator: " ").components(separatedBy: "Harika!").count, 2)
        XCTAssertEqual(WeatherAdventureTexts.announcement(.lightningWarning(lane: 0, id: 1)), "Yıldırım: sol şerit")
        XCTAssertEqual(WeatherAdventureTexts.announcement(.damaged(livesLeft: 2, id: 1)), "Çarptın! 2 can kaldı")
    }

    func testEverySoundIsAWavFileMadeInTheApp() {
        for sound in WeatherAdventureSound.allCases {
            let data = sound.wavData()
            XCTAssertGreaterThan(data.count, 44, "\(sound)")
            XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
            let size = data[40..<44].reversed().reduce(0) { $0 << 8 | Int($1) }
            XCTAssertEqual(size, data.count - 44, "\(sound)")
            XCTAssertLessThan(data.count, 60_000, "short effects only")
        }
    }
}
