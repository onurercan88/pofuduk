import XCTest
@testable import PofudukCore

final class SpeechPaceTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    /// "merhaba" (7 letters) followed by the next word after `letterTimes` letters' time.
    private func observe(_ pace: inout SpeechPace, word: String = "merhaba", interval: TimeInterval) {
        pace.observe(word: word, startedAt: start, nextStartedAt: start.addingTimeInterval(interval))
    }

    func testStartsFromTheDefaultPaceScaledByRate() {
        XCTAssertEqual(SpeechPace().secondsPerLetter, SpokenWordCue.defaultSecondsPerLetter, accuracy: 1e-9)
        XCTAssertEqual(SpeechPace(rateMultiplier: 1.25).secondsPerLetter,
                       SpokenWordCue.defaultSecondsPerLetter / 1.25, accuracy: 1e-9)
    }

    func testLearnsASlowerVoice() {
        var pace = SpeechPace()
        for _ in 0..<40 { observe(&pace, interval: 8 * 0.1) }   // 7 letters + the space, 0.1 s each
        XCTAssertEqual(pace.secondsPerLetter, 0.1, accuracy: 0.005)
    }

    func testLearnsAFasterVoice() {
        var pace = SpeechPace()
        for _ in 0..<40 { observe(&pace, interval: 8 * 0.05) }
        XCTAssertEqual(pace.secondsPerLetter, 0.05, accuracy: 0.005)
    }

    func testAPauseDoesNotThrowTheEstimateOff() {
        var pace = SpeechPace()
        observe(&pace, interval: 2)   // e.g. a long pause after a comma
        XCTAssertLessThan(pace.secondsPerLetter, 0.08)
        XCTAssertGreaterThanOrEqual(pace.secondsPerLetter, SpokenWordCue.defaultSecondsPerLetter)
    }

    func testIgnoresWordsWithoutLettersAndBackwardTime() {
        var pace = SpeechPace()
        observe(&pace, word: "12", interval: 1)
        observe(&pace, interval: -1)
        observe(&pace, interval: 0)
        XCTAssertEqual(pace, SpeechPace())
    }

    func testRateChangeScalesWhatWasLearned() {
        var pace = SpeechPace()
        for _ in 0..<40 { observe(&pace, interval: 8 * 0.1) }
        let learned = pace.secondsPerLetter
        pace.setRate(1)   // same rate: nothing changes
        XCTAssertEqual(pace.secondsPerLetter, learned)
        pace.setRate(2)
        XCTAssertEqual(pace.secondsPerLetter, learned / 2, accuracy: 1e-9)
        XCTAssertEqual(pace.rateMultiplier, 2)
    }

    func testStaysInPlausibleBounds() {
        var fast = SpeechPace()
        for _ in 0..<80 { observe(&fast, interval: 0.001) }
        XCTAssertGreaterThanOrEqual(fast.secondsPerLetter, SpeechPace.bounds.lowerBound)
        var slow = SpeechPace()
        for _ in 0..<80 { observe(&slow, interval: 30) }
        XCTAssertLessThanOrEqual(slow.secondsPerLetter, SpeechPace.bounds.upperBound)
    }
}
