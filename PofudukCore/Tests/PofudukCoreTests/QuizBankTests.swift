import XCTest
@testable import PofudukCore

/// The question files that ship with the app.
final class QuizBankTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Pofuduk/Features/Quiz/Resources")

    private func loadBank() throws -> MeteorologyQuestionBank {
        try MeteorologyQuestionBank.load { level in
            try Data(contentsOf: Self.folder.appendingPathComponent("\(level.resourceName).json"))
        }
    }

    private func allQuestions() throws -> [QuizQuestion] {
        let bank = try loadBank()
        return QuizDifficulty.allCases.flatMap { bank.questions(for: $0) }
    }

    func testPoolSizes() throws {
        let bank = try loadBank()
        XCTAssertEqual(QuizDifficulty.allCases.map { bank.questions(for: $0).count }, [50, 40, 35, 25, 15])
        XCTAssertEqual(bank.count, 165)
    }

    func testEveryQuestionIsComplete() throws {
        let questions = try allQuestions()
        XCTAssertEqual(MeteorologyQuestionBank.problems(in: questions), [])
        XCTAssertEqual(Set(questions.map(\.id)).count, 165)
        XCTAssertEqual(Set(questions.map(\.question)).count, 165, "no question is asked twice")
        for q in questions {
            XCTAssertEqual(q.options.count, 4, q.id)
            XCTAssertEqual(Set(q.options.map(\.id)).count, 4, q.id)
            XCTAssertEqual(q.options.filter { $0.id == q.correctOptionId }.count, 1, q.id)
            XCTAssertFalse(q.explanation.isEmpty, q.id)
            XCTAssertFalse(q.sourceName.isEmpty, q.id)
            XCTAssertFalse(q.topic.isEmpty, q.id)
        }
    }

    func testSourcesAreOnTheAgreedSites() throws {
        let sites = ["wmo.int", "noaa.gov", "weather.gov", "nasa.gov", "ucar.edu", "metoffice.gov.uk", "mgm.gov.tr",
                     "ecmwf.int", "eumetsat.int"]
        for q in try allQuestions() {
            let host = try XCTUnwrap(q.sourceLink?.host, q.id)
            XCTAssertTrue(sites.contains { host == $0 || host.hasSuffix("." + $0) }, "\(q.id): \(host)")
        }
    }

    /// The system voice reads a bare "kar" (snow) as "kâr" (profit), so it always gets a snow word after it.
    func testSnowIsNeverSaidAsProfit() throws {
        var texts = [QuizTexts.cardSubtitle, QuizTexts.timeoutMessage, QuizTexts.wrongMessage, QuizTexts.jokerMessage,
                     QuizTexts.successMessage]
        for q in try allQuestions() {
            texts += QuizTexts.spokenQuestion(number: 1, question: q, options: q.options)
            texts += [QuizTexts.spokenCorrectAnswer(q), q.explanation]
        }
        let bare = try NSRegularExpression(pattern: #"(?<!\p{L})[Kk]ar(?!\p{L})(?:\s+(\p{L}+))?"#)
        let inflected = try NSRegularExpression(
            pattern: #"(?<!\p{L})[Kk](?:arın|arı|arla|arda|ardan|arlar|arları|arların|arlarla|âr)(?!\p{L})"#)
        let snowWords = ["yağ", "tane", "kristal", "örtü", "fırtına", "suyu"]
        for text in texts {
            let spoken = SpeechTextNormalizer.spoken(text).text as NSString
            let all = NSRange(location: 0, length: spoken.length)
            for match in bare.matches(in: spoken as String, range: all) {
                let next = match.range(at: 1).location == NSNotFound ? "" : spoken.substring(with: match.range(at: 1))
                XCTAssertTrue(snowWords.contains { next.hasPrefix($0) }, "bare 'kar' in: \(text)")
            }
            XCTAssertNil(inflected.firstMatch(in: spoken as String, range: all), "snow form the voice may misread: \(text)")
        }
    }
}
