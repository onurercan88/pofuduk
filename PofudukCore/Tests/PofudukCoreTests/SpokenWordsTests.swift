import XCTest
@testable import PofudukCore

/// `SpokenWords` against the answers of its reference, `tools/voice/spoken_words.py`. The Kotlin twin reads a copy of the same file.
final class SpokenWordsTests: XCTestCase {
    private struct Case: Decodable { let sentence: String; let text: String; let words: [[Int]] }

    static let letters = Set(" !\"%&'(),-./:;?abcdefghijklmnopqrstuvwxyzçöüğış".unicodeScalars)

    private func assertReadable(_ s: SpokenWordsText, file: StaticString = #filePath, line: UInt = #line) {
        guard !s.text.isEmpty else { return XCTAssertTrue(s.words.isEmpty, s.subtitle, file: file, line: line) }
        let problems = [
            s.text.unicodeScalars.allSatisfy(Self.letters.contains) ? nil : "letters",
            s.text.trimmingCharacters(in: CharacterSet(charactersIn: "\"')")).last.map { ".!?".contains($0) } == true ? nil : "end",
            s.text.components(separatedBy: " ") == s.words.map(\.text) ? nil : "words",
            s.words.allSatisfy { $0.text.contains(where: \.isLetter) } ? nil : "a word without a letter",
            s.words.allSatisfy { (s.text as NSString).substring(with: NSRange(location: $0.spoken.location, length: $0.spoken.length)) == $0.text }
                ? nil : "spoken range",
            s.words.allSatisfy {
                $0.subtitle.location >= 0 && $0.subtitle.length > 0
                    && $0.subtitle.location + $0.subtitle.length <= (s.subtitle as NSString).length
            } ? nil : "subtitle range",
        ].compactMap { $0 }
        XCTAssertEqual(problems, [], "\(s.subtitle) → \(s.text)", file: file, line: line)
    }

    func testReferenceCases() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tools/voice/golden/spoken-cases.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("No reference file at \(file.path)") }
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(cases.count, 500)
        for c in cases {
            let s = SpokenWords.spoken(c.sentence)
            XCTAssertEqual(s.text, c.text, c.sentence)
            XCTAssertEqual(s.words.map { [$0.subtitle.location, $0.subtitle.length] }, c.words, c.sentence)
            assertReadable(s)
        }
    }

    func testEachWordPointsAtItsSubtitlePiece() {
        func pieces(_ sentence: String) -> [String] {
            let s = SpokenWords.spoken(sentence)
            return s.words.map {
                $0.text + "=" + (sentence as NSString).substring(with: NSRange(location: $0.subtitle.location, length: $0.subtitle.length))
            }
        }
        XCTAssertEqual(pieces("Saat 07.00'ye kadar UV indeksi 7."),
                       ["saat=Saat", "yediye=07.00'ye", "kadar=kadar", "ultraviyole=UV", "indeksi=indeksi", "yedi.=7"])
        XCTAssertEqual(pieces("Schalke 04 ile Bodrum FK"),
                       ["şalke=Schalke", "sıfır=04", "dört=04", "ile=ile", "bodrum=Bodrum", "fe=FK", "ke.=FK"])
        XCTAssertEqual(pieces("12 km/sa'ye çıkar").first, "saatte=12 km/sa'ye")
    }

    func testEmojiAreSilent() {
        XCTAssertEqual(SpokenWords.spoken("İyi günler! \u{2600}\u{FE0F}").text, "iyi günler!")
        XCTAssertEqual(SpokenWords.spoken("\u{1F4A8}"), SpokenWordsText(subtitle: "\u{1F4A8}", text: "", words: []))
        XCTAssertEqual(SpokenWords.spoken("").text, "")
    }

    func testNumbers() {
        XCTAssertEqual(TurkishNumbers.cardinal("1000"), "bin")
        XCTAssertEqual(TurkishNumbers.cardinal("101001"), "yüz bir bin bir")
        XCTAssertEqual(TurkishNumbers.cardinal("999999999999"),
                       "dokuz yüz doksan dokuz milyar dokuz yüz doksan dokuz milyon dokuz yüz doksan dokuz bin dokuz yüz doksan dokuz")
        XCTAssertEqual(TurkishNumbers.cardinal("1000000000000"), "bir" + String(repeating: " sıfır", count: 12))
        XCTAssertEqual(TurkishNumbers.ordinal("24"), "yirmi dördüncü")
    }

    /// Everything the app can say, not only the examples: quiz, clubs, stadiums and the game world.
    func testAppTextsStayReadable() throws {
        var texts = ClubCatalog.bundled.clubs.flatMap { ["\($0.name) kendi evinde.", "Stat \($0.stadium.name)."] }
        texts += SkyWorldTexts.allSpoken
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Pofuduk/Features/Quiz/Resources")
        if FileManager.default.fileExists(atPath: folder.path) {
            let bank = try MeteorologyQuestionBank.load { level in
                try Data(contentsOf: folder.appendingPathComponent(level.resourceName + ".json"))
            }
            texts += QuizDifficulty.allCases.flatMap(bank.questions).flatMap { [$0.question, $0.explanation] + $0.options.map(\.text) }
        }
        XCTAssertGreaterThan(texts.count, 1_000)
        for text in texts {
            let s = SpokenWords.spoken(text)
            XCTAssertFalse(s.text.isEmpty, text)
            assertReadable(s)
        }
    }
}
