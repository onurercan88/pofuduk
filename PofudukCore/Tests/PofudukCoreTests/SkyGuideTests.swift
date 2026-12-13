import XCTest
@testable import PofudukCore

/// The spoken steering help: a player who only hears "left" and "right" must get through.
final class SkyGuideTests: XCTestCase {
    /// Acts at most once every `pace` seconds (a slow VoiceOver double tap) and knows nothing but the advice.
    private func stormHits(_ difficulty: SkyDifficulty, seed: UInt64, pace: Double) -> Int {
        var engine = StormEscapeEngine(tuning: .make(difficulty), seed: seed)
        var next = pace
        while engine.outcome == nil {
            engine.advance(by: 0.05)
            _ = engine.drainEvents()
            guard engine.elapsed >= next, let advice = engine.advice, advice.steer != .stay else { continue }
            next = engine.elapsed + pace
            engine.guidedNudge(advice.steer == .left ? -1 : 1)
        }
        return engine.hits
    }

    private func starHits(_ difficulty: SkyDifficulty, seed: UInt64, pace: Double, height: Int = 0) -> Int {
        var engine = StarCatcherEngine(tuning: .make(difficulty), seed: seed)
        for _ in 0..<abs(height) { engine.nudge(dx: 0, dy: height.signum()) }
        var next = pace
        while engine.outcome == nil {
            engine.advance(by: 0.05)
            _ = engine.drainEvents()
            guard engine.elapsed >= next, let advice = engine.advice, advice.steer != .stay else { continue }
            next = engine.elapsed + pace
            engine.guidedNudge(advice.steer == .left ? -1 : 1)
        }
        return engine.hits
    }

    func testFollowingTheWordsSlowlyGetsThroughAnEasyRoundAlmostUntouched() {
        var storm = 0, star = 0
        for seed in 1...40 {
            storm += stormHits(.easy, seed: UInt64(seed), pace: 1.2)
            star += starHits(.easy, seed: UInt64(seed), pace: 1.2)
        }
        print("guided hits over 40 easy rounds: storm \(storm), star \(star)")
        XCTAssertLessThanOrEqual(storm, 10)
        XCTAssertLessThanOrEqual(star, 10)
    }

    /// Pofuduk can also be moved up and down; the rows then reach him earlier or later.
    func testTheWordsStillWorkAfterMovingDownOrUp() {
        var low = 0, high = 0
        for seed in 1...40 {
            low += starHits(.easy, seed: UInt64(seed), pace: 1.2, height: -1)
            high += starHits(.easy, seed: UInt64(seed), pace: 1.2, height: 2)
        }
        print("guided star hits over 40 easy rounds: low \(low), high \(high)")
        XCTAssertLessThanOrEqual(low, 10)
        XCTAssertLessThanOrEqual(high, 10)
    }

    func testOneActionTheAdvisedWayLandsInTheGap() {
        for seed in 1...20 {
            var engine = StormEscapeEngine(tuning: .make(.adventure), seed: UInt64(seed))
            guard let advice = engine.advice, advice.steer != .stay else { continue }
            engine.guidedNudge(advice.steer == .left ? -1 : 1)
            XCTAssertEqual(engine.advice?.steer, .stay, "seed \(seed)")
        }
    }

    func testAnActionAgainstTheAdviceIsOnlyASmallStep() {
        var engine = StormEscapeEngine(tuning: .make(.easy), seed: 3)
        let advised = engine.advice?.steer
        engine.guidedNudge(advised == .left ? 1 : -1)
        XCTAssertEqual(abs(engine.targetX), SkyGuide.step, accuracy: 0.001)
    }

    func testTheWordsPointAtTheGap() {
        XCTAssertEqual(SkyGuide.advice(row: 0, from: 0, to: 0.5).steer, .right)
        XCTAssertEqual(SkyGuide.advice(row: 0, from: 0.5, to: 0).steer, .left)
        XCTAssertEqual(SkyGuide.advice(row: 0, from: 0.3, to: 0.35).steer, .stay)
        XCTAssertEqual(SkyGuide.Steer.left.words, "Sola kay.")
    }

    func testThereIsAdviceFromTheStartAndNoneAfterTheLastRow() {
        var engine = StormEscapeEngine(tuning: .make(.easy), seed: 3)
        XCTAssertEqual(engine.advice?.row, 0)
        while engine.outcome == nil { engine.advance(by: 0.5) }
        XCTAssertNil(engine.advice)
    }
}
