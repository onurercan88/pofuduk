import XCTest
@testable import PofudukCore

/// Points and the reset rule.
final class QuizRulesTests: XCTestCase {
    private typealias F = QuizFixtures

    func testPointsPerLevelAndMaximum() {
        XCTAssertEqual(QuizDifficulty.allCases.map(QuizScoringEngine.points), [100, 200, 400, 800, 2000])
        XCTAssertEqual(QuizScoringEngine.maximumScore, 7100)
        XCTAssertEqual(QuizDifficulty.questionsInGame, 15)
        XCTAssertEqual(QuizDifficulty.bankSize, 165)
        XCTAssertEqual(QuizDifficulty.allCases.flatMap { Array($0.questionNumbers) }, Array(1...15))
    }

    func testAPerfectGameEarns7100AndPointsAreAddedAtOnce() {
        var session = F.session()
        var scores: [Int] = []
        for i in 0..<15 {
            _ = session.questionAppeared(at: F.at(TimeInterval(i * 10)))
            _ = session.answer(session.current.correctOptionId, at: F.at(TimeInterval(i * 10 + 3)))
            scores.append(session.score)
            session.advance()
        }
        XCTAssertEqual(scores, [100, 200, 300, 500, 700, 900, 1100, 1500, 1900, 2300, 2700, 3500, 4300, 5100, 7100])
        XCTAssertEqual(session.phase, .completed)
        XCTAssertEqual(session.result, QuizResult(outcome: .success, score: 7100, correctCount: 15, duration: 143,
                                                  jokerUsed: false, questionNumber: 15))
        XCTAssertEqual(session.result?.percentage, 100)
    }

    func testTheJokerDoesNotChangeThePoints() {
        var (session, time) = F.session(answered: 3)
        var random = QuizRandom(seed: 7)
        _ = session.useJoker(at: F.at(time + 1), using: &random)
        XCTAssertEqual(session.score, 300)
        _ = session.answer(session.current.correctOptionId, at: F.at(time + 2))
        XCTAssertEqual(session.score, 500)
    }

    private func checkReset(atQuestion number: Int, file: StaticString = #filePath, line: UInt = #line) {
        var (session, time) = F.session(answered: number - 1)
        XCTAssertEqual(session.number, number, file: file, line: line)
        var random = QuizRandom(seed: 3)
        _ = session.useJoker(at: F.at(time + 1), using: &random)
        let id = session.current.id
        let events = session.answer(F.wrongOption(in: session), at: F.at(time + 2))

        XCTAssertEqual(events.first, .answeredWrongly(id: id), file: file, line: line)
        XCTAssertEqual(session.phase, .failed, file: file, line: line)
        XCTAssertEqual(session.score, 0, file: file, line: line)
        XCTAssertEqual(session.result?.score, 0, file: file, line: line)
        XCTAssertEqual(session.result?.correctCount, number - 1, file: file, line: line)
        XCTAssertEqual(session.result?.questionNumber, number, file: file, line: line)
        // The game is over: nothing else is accepted.
        XCTAssertTrue(session.answer(session.current.correctOptionId, at: F.at(time + 3)).isEmpty, file: file, line: line)
        XCTAssertTrue(session.tick(at: F.at(time + 999)).isEmpty, file: file, line: line)
        session.advance()
        XCTAssertEqual(session.phase, .failed, file: file, line: line)
        XCTAssertEqual(session.number, number, file: file, line: line)

        // Playing again: question 1, another 15 questions, the joker is back.
        let seen = session.questions.prefix(number).map(\.id)
        let again = F.session(seed: 99, seen: Array(seen))
        XCTAssertEqual(again.number, 1, file: file, line: line)
        XCTAssertEqual(again.score, 0, file: file, line: line)
        XCTAssertFalse(again.jokerUsed, file: file, line: line)
        XCTAssertNotEqual(again.questions.map(\.id), session.questions.map(\.id), file: file, line: line)
        XCTAssertTrue(Set(again.questions.map(\.id)).isDisjoint(with: seen), file: file, line: line)
    }

    func testWrongAnswerOnTheFirstQuestion() { checkReset(atQuestion: 1) }
    func testWrongAnswerOnTheTenthQuestion() { checkReset(atQuestion: 10) }
    func testWrongAnswerOnTheFinal() { checkReset(atQuestion: 15) }

    func testTimingOutLaterAlsoClearsTheScore() {
        var (session, time) = F.session(answered: 9)
        XCTAssertGreaterThan(session.score, 0)
        _ = session.tick(at: F.at(time + 70))
        XCTAssertEqual(session.score, 0)
        XCTAssertEqual(session.result?.outcome, .timedOut)
    }

    func testPercentage() {
        XCTAssertEqual(QuizScoringEngine.percentage(correct: 0), 0)
        XCTAssertEqual(QuizScoringEngine.percentage(correct: 7), 47)
        XCTAssertEqual(QuizScoringEngine.percentage(correct: 15), 100)
    }
}
