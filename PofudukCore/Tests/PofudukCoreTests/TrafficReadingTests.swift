import XCTest
@testable import PofudukCore

final class TrafficReadingTests: XCTestCase {
    func testLevelFollowsTheRatioToTheBaseline() {
        XCTAssertEqual(TrafficReading(nowSeconds: 2500, baselineSeconds: 2400, distanceKm: 30).level, .free)
        XCTAssertEqual(TrafficReading(nowSeconds: 3300, baselineSeconds: 2400, distanceKm: 30).level, .moderate)
        XCTAssertEqual(TrafficReading(nowSeconds: 3600, baselineSeconds: 2400, distanceKm: 30).level, .heavy)
        XCTAssertEqual(TrafficLevel.free.turkishName, "akıcı")
        XCTAssertEqual(TrafficLevel.moderate.turkishName, "hafif yoğun")
        XCTAssertEqual(TrafficLevel.heavy.turkishName, "yoğun")
    }

    func testRatioAndDelay() throws {
        let reading = TrafficReading(nowSeconds: 3600, baselineSeconds: 2400, distanceKm: 30)
        XCTAssertEqual(try XCTUnwrap(reading.ratio), 1.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(reading.delaySeconds), 1200, accuracy: 1e-9)
    }

    func testWithoutABaselineNothingIsSaidAboutTraffic() {
        let reading = TrafficReading(nowSeconds: 3600, distanceKm: 30)
        XCTAssertNil(reading.ratio)
        XCTAssertNil(reading.level)
        XCTAssertNil(reading.delaySeconds)
        XCTAssertNil(TrafficReading(nowSeconds: 3600, baselineSeconds: 0, distanceKm: 30).ratio)
    }

    func testANightSlowerThanNowIsNoDelay() throws {
        let reading = TrafficReading(nowSeconds: 2400, baselineSeconds: 2500, distanceKm: 30)
        XCTAssertEqual(try XCTUnwrap(reading.delaySeconds), 0, accuracy: 1e-9)
        XCTAssertEqual(reading.level, .free)
    }

    func testAverageSpeed() {
        XCTAssertEqual(TrafficReading(nowSeconds: 1800, distanceKm: 30).averageSpeedKmh, 60, accuracy: 1e-9)
        XCTAssertEqual(TrafficReading(nowSeconds: 0, distanceKm: 30).averageSpeedKmh, 0)
    }
}

final class TrafficFormattingTests: XCTestCase {
    func testDurationsInTurkish() {
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 3300), "55 dk")
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 5400), "1 sa 30 dk")
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 3600), "1 sa")
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 3570), "1 sa")      // 59.5 min rounds up
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 31), "1 dk")
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 20), "1 dk'dan az")
        XCTAssertEqual(TrafficDurationFormatter.format(seconds: 0), "1 dk'dan az")
    }
}

final class TrafficTimingTests: XCTestCase {
    private var istanbul: TimeZone { TimeZone(identifier: "Europe/Istanbul")! }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = istanbul
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testNextNightIsTomorrowWhenItIsAfternoon() {
        XCTAssertEqual(TrafficTiming.nextNight(after: date(6, 14), timeZone: istanbul), date(7, 3))
    }

    func testNextNightIsTodayWhenItIsStillEarly() {
        XCTAssertEqual(TrafficTiming.nextNight(after: date(6, 1), timeZone: istanbul), date(6, 3))
    }

    func testNextNightIsStrictlyAfterThatMoment() {
        XCTAssertEqual(TrafficTiming.nextNight(after: date(6, 3), timeZone: istanbul), date(7, 3))
    }
}
