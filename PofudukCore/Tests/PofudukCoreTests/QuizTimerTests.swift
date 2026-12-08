import XCTest
@testable import PofudukCore

final class QuizTimerTests: XCTestCase {
    private typealias F = QuizFixtures

    func testTimeLimitsPerLevel() {
        XCTAssertEqual(QuizDifficulty.allCases.map(\.timeLimit), [30, 45, 70, 90, 120])
    }

    func testEveryQuestionOfAGameGetsItsLevelsTime() {
        var session = F.session()
        var limits: [TimeInterval] = []
        for i in 0..<15 {
            let t = TimeInterval(i * 5)
            _ = session.questionAppeared(at: F.at(t))
            limits.append(session.timer.limit)
            XCTAssertEqual(session.timer.remainingSeconds(at: F.at(t)), Int(session.timer.limit), "question \(i + 1)")
            _ = session.answer(session.current.correctOptionId, at: F.at(t + 2))
            session.advance()
        }
        XCTAssertEqual(limits, [30, 30, 30, 45, 45, 45, 45, 70, 70, 70, 70, 90, 90, 90, 120])
    }

    func testCountdownStartsOnlyWhenTheQuestionAppears() {
        var session = F.session()
        XCTAssertFalse(session.timer.isRunning)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(500)), 30)
        XCTAssertTrue(session.answer(session.current.correctOptionId, at: F.at(1)).isEmpty, "not on screen yet")
        _ = session.questionAppeared(at: F.at(100))
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(110)), 20)
    }

    func testRedrawingDoesNotRestartTheCountdown() {
        var session = F.session()
        XCTAssertEqual(session.questionAppeared(at: F.at(0)), [.questionShown(id: session.current.id)])
        XCTAssertTrue(session.questionAppeared(at: F.at(20)).isEmpty)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(25)), 5)
    }

    func testAnsweringStopsTheCountdown() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        _ = session.answer(session.current.correctOptionId, at: F.at(12))
        XCTAssertFalse(session.timer.isRunning)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(1000)), 18)
        XCTAssertTrue(session.tick(at: F.at(1000)).isEmpty, "an answered question cannot time out")
        XCTAssertEqual(session.phase, .correct(points: 100))
    }

    func testRunningOutOfTimeFailsTheGame() {
        var session = F.session()
        let id = session.current.id
        _ = session.questionAppeared(at: F.at(0))
        XCTAssertTrue(session.tick(at: F.at(29.9)).isEmpty)
        let events = session.tick(at: F.at(30))
        XCTAssertEqual(events.first, .timedOut(id: id))
        XCTAssertEqual(session.phase, .failed)
        XCTAssertEqual(session.result?.outcome, .timedOut)
        XCTAssertEqual(session.score, 0)
        XCTAssertFalse(session.expiredWhileAway)
    }

    func testAnAnswerAfterTheDeadlineIsATimeout() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        _ = session.answer(session.current.correctOptionId, at: F.at(30.5))
        XCTAssertEqual(session.result?.outcome, .timedOut)
        XCTAssertEqual(session.score, 0)
    }

    func testTimeInTheBackgroundCounts() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        session.appDidLeave(at: F.at(5))
        XCTAssertTrue(session.appDidReturn(at: F.at(20)).isEmpty)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(20)), 10)
        XCTAssertEqual(session.phase, .asking)
    }

    func testExpiringInTheBackgroundIsReported() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        session.appDidLeave(at: F.at(5))
        let events = session.appDidReturn(at: F.at(600))
        XCTAssertEqual(events.first, .timedOut(id: session.current.id))
        XCTAssertTrue(session.expiredWhileAway)
        XCTAssertEqual(session.result?.outcome, .timedOut)
        // The game ended at the deadline, not when the player came back.
        XCTAssertEqual(session.result?.duration, 30)
    }

    func testTheCountdownNoticingFirstStillReportsTheBackground() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        session.appDidLeave(at: F.at(5))
        _ = session.tick(at: F.at(90))
        XCTAssertTrue(session.expiredWhileAway)
        // A return in time is not remembered against the next expiry.
        var other = F.session()
        _ = other.questionAppeared(at: F.at(0))
        other.appDidLeave(at: F.at(5))
        _ = other.appDidReturn(at: F.at(10))
        _ = other.tick(at: F.at(31))
        XCTAssertFalse(other.expiredWhileAway)
    }

    func testAQuestionBeingReadWaitsForTheReadingToEnd() {
        var session = F.session()
        session.startCountdown(at: F.at(0))
        XCTAssertFalse(session.timer.isRunning, "not on screen yet")
        XCTAssertEqual(session.questionAppeared(at: F.at(0), beingRead: true), [.questionShown(id: session.current.id)])
        XCTAssertTrue(session.isCountdownWaiting)
        XCTAssertTrue(session.tick(at: F.at(300)).isEmpty)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(300)), 30)

        session.startCountdown(at: F.at(300))
        session.startCountdown(at: F.at(320))
        XCTAssertFalse(session.isCountdownWaiting)
        XCTAssertEqual(session.timer.remainingSeconds(at: F.at(325)), 5, "started once, when the reading ended")
    }

    func testAnsweringOrTheJokerEndsTheWait() {
        var answered = F.session()
        _ = answered.questionAppeared(at: F.at(0), beingRead: true)
        _ = answered.answer(answered.current.correctOptionId, at: F.at(4))
        XCTAssertEqual(answered.phase, .correct(points: 100))
        answered.advance()
        XCTAssertFalse(answered.isCountdownWaiting, "the next question is not on screen yet")
        _ = answered.questionAppeared(at: F.at(6), beingRead: true)
        XCTAssertTrue(answered.isCountdownWaiting)

        var helped = F.session()
        _ = helped.questionAppeared(at: F.at(0), beingRead: true)
        XCTAssertTrue(helped.canUseJoker)
        var random = QuizRandom(seed: 1)
        XCTAssertEqual(helped.useJoker(at: F.at(8), using: &random), [.jokerUsed])
        XCTAssertEqual(helped.timer.remainingSeconds(at: F.at(18)), 20)
    }

    /// Otherwise the reading would be free time to look the answer up in another app.
    func testLeavingDuringTheReadingStartsTheCountdown() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0), beingRead: true)
        session.appDidLeave(at: F.at(3))
        _ = session.appDidReturn(at: F.at(60))
        XCTAssertEqual(session.result?.outcome, .timedOut)
        XCTAssertTrue(session.expiredWhileAway)
    }

    func testUrgencySteps() {
        var timer = QuizTimerEngine(limit: 45)
        timer.start(at: F.at(0))
        XCTAssertEqual(timer.urgency(at: F.at(0)), .calm)
        XCTAssertEqual(timer.urgency(at: F.at(23)), .halfway)
        XCTAssertEqual(timer.urgency(at: F.at(34.5)), .halfway)
        XCTAssertEqual(timer.urgency(at: F.at(35)), .attention)
        XCTAssertEqual(timer.urgency(at: F.at(40)), .critical)
        XCTAssertEqual(timer.fractionRemaining(at: F.at(9)), 0.8, accuracy: 0.0001)
    }
}
