import XCTest
@testable import PofudukCore

final class TrafficEntryTests: XCTestCase {
    private let silivri = NearbyDestination(name: "Silivri", coordinate: Coordinate(latitude: 41.074, longitude: 28.246),
                                            straightLineKm: 45, isFar: true)

    private func entry(now: Double, night: Double? = nil, km: Double = 30,
                        tollFree: TrafficRouteTime? = nil) -> TrafficEntry {
        TrafficEntry(destination: silivri, fastest: TrafficRouteTime(seconds: now, distanceKm: km),
                     baselineSeconds: night, tollFree: tollFree)
    }

    // MARK: - Level and comment (numbers from the 2026-12-06 phone measurement, Küçükçekmece, 18:20)

    func testASmallDelayOnAShortDriveIsStillFree() {
        // Başakşehir: 17 min now, 14 at night.
        let e = entry(now: 17 * 60, night: 14 * 60, km: 9)
        XCTAssertEqual(e.level, .free)
        XCTAssertEqual(e.comment, "akıcı")
    }

    func testLevelNeedsBothTheRatioAndTheExtraMinutes() {
        XCTAssertEqual(TrafficReading(nowSeconds: 480, baselineSeconds: 300, distanceKm: 5).level, .free)       // 1.6×, +3 min
        XCTAssertEqual(TrafficReading(nowSeconds: 900, baselineSeconds: 540, distanceKm: 8).level, .moderate)   // 1.67×, +6 min
        XCTAssertEqual(TrafficReading(nowSeconds: 1200, baselineSeconds: 600, distanceKm: 8).level, .heavy)     // 2×, +10 min
        XCTAssertEqual(TrafficReading(nowSeconds: 3600, baselineSeconds: 3300, distanceKm: 60).level, .free)    // 1.09×, +5 min
    }

    func testTwentyMinutesOfExtraTimeIsAlwaysAJam() {
        // Tuzla at 19:58: 1 h 17 now, 56 min at night (1.375×, +21 min).
        XCTAssertEqual(entry(now: 77 * 60, night: 56 * 60, km: 62).level, .heavy)
        XCTAssertEqual(entry(now: 77 * 60, night: 56 * 60, km: 62).comment, "yoğun · normalden 21 dk uzun")
        // 19 min extra at 1.32× is still "hafif yoğun"; exactly 20 min at 1.33× is a jam.
        XCTAssertEqual(TrafficReading(nowSeconds: 4740, baselineSeconds: 3600, distanceKm: 60).level, .moderate)
        XCTAssertEqual(TrafficReading(nowSeconds: 4800, baselineSeconds: 3600, distanceKm: 60).level, .heavy)
    }

    func testAJamNamesTheExtraTime() {
        // Tuzla: 1 h 26 now, 55 min at night.
        let e = entry(now: 86 * 60, night: 55 * 60, km: 66)
        XCTAssertEqual(e.level, .heavy)
        XCTAssertEqual(e.comment, "yoğun · normalden 31 dk uzun")
        XCTAssertEqual(e.timeText, "1 sa 26 dk")
        XCTAssertEqual(e.distanceText, "66 km")
    }

    func testAModerateJam() {
        // Sarıyer: 41 min now, 30 at night.
        XCTAssertEqual(entry(now: 41 * 60, night: 30 * 60, km: 34).comment, "hafif yoğun · normalden 11 dk uzun")
    }

    func testAnHourOfExtraTimeIsWrittenInHours() {
        XCTAssertEqual(entry(now: 150 * 60, night: 85 * 60).comment, "yoğun · normalden 1 sa 5 dk uzun")
    }

    func testWithoutAnAnswerForTheNightNothingIsSaidAboutTraffic() {
        let e = entry(now: 57 * 60)
        XCTAssertNil(e.level)
        XCTAssertNil(e.comment)
        XCTAssertEqual(e.timeText, "57 dk")
    }

    // MARK: - Toll roads

    func testAnAlternativeWithoutTollsIsNamedWhenItDiffers() {
        // Silivri: 57 min / 62 km (toll road), 1 h 20 / 56 km without tolls.
        let e = entry(now: 57 * 60, night: 46 * 60, km: 62, tollFree: TrafficRouteTime(seconds: 80 * 60, distanceKm: 56))
        XCTAssertEqual(e.tollFreeAlternative, TrafficRouteTime(seconds: 80 * 60, distanceKm: 56))
        XCTAssertEqual(e.tollNote, "Ücretli yol 57 dk, ücretsiz yol 1 sa 20 dk (23 dk daha uzun)")
    }

    func testTheSameRouteWithoutTollsSaysNothing() {
        // Tuzla: the same 1 h 26 / 66 km either way.
        let same = TrafficRouteTime(seconds: 86 * 60, distanceKm: 66)
        let e = entry(now: 86 * 60, night: 55 * 60, km: 66, tollFree: same)
        XCTAssertNil(e.tollFreeAlternative)
        XCTAssertNil(e.tollNote)
    }

    func testAGapUnderFiveMinutesSaysNothing() {
        let e = entry(now: 40 * 60, tollFree: TrafficRouteTime(seconds: 44 * 60, distanceKm: 33))
        XCTAssertNil(e.tollNote)
    }

    func testAGapOfExactlyFiveMinutesIsNamed() {
        let e = entry(now: 40 * 60, tollFree: TrafficRouteTime(seconds: 45 * 60, distanceKm: 33))
        XCTAssertEqual(e.tollNote, "Ücretli yol 40 dk, ücretsiz yol 45 dk (5 dk daha uzun)")
    }

    func testATollFreeDriveThatIsFasterIsNamedToo() {
        let e = entry(now: 60 * 60, tollFree: TrafficRouteTime(seconds: 50 * 60, distanceKm: 40))
        XCTAssertEqual(e.tollNote, "Ücretli yol 1 sa, ücretsiz yol 50 dk (10 dk daha kısa)")
    }

    func testNoTollAnswerMeansNoNote() {
        XCTAssertNil(entry(now: 40 * 60).tollNote)
    }

    func testVoiceOverTextHoldsTimeCommentAndTollNote() {
        let e = entry(now: 57 * 60, night: 46 * 60, km: 62, tollFree: TrafficRouteTime(seconds: 80 * 60, distanceKm: 56))
        XCTAssertEqual(e.accessibilityText,
                       "Silivri: 57 dk, hafif yoğun · normalden 11 dk uzun, Ücretli yol 57 dk, ücretsiz yol 1 sa 20 dk (23 dk daha uzun)")
    }
}

final class TrafficBaselinesTests: XCTestCase {
    private let origin = Coordinate(latitude: 41.037, longitude: 28.781)
    private let day: TimeInterval = 24 * 3600

    func testASavedNightTimeComesBack() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        let key = TrafficBaselines.key(origin: origin, destinationID: "Silivri")
        XCTAssertNil(baselines.seconds(for: key, now: now))
        baselines.store(2760, for: key, now: now)
        XCTAssertEqual(baselines.seconds(for: key, now: now.addingTimeInterval(3 * day)), 2760)
    }

    func testItExpiresAfterAWeek() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        let key = TrafficBaselines.key(origin: origin, destinationID: "Silivri")
        baselines.store(2760, for: key, now: now)
        XCTAssertEqual(baselines.seconds(for: key, now: now.addingTimeInterval(7 * day)), 2760)
        XCTAssertNil(baselines.seconds(for: key, now: now.addingTimeInterval(7 * day + 1)))
    }

    func testADateInTheFutureIsNotTrusted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        let key = TrafficBaselines.key(origin: origin, destinationID: "Silivri")
        baselines.store(2760, for: key, now: now)
        XCTAssertNil(baselines.seconds(for: key, now: now.addingTimeInterval(-60)))
    }

    func testStoringDropsWhatHasExpired() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        let old = TrafficBaselines.key(origin: origin, destinationID: "Tuzla")
        let fresh = TrafficBaselines.key(origin: origin, destinationID: "Silivri")
        baselines.store(3300, for: old, now: now)
        baselines.store(2760, for: fresh, now: now.addingTimeInterval(10 * day))
        XCTAssertNil(baselines.seconds(for: old, now: now.addingTimeInterval(10 * day)))
        XCTAssertEqual(baselines.seconds(for: fresh, now: now.addingTimeInterval(10 * day)), 2760)
        // The expired entry is gone from the stored data, not only hidden.
        let data = try? JSONEncoder().encode(baselines)
        XCTAssertFalse(String(decoding: data ?? Data(), as: UTF8.self).contains("Tuzla"))
    }

    func testPruningSaysWhetherAnythingWasDeleted() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        baselines.store(3300, for: TrafficBaselines.key(origin: origin, destinationID: "Tuzla"), now: now)
        XCTAssertFalse(baselines.prune(now: now.addingTimeInterval(7 * day)))
        XCTAssertTrue(baselines.prune(now: now.addingTimeInterval(7 * day + 1)))
        XCTAssertEqual(baselines, TrafficBaselines())
    }

    func testTheStartIsRoundedToAboutHalfAKilometre() {
        let snapped = TrafficBaselines.snapped(origin)
        XCTAssertEqual(snapped.latitude, 41.035, accuracy: 1e-9)
        XCTAssertEqual(snapped.longitude, 28.78, accuracy: 1e-9)
        // Two points a few hundred metres apart share a key; a point 1 km away does not.
        let near = Coordinate(latitude: 41.0349, longitude: 28.7791)
        let far = Coordinate(latitude: 41.047, longitude: 28.781)
        XCTAssertEqual(TrafficBaselines.key(origin: origin, destinationID: "Silivri"),
                       TrafficBaselines.key(origin: near, destinationID: "Silivri"))
        XCTAssertNotEqual(TrafficBaselines.key(origin: origin, destinationID: "Silivri"),
                          TrafficBaselines.key(origin: far, destinationID: "Silivri"))
        XCTAssertNotEqual(TrafficBaselines.key(origin: origin, destinationID: "Silivri"),
                          TrafficBaselines.key(origin: origin, destinationID: "Tuzla"))
    }

    func testItSurvivesBeingSavedAndLoaded() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var baselines = TrafficBaselines()
        let key = TrafficBaselines.key(origin: origin, destinationID: "Silivri")
        baselines.store(2760, for: key, now: now)
        let loaded = try JSONDecoder().decode(TrafficBaselines.self, from: JSONEncoder().encode(baselines))
        XCTAssertEqual(loaded, baselines)
        XCTAssertEqual(loaded.seconds(for: key, now: now), 2760)
    }
}
