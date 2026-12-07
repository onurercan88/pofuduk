import XCTest
@testable import PofudukCore

/// Choosing the questions, the order of a game, and what is remembered about it.
final class QuizFlowTests: XCTestCase {
    private typealias F = QuizFixtures
    private let engine = MeteorologyQuizEngine(bank: QuizFixtures.bank())

    func testAGameHasFifteenDifferentQuestionsInLevelOrder() {
        for seed in 0..<50 {
            var random = QuizRandom(seed: UInt64(seed))
            let questions = engine.makeGame(seen: [], using: &random).questions
            XCTAssertEqual(questions.count, 15)
            XCTAssertEqual(Set(questions.map(\.id)).count, 15)
            XCTAssertEqual(questions.map(\.difficultyLevel),
                           [.veryEasy, .veryEasy, .veryEasy, .easy, .easy, .easy, .easy,
                            .medium, .medium, .medium, .medium, .hard, .hard, .hard, .final])
        }
    }

    func testOptionsAreShuffledAndTheRightOneStaysRight() {
        var positions = Set<Int>()
        for seed in 0..<40 {
            var random = QuizRandom(seed: UInt64(seed))
            for question in engine.makeGame(seen: [], using: &random).questions {
                XCTAssertEqual(Set(question.options.map(\.id)), ["a", "b", "c", "d"])
                XCTAssertEqual(question.correctAnswer?.text, "Seçenek b")
                positions.insert(question.options.firstIndex { $0.id == question.correctOptionId }!)
            }
        }
        XCTAssertEqual(positions, [0, 1, 2, 3])
    }

    func testQuestionsAskedBeforeDoNotComeBackWhileThereAreNewOnes() {
        var seen: [String] = []
        var random = QuizRandom(seed: 11)
        // 8 games: the most every level can fill without repeating (medium 35 / 4, hard 25 / 3).
        for game in 1...8 {
            let plan = engine.makeGame(seen: seen, using: &random)
            XCTAssertTrue(plan.forgottenIds.isEmpty, "game \(game)")
            XCTAssertTrue(Set(plan.questions.map(\.id)).isDisjoint(with: seen), "game \(game)")
            seen += plan.questions.map(\.id)
        }
    }

    func testAnExhaustedLevelStartsAgainWithoutTheLatestOnes() {
        var seen: [String] = []
        var random = QuizRandom(seed: 12)
        var finals: [String] = []
        for _ in 1...60 {
            let plan = engine.makeGame(seen: seen, using: &random)
            XCTAssertEqual(Set(plan.questions.map(\.id)).count, 15)
            seen.removeAll { plan.forgottenIds.contains($0) }
            for question in plan.questions {
                seen.removeAll { $0 == question.id }
                seen.append(question.id)
            }
            finals.append(plan.questions[14].id)
        }
        XCTAssertEqual(Set(finals.prefix(15)).count, 15)
        // No final question returns within the next three games.
        for (i, id) in finals.enumerated().dropFirst(3) {
            XCTAssertFalse(finals[(i - 3)..<i].contains(id), "game \(i + 1)")
        }
    }

    func testTheLastUnseenQuestionIsUsedBeforeALevelStartsAgain() {
        let finals = engine.bank.questions(for: .final).map(\.id)
        var random = QuizRandom(seed: 13)
        let plan = engine.makeGame(seen: Array(finals.dropLast()), using: &random)
        XCTAssertEqual(plan.questions[14].id, finals.last)
        XCTAssertTrue(plan.forgottenIds.isEmpty)
    }

    func testAnAnswerCountsOnlyOnce() {
        var session = F.session()
        _ = session.questionAppeared(at: F.at(0))
        XCTAssertFalse(session.answer(session.current.correctOptionId, at: F.at(1)).isEmpty)
        XCTAssertTrue(session.answer(session.current.correctOptionId, at: F.at(1)).isEmpty)
        XCTAssertTrue(session.answer("a", at: F.at(2)).isEmpty)
        XCTAssertEqual(session.score, 100)
        XCTAssertEqual(session.correctCount, 1)
        XCTAssertEqual(session.phase, .correct(points: 100), "the explanation comes before the next question")
        XCTAssertEqual(session.number, 1)
    }

    func testTheFinalAndTheSuccessScreen() {
        var (session, time) = F.session(answered: 14)
        XCTAssertTrue(session.isFinalQuestion)
        XCTAssertEqual(session.timer.limit, 120)
        let events = session.answer(session.current.correctOptionId, at: F.at(time + 30))
        XCTAssertEqual(session.phase, .correct(points: 2000), "the final is celebrated before the result")
        guard case .finished(let result)? = events.last else { return XCTFail("no result") }
        XCTAssertTrue(result.isSuccess)
        session.advance()
        XCTAssertEqual(session.phase, .completed)

        let screen = QuizResultViewModel(result: result)
        XCTAssertEqual(screen.title, "Pofuduk'un Baş Meteoroloğu")
        XCTAssertEqual(screen.message, "İnanılmaz! Sen artık Pofuduk'un Baş Meteoroloğusun!")
        XCTAssertEqual(screen.rows.map(\.value), ["7.100 / 7.100", "15 / 15", "%100", "44 sn", "Kullanılmadı"])
    }

    func testTheFailureScreensShowZeroPoints() {
        var (session, time) = F.session(answered: 6)
        _ = session.answer(F.wrongOption(in: session), at: F.at(time + 1))
        let wrong = QuizResultViewModel(result: session.result!)
        XCTAssertEqual(wrong.scoreText, "0")
        XCTAssertEqual(wrong.message, "Ahh, bu kez olmadı! Doğru cevabı birlikte öğrenelim. Ama dikkat et, bütün turun puanı sıfırlandı!")
        XCTAssertEqual(wrong.rows[1].value, "6 / 15")

        var late = F.session()
        _ = late.questionAppeared(at: F.at(0))
        _ = late.tick(at: F.at(60))
        let timeout = QuizResultViewModel(result: late.result!)
        XCTAssertEqual(timeout.scoreText, "0")
        XCTAssertEqual(timeout.message, "Zaman doldu! Bu soruda biraz daha hızlı olmalıydın. Ama üzülme, yeni bir turda yeniden deneyebiliriz!")
    }

    func testHistoryKeepsTheCounts() {
        let manager = QuizHistoryManager(store: InMemoryQuizHistoryStore())
        var random = QuizRandom(seed: 6)

        // A won game with the joker.
        var won = F.session(seed: 20)
        for i in 0..<15 {
            let t = TimeInterval(i * 10)
            manager.record(won.questionAppeared(at: F.at(t)), at: F.at(t))
            if i == 4 { manager.record(won.useJoker(at: F.at(t + 1), using: &random), at: F.at(t + 1)) }
            manager.record(won.answer(won.current.correctOptionId, at: F.at(t + 2)), at: F.at(t + 2))
            won.advance()
        }
        // A game lost on question 2, then one that ran out of time.
        var lost = F.session(seed: 21)
        manager.record(lost.questionAppeared(at: F.at(200)), at: F.at(200))
        manager.record(lost.answer(lost.current.correctOptionId, at: F.at(201)), at: F.at(201))
        lost.advance()
        manager.record(lost.questionAppeared(at: F.at(202)), at: F.at(202))
        let wrongId = lost.current.id
        manager.record(lost.answer(F.wrongOption(in: lost), at: F.at(203)), at: F.at(203))
        var late = F.session(seed: 22)
        manager.record(late.questionAppeared(at: F.at(300)), at: F.at(300))
        let lateId = late.current.id
        manager.record(late.tick(at: F.at(330)), at: F.at(330))

        let history = manager.history
        XCTAssertEqual(history.completedGames, 3)
        XCTAssertEqual(history.successfulGames, 1)
        XCTAssertEqual(history.resetGames, 2)
        XCTAssertEqual(history.bestScore, 7100)
        XCTAssertEqual(history.totalCorrect, 16)
        XCTAssertEqual(history.totalWrong, 1)
        XCTAssertEqual(history.timedOutQuestions, 1)
        XCTAssertEqual(history.jokersUsed, 1)
        XCTAssertEqual(history.bestPercentage, 100)
        XCTAssertEqual(history.lastPlayedAt, F.at(330))
        XCTAssertEqual(history.missedQuestionIds, [lateId, wrongId])
        XCTAssertEqual(history.seenQuestionIds.last, lateId)

        manager.reset()
        XCTAssertEqual(manager.history, QuizHistory())
    }

    func testHistoryIsStoredOnTheDevice() {
        let suite = "QuizHistoryTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let manager = QuizHistoryManager(store: UserDefaultsQuizHistoryStore(defaults: defaults))
        manager.record([.questionShown(id: "x"), .answeredWrongly(id: "x")], at: F.at(0))
        let reloaded = QuizHistoryManager(store: UserDefaultsQuizHistoryStore(defaults: defaults)).history
        XCTAssertEqual(reloaded.totalWrong, 1)
        XCTAssertEqual(reloaded.missedQuestionIds, ["x"])
        manager.forget(["x"])
        XCTAssertTrue(manager.history.seenQuestionIds.isEmpty)
        manager.reset()
        XCTAssertEqual(manager.history, QuizHistory())
        defaults.removePersistentDomain(forName: suite)
    }

    func testBrokenQuestionsAreRefused() {
        var noRight = F.question(.final, 1)
        noRight = QuizQuestion(id: noRight.id, difficultyLevel: .final, topic: noRight.topic, question: noRight.question,
                               options: noRight.options, correctOptionId: "z", explanation: noRight.explanation,
                               sourceName: noRight.sourceName, sourceURL: "ftp://x")
        let problems = MeteorologyQuestionBank.problems(in: [noRight, noRight])
        XCTAssertTrue(problems.contains { $0.hasSuffix("duplicate id") })
        XCTAssertTrue(problems.contains { $0.hasSuffix("needs exactly one correct option") })
        XCTAssertTrue(problems.contains { $0.hasSuffix("source is not a web address") })
        XCTAssertThrowsError(try MeteorologyQuestionBank(questions: [noRight]))
    }

    func testTexts() {
        XCTAssertEqual(QuizTexts.number(100), "100")
        XCTAssertEqual(QuizTexts.number(2000), "2.000")
        XCTAssertEqual(QuizTexts.number(7100), "7.100")
        XCTAssertEqual(QuizTexts.duration(252), "4 dk 12 sn")
        XCTAssertEqual(QuizTexts.spokenQuestion(number: 4, question: F.question(.easy, 1),
                                                options: [QuizAnswer(id: "a", text: "Sis")]),
                       ["Soru 4.", "Soru 1?", "A şıkkı: Sis."])
    }
}
