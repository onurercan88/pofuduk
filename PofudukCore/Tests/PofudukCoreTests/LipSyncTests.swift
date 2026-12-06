import XCTest
@testable import PofudukCore

final class LipSyncTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func cue(_ word: String, rate: Double = 1) -> SpokenWordCue {
        SpokenWordCue(word: word, startedAt: start, rateMultiplier: rate)
    }

    private func keys(_ word: String, rate: Double = 1) -> [(time: Double, pose: MouthPose)] {
        let cue = cue(word, rate: rate)
        let letters = LipSync.letters(in: word)
        return LipSync.keyframes(for: LipSync.segments(for: letters),
                                 duration: Double(letters.count) * cue.secondsPerLetter,
                                 tail: 2 * cue.secondsPerLetter)
    }

    /// The pose in the middle of the word's `index`-th sound (counting sounds, not letters).
    private func pose(_ word: String, atSound index: Int, rate: Double = 1) -> MouthPose {
        LipSync.pose(for: cue(word, rate: rate), at: start.addingTimeInterval(keys(word, rate: rate)[index + 1].time))
    }

    private func pose(_ word: String, atLetter position: Double) -> MouthPose {
        let cue = cue(word)
        return LipSync.pose(for: cue, at: start.addingTimeInterval(position * cue.secondsPerLetter))
    }

    func testVowelsOpenAndLipConsonantsClose() {
        // "mama": m a m a
        XCTAssertEqual(pose("mama", atSound: 0).open, 0, accuracy: 1e-9)
        XCTAssertEqual(pose("mama", atSound: 1).open, 1, accuracy: 1e-9)
        XCTAssertEqual(pose("mama", atSound: 2).open, 0, accuracy: 1e-9)
        XCTAssertEqual(pose("mama", atSound: 3).open, 1, accuracy: 1e-9)
    }

    func testRoundVowels() {
        XCTAssertEqual(pose("o", atSound: 0).round, 1, accuracy: 1e-9)
        XCTAssertEqual(pose("i", atSound: 0).round, 0, accuracy: 1e-9)
        // Turkish lowercasing: "I" is "ı", "İ" is "i" — both spread.
        XCTAssertEqual(pose("UZUN", atSound: 0).round, 1, accuracy: 1e-9)
        let izmir = pose("İZMİR", atSound: 0)
        XCTAssertEqual(izmir.open, LipSync.pose(for: Character("i")).open, accuracy: 1e-9)
        XCTAssertEqual(izmir.round, LipSync.pose(for: Character("i")).round, accuracy: 1e-9)
    }

    func testMouthClosesAfterTheWord() {
        XCTAssertEqual(pose("a", atLetter: 5), .rest)
        XCTAssertGreaterThan(pose("a", atLetter: 1.5).open, MouthPose.rest.open)
    }

    func testMouthMovesSmoothlyBetweenSounds() {
        // "am": a (wide) then m (closed); halfway between their middles it is neither.
        let k = keys("am")
        let middle = (k[1].time + k[2].time) / 2
        let open = LipSync.pose(for: cue("am"), at: start.addingTimeInterval(middle)).open
        XCTAssertLessThan(open, 1)
        XCTAssertGreaterThan(open, 0)
    }

    func testFasterSpeechMovesFaster() {
        XCTAssertLessThan(cue("merhaba", rate: 1.25).secondsPerLetter, cue("merhaba").secondsPerLetter)
    }

    func testDigitsAndPunctuationAreIgnored() {
        XCTAssertEqual(pose("12,", atLetter: 0), .rest)
        XCTAssertEqual(pose("a!", atSound: 0).open, 1, accuracy: 1e-9)
    }

    func testVowelsLastLongerThanConsonants() {
        let sounds = LipSync.segments(for: LipSync.letters(in: "tam"))
        XCTAssertEqual(sounds.count, 3)
        XCTAssertGreaterThan(sounds[1].weight, sounds[0].weight)
        XCTAssertEqual(sounds[0].weight, sounds[2].weight)
    }

    func testDoubledConsonantIsOneHeldSound() {
        let elli = LipSync.segments(for: LipSync.letters(in: "elli"))
        let eli = LipSync.segments(for: LipSync.letters(in: "eli"))
        XCTAssertEqual(elli.count, 3)   // e, ll, i
        XCTAssertGreaterThan(elli[1].weight, eli[1].weight)
    }

    func testSilentSoftGLengthensItsVowel() {
        let dag = LipSync.segments(for: LipSync.letters(in: "dağ"))
        let da = LipSync.segments(for: LipSync.letters(in: "da"))
        XCTAssertEqual(dag.count, 2)   // d, a — no sound of its own for ğ
        XCTAssertGreaterThan(dag[1].weight, da[1].weight)
        XCTAssertEqual(dag[1].pose, da[1].pose)
        // A lone "ğ" has no sound at all and must not crash.
        XCTAssertEqual(LipSync.pose(for: cue("ğ"), at: start.addingTimeInterval(0.01)), .rest)
    }

    func testConsonantTakesTheRoundingOfTheNextVowel() {
        XCTAssertEqual(pose("su", atSound: 0).round, 0.6, accuracy: 1e-9)
        XCTAssertEqual(pose("sa", atSound: 0).round, 0, accuracy: 1e-9)
        // Lips pressed together still round for "mu", but stay closed.
        XCTAssertEqual(pose("mu", atSound: 0).round, 0.6, accuracy: 1e-9)
        XCTAssertEqual(pose("mu", atSound: 0).open, 0, accuracy: 1e-9)
    }

    func testConsonantOpensForAWideVowelButNotForANarrowOne() {
        XCTAssertEqual(pose("ta", atSound: 0).open, 0.4, accuracy: 1e-9)
        XCTAssertEqual(pose("ti", atSound: 0).open, 0.2, accuracy: 1e-9)
    }

    func testPoseStaysInRangeForTurkishLetters() {
        for word in ["çığlık", "ağaç", "yağmurlu", "şemsiye", "öğle", "büyük", "hafta", "ÜŞÜTTÜ", "âlem"] {
            let duration = Double(LipSync.letters(in: word).count) * 0.07 + 0.2
            for step in 0...80 {
                let p = LipSync.pose(for: cue(word), at: start.addingTimeInterval(duration * Double(step) / 80))
                XCTAssertTrue((0...1).contains(p.open), "\(word) open \(p.open)")
                XCTAssertTrue((0...1).contains(p.round), "\(word) round \(p.round)")
            }
        }
    }

    func testMouthNeverJumps() {
        // Samples 5 ms apart: no sudden change in the opening, also across the whole word and its tail.
        for word in ["mama", "yağmurlu"] {
            var previous = LipSync.pose(for: cue(word), at: start).open
            var time = 0.0
            while time < Double(LipSync.letters(in: word).count) * 0.07 + 0.3 {
                time += 0.005
                let open = LipSync.pose(for: cue(word), at: start.addingTimeInterval(time)).open
                XCTAssertLessThan(abs(open - previous), 0.2, "\(word) at \(time)")
                previous = open
            }
        }
    }

    func testCueWithMeasuredPaceKeepsIt() {
        let measured = SpokenWordCue(word: "merhaba", startedAt: start, secondsPerLetter: 0.1)
        XCTAssertEqual(measured.secondsPerLetter, 0.1)
    }
}
