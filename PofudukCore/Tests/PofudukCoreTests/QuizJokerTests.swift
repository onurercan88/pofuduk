import XCTest
@testable import PofudukCore

final class QuizJokerTests: XCTestCase {
    private typealias F = QuizFixtures

    private func checkJoker(atQuestion number: Int, file: StaticString = #filePath, line: UInt = #line) {
        var (session, time) = F.session(answered: number - 1)
        var random = QuizRandom(seed: 5)
        XCTAssertTrue(session.canUseJoker, file: file, line: line)
        let before = session.timer
        let events = session.useJoker(at: F.at(time + 4), using: &random)

        XCTAssertEqual(events, [.jokerUsed], file: file, line: line)
        XCTAssertEqual(session.removedOptionIds.count, 2, file: file, line: line)
        XCTAssertFalse(session.removedOptionIds.contains(session.current.correctOptionId), file: file, line: line)
        XCTAssertEqual(session.visibleOptions.count, 2, file: file, line: line)
        XCTAssertTrue(session.visibleOptions.contains { $0.id == session.current.correctOptionId }, file: file, line: line)
        // The countdown neither stops nor gets longer.
        XCTAssertEqual(session.timer, before, file: file, line: line)
        XCTAssertTrue(session.timer.isRunning, file: file, line: line)
        // Once per game.
        XCTAssertFalse(session.canUseJoker, file: file, line: line)
        XCTAssertTrue(session.useJoker(at: F.at(time + 5), using: &random).isEmpty, file: file, line: line)
        // A removed option cannot be chosen.
        let removed = session.removedOptionIds.first!
        XCTAssertTrue(session.answer(removed, at: F.at(time + 5)).isEmpty, file: file, line: line)
        XCTAssertEqual(session.phase, .asking, file: file, line: line)
    }

    func testJokerOnTheFirstQuestion() { checkJoker(atQuestion: 1) }
    func testJokerOnAMiddleQuestion() { checkJoker(atQuestion: 8) }
    func testJokerOnTheFinal() { checkJoker(atQuestion: 15) }

    func testBothWrongOptionsCanBeTheOneThatStays() {
        let question = F.question(.easy, 1)
        var kept = Set<String>()
        for seed in 0..<60 {
            var random = QuizRandom(seed: UInt64(seed))
            let removed = FiftyFiftyJokerEngine.optionsToRemove(for: question, using: &random)
            kept.formUnion(Set(question.options.map(\.id)).subtracting(removed).subtracting([question.correctOptionId]))
        }
        XCTAssertEqual(kept, ["a", "c", "d"])
    }

    func testAnUnusedJokerStaysForLaterAndTheRemovedOptionsReturnOnTheNextQuestion() {
        var (session, time) = F.session(answered: 5)
        var random = QuizRandom(seed: 2)
        XCTAssertTrue(session.canUseJoker, "still unused after five questions")
        _ = session.useJoker(at: F.at(time + 1), using: &random)
        _ = session.answer(session.current.correctOptionId, at: F.at(time + 2))
        XCTAssertFalse(session.canUseJoker)
        session.advance()
        _ = session.questionAppeared(at: F.at(time + 3))
        XCTAssertEqual(session.visibleOptions.count, 4)
        XCTAssertFalse(session.canUseJoker)
        XCTAssertTrue(session.jokerUsed)
    }

    func testNoJokerAfterTimeIsUpOrAfterAWrongAnswer() {
        var session = F.session()
        var random = QuizRandom(seed: 2)
        _ = session.questionAppeared(at: F.at(0))
        XCTAssertTrue(session.useJoker(at: F.at(31), using: &random).isEmpty, "time is up, even before the tick")
        _ = session.tick(at: F.at(31))
        XCTAssertTrue(session.useJoker(at: F.at(31), using: &random).isEmpty)
        XCTAssertFalse(session.jokerUsed)

        var other = F.session()
        _ = other.questionAppeared(at: F.at(0))
        _ = other.answer(F.wrongOption(in: other), at: F.at(1))
        XCTAssertFalse(other.canUseJoker)
        XCTAssertTrue(other.useJoker(at: F.at(2), using: &random).isEmpty)
    }

    func testANewGameHasTheJokerAgain() {
        var (session, time) = F.session(answered: 0)
        var random = QuizRandom(seed: 2)
        _ = session.useJoker(at: F.at(time + 1), using: &random)
        var next = F.session(seed: 4)
        _ = next.questionAppeared(at: F.at(100))
        XCTAssertTrue(next.canUseJoker)
    }
}
