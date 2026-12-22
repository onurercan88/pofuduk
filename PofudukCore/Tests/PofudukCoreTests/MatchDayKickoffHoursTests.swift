import XCTest
@testable import PofudukCore

/// `KickoffHours.slice` on the app's usual hourly forecast (hours stamped with their start); mirrored by the Android `KickoffHoursTest`.
final class MatchDayKickoffHoursTests: XCTestCase {
    private let zone = TestClock.istanbul.identifier

    /// 24 hours of 2026-11-14 in Istanbul, the temperature of an entry being its hour of the day.
    private let day = TestClock.hours(24) { index, time in HourlyForecast(time: time, temperature: Double(index), condition: .clear) }

    private func hours(_ kickoff: Date, _ forecast: [HourlyForecast]? = nil) -> [Int] {
        KickoffHours.slice(forecast ?? day, kickoff: kickoff, zone: zone).map { Int($0.temperature) }
    }

    func testTakesTheHourBeforeTheKickoffHourAndTwoAfter() {
        XCTAssertEqual(hours(TestClock.date(hour: 20, minute: 45)), [19, 20, 21, 22])
        XCTAssertEqual(hours(TestClock.date(hour: 12, minute: 30)), [11, 12, 13, 14])
    }

    func testAKickoffExactlyOnTheHourBelongsToThatHour() {
        XCTAssertEqual(hours(TestClock.date(hour: 20)), [19, 20, 21, 22])
        // one second before it still belongs to the hour before
        XCTAssertEqual(hours(TestClock.date(hour: 20).addingTimeInterval(-1)), [18, 19, 20, 21])
        XCTAssertEqual(hours(TestClock.date(hour: 20, minute: 59).addingTimeInterval(59)), [19, 20, 21, 22])
    }

    func testFewerHoursWhereTheForecastStartsOrEnds() {
        XCTAssertEqual(hours(TestClock.date(hour: 0, minute: 30)), [0, 1, 2])
        XCTAssertEqual(hours(TestClock.date(hour: 1, minute: 10)), [0, 1, 2, 3])
        XCTAssertEqual(hours(TestClock.date(hour: 22, minute: 10)), [21, 22, 23])
        XCTAssertEqual(hours(TestClock.date(hour: 23, minute: 15)), [22, 23])
    }

    func testTheEntriesComeSortedWhateverTheirOrder() {
        XCTAssertEqual(hours(TestClock.date(hour: 15, minute: 5), day.reversed()), [14, 15, 16, 17])
    }

    func testAMissingHourLeavesAGapButKeepsTheNeighbours() {
        let withoutKickoffHour = day.filter { Int($0.temperature) != 20 }
        XCTAssertEqual(hours(TestClock.date(hour: 20, minute: 30), withoutKickoffHour), [19, 21, 22])
    }

    func testAKickoffOutsideTheForecastGivesNothing() {
        XCTAssertEqual(hours(TestClock.date(hour: 12, day: 16)), [])
        XCTAssertEqual(hours(TestClock.date(hour: 12, day: 12)), [])
        XCTAssertEqual(hours(TestClock.date(hour: 20), []), [])
    }

    func testKeepsTheEntriesThemselves() {
        let slice = KickoffHours.slice(day, kickoff: TestClock.date(hour: 20, minute: 45), zone: zone)
        XCTAssertEqual(slice, Array(day[19...22]))
    }

    func testAnEntryBelongsToTheHourWhenItsStartIsAtOrBeforeTheKickoffAndLessThanAnHourBefore() {
        XCTAssertEqual(hours(TestClock.date(hour: 21)), [20, 21, 22, 23])
        XCTAssertEqual(hours(TestClock.date(hour: 19).addingTimeInterval(-1)), [17, 18, 19, 20])
        XCTAssertEqual(hours(TestClock.date(hour: 22)), [21, 22, 23])
    }

    // MARK: - the hours of the match itself

    func testDuringTakesEveryHourTheTwoHoursOfTheMatchTouch() {
        func during(_ kickoff: Date, now: Date = TestClock.date(hour: 9), _ forecast: [HourlyForecast]? = nil) -> [Int] {
            KickoffHours.during(forecast ?? day, kickoff: kickoff, now: now).map { Int($0.temperature) }
        }
        XCTAssertEqual(during(TestClock.date(hour: 20)), [20, 21])
        XCTAssertEqual(during(TestClock.date(hour: 20, minute: 30), day.reversed()), [20, 21, 22])
        XCTAssertEqual(during(TestClock.date(hour: 23)), [23])
        // once it has started, only what is left of it
        XCTAssertEqual(during(TestClock.date(hour: 20), now: TestClock.date(hour: 20, minute: 59)), [20, 21])
        XCTAssertEqual(during(TestClock.date(hour: 20), now: TestClock.date(hour: 21)), [21])
        XCTAssertEqual(during(TestClock.date(hour: 20), now: TestClock.date(hour: 22)), [])
    }

    // MARK: - stamps that are not on the clock hour

    /// `count` hourly entries from `start` (an ISO instant), the temperature of an entry being `first` + its index.
    private func series(from start: String, count: Int, first: Int = 0) -> [HourlyForecast] {
        let begin = MatchDayTestData.utc(start)
        return (0..<count).map {
            HourlyForecast(time: begin.addingTimeInterval(Double($0) * 3600), temperature: Double(first + $0), condition: .clear)
        }
    }

    private func slice(_ forecast: [HourlyForecast], _ kickoff: String, zone: String?) -> [Int] {
        KickoffHours.slice(forecast, kickoff: MatchDayTestData.utc(kickoff), zone: zone).map { Int($0.temperature) }
    }

    func testTheEntryThatContainsTheKickoffIsFoundByItsOwnStampsWhateverTheZone() {
        // stamps on the half hour (as for a half-hour zone): 08:30Z, 09:30Z, ... temperatures 0...5
        let halfHour = series(from: "2026-11-14T08:30:00Z", count: 6)
        for zone in [nil, "Asia/Kolkata", "Europe/Istanbul", "Mars/Olympus"] {
            XCTAssertEqual(slice(halfHour, "2026-11-14T10:00:00Z", zone: zone), [0, 1, 2, 3], zone ?? "nil")
        }
        // stamps on the UTC hour, temperatures 6...17: 09:45Z lies in the entry that starts at 09:00Z in Kolkata too
        let wholeHour = series(from: "2026-11-14T06:00:00Z", count: 12, first: 6)
        for zone in [nil, "Asia/Kolkata", "Europe/Istanbul"] {
            XCTAssertEqual(slice(wholeHour, "2026-11-14T09:45:00Z", zone: zone), [8, 9, 10, 11], zone ?? "nil")
        }
    }

    func testTheZoneDecidesTheHourOnlyWhenNoEntryContainsTheKickoff() {
        // the entry of 09:00Z is missing: 09:45Z is 15:15 in Kolkata, whose clock hour starts at 09:30Z
        let gap = series(from: "2026-11-14T06:00:00Z", count: 12, first: 6).filter { Int($0.temperature) != 9 }
        XCTAssertEqual(slice(gap, "2026-11-14T09:45:00Z", zone: "Asia/Kolkata"), [10, 11, 12])
        // no zone, or one that does not exist, means UTC hours: the hour starts at 09:00Z
        XCTAssertEqual(slice(gap, "2026-11-14T09:45:00Z", zone: nil), [8, 10, 11])
        XCTAssertEqual(slice(gap, "2026-11-14T09:45:00Z", zone: "Mars/Olympus"), [8, 10, 11])
    }

    func testNoZoneMeansUtcHours() {
        let utc = series(from: "2026-11-14T00:00:00Z", count: 24)
        XCTAssertEqual(slice(utc, "2026-11-14T10:20:00Z", zone: nil), [9, 10, 11, 12])
        XCTAssertEqual(slice(utc, "2026-11-14T10:20:00Z", zone: "Mars/Olympus"), [9, 10, 11, 12])
        XCTAssertEqual(slice(utc, "2026-11-14T10:20:00Z", zone: ""), [9, 10, 11, 12])
    }

    func testTheHourOfAClockChangeIsFoundByItsInstant() {
        // 2026-10-25 in London: 01:00 BST = 00:00Z, then 01:00-02:00 repeats as GMT = 01:00Z
        let utc = series(from: "2026-10-24T22:00:00Z", count: 8)
        // 01:30 GMT = 01:30Z lies in the entry that starts at 01:00Z (index 3)
        XCTAssertEqual(slice(utc, "2026-10-25T01:30:00Z", zone: "Europe/London"), [2, 3, 4, 5])
        // 01:30 BST = 00:30Z lies in the entry that starts at 00:00Z (index 2)
        XCTAssertEqual(slice(utc, "2026-10-25T00:30:00Z", zone: "Europe/London"), [1, 2, 3, 4])
    }
}
