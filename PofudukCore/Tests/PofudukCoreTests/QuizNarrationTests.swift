import XCTest
@testable import PofudukCore

/// What is read aloud is marked on the words already on screen.
final class QuizNarrationTests: XCTestCase {
    private let question = QuizQuestion(
        id: "q", difficultyLevel: .easy, topic: "Bulutlar", question: "Sis nedir?",
        options: [QuizAnswer(id: "a", text: "Yere yakın bulut"), QuizAnswer(id: "b", text: "Duman")],
        correctOptionId: "a", explanation: "Sis bir buluttur. Yere değer.", sourceName: "WMO",
        sourceURL: "https://wmo.int")

    private func marked(_ line: QuizSpokenLine, word: String, in shown: String) -> String? {
        let found = (line.text as NSString).range(of: word)
        guard found.location != NSNotFound,
              let range = line.mark(TextRange(location: found.location, length: found.length), in: shown)
        else { return nil }
        return (shown as NSString).substring(with: NSRange(location: range.location, length: range.length))
    }

    func testOptionWordsAreMarkedInTheOption() {
        let lines = QuizNarration.question(number: 1, question: question, options: question.options)
        XCTAssertEqual(lines.map(\.place), [.nowhere, .question, .option("a"), .option("b")])
        XCTAssertEqual(marked(lines[1], word: "nedir?", in: question.question), "nedir?")
        XCTAssertNil(marked(lines[2], word: "şıkkı:", in: "Yere yakın bulut"), "the lead-in is not on screen")
        XCTAssertEqual(marked(lines[2], word: "Yere", in: "Yere yakın bulut"), "Yere")
        XCTAssertEqual(marked(lines[2], word: "bulut.", in: "Yere yakın bulut"), "bulut", "without the added full stop")
    }

    func testALostRoundMarksMessageAnswerAndExplanation() {
        let message = QuizTexts.timeoutMessage
        let lines = QuizNarration.failure(message: message, question: question)
        XCTAssertEqual(lines.map(\.place),
                       [.message, .message, .message, .option("a"), .explanation, .explanation])
        XCTAssertEqual(marked(lines[2], word: "üzülme,", in: message), "üzülme,")
        XCTAssertEqual(marked(lines[3], word: "yakın", in: "Yere yakın bulut"), "yakın")
        XCTAssertEqual(marked(lines[5], word: "değer.", in: question.explanation), "değer.")
    }

    func testARightAnswerMarksTheExplanation() {
        let lines = QuizNarration.correct(points: 200, isChampion: false, question: question)
        XCTAssertEqual(lines.map(\.place), [.nowhere, .explanation, .explanation])
        let champion = QuizNarration.correct(points: 2000, isChampion: true, question: question)
        XCTAssertEqual(champion.first, QuizSpokenLine(QuizTexts.successMessage, at: .message))
    }

    /// Every shipped question: each sentence placed on screen really is there, at its offset.
    func testEveryShippedSentenceIsFoundOnScreen() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Pofuduk/Features/Quiz/Resources")
        let bank = try MeteorologyQuestionBank.load { level in
            try Data(contentsOf: folder.appendingPathComponent("\(level.resourceName).json"))
        }
        for q in QuizDifficulty.allCases.flatMap({ bank.questions(for: $0) }) {
            let lines = QuizNarration.question(number: 1, question: q, options: q.options)
                + QuizNarration.failure(message: QuizTexts.wrongMessage, question: q)
            for line in lines {
                let shown: String
                switch line.place {
                case .nowhere: continue
                case .question: shown = q.question
                case .option(let id): shown = try XCTUnwrap(q.options.first { $0.id == id }?.text, q.id)
                case .message: shown = QuizTexts.wrongMessage
                case .explanation: shown = q.explanation
                }
                let all = TextRange(location: 0, length: line.text.utf16.count)
                let range = try XCTUnwrap(line.mark(all, in: shown), q.id)
                let there = (shown as NSString).substring(with: NSRange(location: range.location, length: range.length))
                XCTAssertTrue(line.text.contains(there), "\(q.id): \(line.text) / \(there)")
                XCTAssertGreaterThanOrEqual(range.length, line.text.utf16.count + min(0, line.offset) - 1,
                                            "\(q.id): the whole sentence is marked, but for an added full stop")
            }
        }
    }
}
