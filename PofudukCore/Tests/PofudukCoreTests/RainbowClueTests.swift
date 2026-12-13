import XCTest
@testable import PofudukCore

/// The logic puzzle's clues: always exactly one answer, nothing to spare, said in good Turkish.
final class RainbowClueTests: XCTestCase {
    func testEveryPuzzleHasExactlyOneAnswerAndNoSpareClue() {
        for count in 3...5 {
            for seed in 0..<150 {
                var random = QuizRandom(seed: UInt64(seed))
                let solution = Array(RainbowColor.allCases.shuffled(using: &random).prefix(count))
                let clues = RainbowClueMaker.clues(for: solution, using: &random)
                let fitting = RainbowClueMaker.orders(of: solution).filter { row in clues.allSatisfy { $0.holds(in: row) } }
                XCTAssertEqual(fitting, [solution], "\(count) items, seed \(seed): \(clues.map(\.text))")
                XCTAssertLessThanOrEqual(clues.count, RainbowClueMaker.limit(count), "\(count) items, seed \(seed): \(clues.map(\.text))")
                XCTAssertLessThanOrEqual(clues.filter(\.isEnd).count, 1)
                XCTAssertLessThanOrEqual(clues.filter(\.isBeside).count, 1)
                for clue in clues {
                    let without = clues.filter { $0 != clue }
                    let still = RainbowClueMaker.orders(of: solution).filter { row in without.allSatisfy { $0.holds(in: row) } }
                    XCTAssertGreaterThan(still.count, 1, "spare: \(clue.text)")
                }
            }
        }
    }

    func testTheCluesAreSaidInWords() {
        XCTAssertEqual(RainbowClue.first(.red).text, "Kırmızı en solda.")
        XCTAssertEqual(RainbowClue.last(.violet).text, "Mor en sağda.")
        XCTAssertEqual(RainbowClue.rightBefore(.yellow, .green).text, "Sarı, yeşilin hemen solunda.")
        XCTAssertEqual(RainbowClue.before(.violet, .blue).text, "Mor, mavinin solunda bir yerde.")
        XCTAssertEqual(RainbowClue.apart(.orange, .indigo).text, "Turuncu ile lacivert yan yana değil.")
    }

    func testEveryColourHasItsOwnNameAndShape() {
        XCTAssertEqual(Set(RainbowColor.allCases.map(\.name)).count, 7)
        XCTAssertEqual(Set(RainbowColor.allCases.map(\.shapeName)).count, 7)
        XCTAssertEqual(RainbowColor.allCases.first, .red, "red is the outer band")
        XCTAssertEqual(RainbowColor.allCases.last, .violet)
    }
}
