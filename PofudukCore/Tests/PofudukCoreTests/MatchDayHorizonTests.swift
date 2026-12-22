import XCTest
@testable import PofudukCore

/// `MatchDayHorizon.plan`: hourly / day only / passed / out of range, with clock changes; mirrored by the Android `MatchDayHorizonTest`.
final class MatchDayHorizonTests: XCTestCase {
    private typealias T = MatchDayTestData

    /// 2026-12-18 12:00 in Istanbul (UTC+3, no clock change). Today began 2026-12-17T21:00Z; the 10-day window ends
    /// at 2026-12-28 00:00 local = 2026-12-27T21:00Z.
    private let now = T.utc("2026-12-18T09:00:00Z")

    private func plan(_ kickoff: Date?, _ confidence: KickoffConfidence = .final, dateOnly: String? = nil, now: Date? = nil,
                      zone: String? = T.istanbul, days: Int = 10) -> MatchDayPlan {
        MatchDayHorizon.plan(T.fixture(kickoff: kickoff, dateOnly: dateOnly), confidence: confidence, now: now ?? self.now,
                             zone: zone, forecastDays: days)
    }

    // MARK: - hourly

    func testAKickoffInsideTheWindowIsHourlyWhetherFinalOrProvisional() {
        let kickoff = T.utc("2026-12-20T17:00:00Z")
        XCTAssertEqual(plan(kickoff, .final), .hourly(kickoff: kickoff))
        XCTAssertEqual(plan(kickoff, .provisional), .hourly(kickoff: kickoff))
        XCTAssertEqual(plan(now), .hourly(kickoff: now))
    }

    func testTheFixtureDefaultWindowIsTenDays() {
        let kickoff = T.utc("2026-12-27T20:00:00Z")
        XCTAssertEqual(MatchDayHorizon.plan(T.fixture(kickoff: kickoff), confidence: .final, now: now, zone: T.istanbul), .hourly(kickoff: kickoff))
        XCTAssertEqual(MatchDayHorizon.plan(T.fixture(kickoff: T.utc("2026-12-28T00:00:00Z")), confidence: .final, now: now, zone: T.istanbul), .outOfRange)
    }

    func testAKickoffAtTheWindowEdgeIsTheLastMomentInRange() {
        XCTAssertEqual(plan(T.utc("2026-12-27T20:59:59Z")), .hourly(kickoff: T.utc("2026-12-27T20:59:59Z")))
        XCTAssertEqual(plan(T.utc("2026-12-27T21:00:00Z")), .outOfRange)
        XCTAssertEqual(plan(T.utc("2027-02-18T20:00:00Z")), .outOfRange)
        XCTAssertEqual(plan(T.utc("2026-12-27T21:00:00Z"), .provisional), .outOfRange)
    }

    func testTheWindowFollowsForecastDays() {
        // 3 days: today, tomorrow and the day after; it ends at 2026-12-21 00:00 local = 2026-12-20T21:00Z
        XCTAssertEqual(plan(T.utc("2026-12-20T20:59:00Z"), days: 3), .hourly(kickoff: T.utc("2026-12-20T20:59:00Z")))
        XCTAssertEqual(plan(T.utc("2026-12-20T21:00:00Z"), days: 3), .outOfRange)
        XCTAssertEqual(plan(T.utc("2026-12-18T20:59:00Z"), days: 1), .hourly(kickoff: T.utc("2026-12-18T20:59:00Z")))
        XCTAssertEqual(plan(T.utc("2026-12-18T21:00:00Z"), days: 1), .outOfRange)
    }

    func testAMatchStaysCurrentForThreeHoursAfterKickoff() {
        XCTAssertEqual(plan(now.addingTimeInterval(-3600)), .hourly(kickoff: now.addingTimeInterval(-3600)))
        XCTAssertEqual(plan(now.addingTimeInterval(-2 * 3600 - 59 * 60)), .hourly(kickoff: now.addingTimeInterval(-2 * 3600 - 59 * 60)))
        XCTAssertEqual(plan(now.addingTimeInterval(-3 * 3600)), .hourly(kickoff: now.addingTimeInterval(-3 * 3600)))
    }

    func testAMatchOverForMoreThanThreeHoursHasPassed() {
        XCTAssertEqual(plan(now.addingTimeInterval(-3 * 3600 - 1)), .passed)
        XCTAssertEqual(plan(T.utc("2026-12-10T17:00:00Z")), .passed)
        XCTAssertEqual(plan(T.utc("2026-12-10T17:00:00Z"), .provisional), .passed)
    }

    // MARK: - day only

    func testADayWithoutAMidnightEndsAtTheNextMidnight() {
        // In the Azores the clocks jump from 00.00 to 01.00 on 28 March 2027: that day starts at 01.00 (01:00Z) and the
        // next one at 00.00 (00:00Z).
        let zone = "Atlantic/Azores"
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2027-03-28", now: T.utc("2027-03-25T12:00:00Z"), zone: zone),
                       .dayOnly(dayStart: T.utc("2027-03-28T01:00:00Z"), dayEnd: T.utc("2027-03-29T00:00:00Z")))
        let noon = T.utc("2027-03-28T12:00:00Z")
        XCTAssertEqual(plan(T.utc("2027-03-28T23:30:00Z"), now: noon, zone: zone, days: 1), .hourly(kickoff: T.utc("2027-03-28T23:30:00Z")))
        XCTAssertEqual(plan(T.utc("2027-03-29T00:30:00Z"), now: noon, zone: zone, days: 1), .outOfRange)
    }

    func testADateOnlyMatchTodayShowsTheWholeLocalDay() {
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18"),
                       .dayOnly(dayStart: T.utc("2026-12-17T21:00:00Z"), dayEnd: T.utc("2026-12-18T21:00:00Z")))
    }

    func testTheDateIsReadInTheStadiumsZoneNotUtc() {
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-20"),
                       .dayOnly(dayStart: T.utc("2026-12-19T21:00:00Z"), dayEnd: T.utc("2026-12-20T21:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-20", zone: T.london),
                       .dayOnly(dayStart: T.utc("2026-12-20T00:00:00Z"), dayEnd: T.utc("2026-12-21T00:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-20", zone: nil),
                       .dayOnly(dayStart: T.utc("2026-12-20T00:00:00Z"), dayEnd: T.utc("2026-12-21T00:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-20", zone: "Not/AZone"),
                       .dayOnly(dayStart: T.utc("2026-12-20T00:00:00Z"), dayEnd: T.utc("2026-12-21T00:00:00Z")))
    }

    func testThePlaceholderMidnightNamesItsUtcDateEverywhere() {
        // Midnight UTC is still the evening of the 19th in the Azores, but the source means "some time on the 20th".
        XCTAssertEqual(plan(T.utc("2026-12-20T00:00:00Z"), .unknown, zone: "Atlantic/Azores"),
                       .dayOnly(dayStart: T.utc("2026-12-20T01:00:00Z"), dayEnd: T.utc("2026-12-21T01:00:00Z")))
        XCTAssertEqual(plan(T.utc("2026-12-20T00:00:00Z"), .unknown),
                       .dayOnly(dayStart: T.utc("2026-12-19T21:00:00Z"), dayEnd: T.utc("2026-12-20T21:00:00Z")))
    }

    func testADayThatEndedHasPassedFromItsLastInstant() {
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-17"), .passed)
        // now = 2026-12-18 23:59:59 local: the day is still on; one second later it is over
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: T.utc("2026-12-18T20:59:59Z")),
                       .dayOnly(dayStart: T.utc("2026-12-17T21:00:00Z"), dayEnd: T.utc("2026-12-18T21:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: T.utc("2026-12-18T21:00:00Z")), .passed)
    }

    func testTodayIsTodayInTheStadiumsZone() {
        // 22:00 UTC on the 18th is already 01:00 on the 19th in Istanbul, but still the 18th in London
        let late = T.utc("2026-12-18T22:00:00Z")
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: late), .passed)
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: late, zone: T.london),
                       .dayOnly(dayStart: T.utc("2026-12-18T00:00:00Z"), dayEnd: T.utc("2026-12-19T00:00:00Z")))
    }

    func testTheLastDayOfTheWindowIsInRangeAndTheNextIsNot() {
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-27"),
                       .dayOnly(dayStart: T.utc("2026-12-26T21:00:00Z"), dayEnd: T.utc("2026-12-27T21:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-28"), .outOfRange)
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2027-01-20"), .outOfRange)
    }

    func testAnUnknownTimeUsesTheDayEvenIfTheFixtureHasAKickoff() {
        // the caller says the time is not to be trusted: only the day counts, the kick-off's own local day
        let kickoff = T.utc("2026-12-20T20:30:00Z")   // 23:30 on the 20th in Istanbul
        XCTAssertEqual(plan(kickoff, .unknown),
                       .dayOnly(dayStart: T.utc("2026-12-19T21:00:00Z"), dayEnd: T.utc("2026-12-20T21:00:00Z")))
        // a stated date wins over the kick-off
        XCTAssertEqual(plan(kickoff, .unknown, dateOnly: "2026-12-22"),
                       .dayOnly(dayStart: T.utc("2026-12-21T21:00:00Z"), dayEnd: T.utc("2026-12-22T21:00:00Z")))
    }

    func testATrustedConfidenceWithoutATimeFallsBackToTheDay() {
        let expected = MatchDayPlan.dayOnly(dayStart: T.utc("2026-12-19T21:00:00Z"), dayEnd: T.utc("2026-12-20T21:00:00Z"))
        XCTAssertEqual(plan(nil, .final, dateOnly: "2026-12-20"), expected)
        XCTAssertEqual(plan(nil, .provisional, dateOnly: "2026-12-20"), expected)
    }

    func testAnUntrustedTimeNamesTheLocalDayOfTheKickoff() {
        // 2026-12-19 01:30 in Istanbul
        XCTAssertEqual(plan(T.utc("2026-12-18T22:30:00Z"), .unknown),
                       .dayOnly(dayStart: T.utc("2026-12-18T21:00:00Z"), dayEnd: T.utc("2026-12-19T21:00:00Z")))
    }

    func testAFixtureWithNoDateAtAllIsOutOfRange() {
        XCTAssertEqual(plan(nil, .unknown), .outOfRange)
        XCTAssertEqual(plan(nil, .final), .outOfRange)
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "garbage"), .outOfRange)
    }

    // MARK: - zone and window length

    func testNoZoneAndAnUnusableZoneMeanUtc() {
        // 23:30 UTC on the 18th is already 02:30 on the 19th in Istanbul; the UTC window ends at 2026-12-28T00:00Z
        let late = T.utc("2026-12-18T23:30:00Z")
        for zone in [nil, "", " ", "Not/AZone", " Europe/Istanbul"] {
            XCTAssertEqual(plan(T.utc("2026-12-27T23:59:59Z"), now: late, zone: zone), .hourly(kickoff: T.utc("2026-12-27T23:59:59Z")), zone ?? "nil")
            XCTAssertEqual(plan(T.utc("2026-12-28T00:00:00Z"), now: late, zone: zone), .outOfRange, zone ?? "nil")
            XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: late, zone: zone),
                           .dayOnly(dayStart: T.utc("2026-12-18T00:00:00Z"), dayEnd: T.utc("2026-12-19T00:00:00Z")), zone ?? "nil")
        }
        // the same instant in a real zone: Istanbul's window runs to 2026-12-28T21:00Z and the 18th has passed
        XCTAssertEqual(plan(T.utc("2026-12-28T00:00:00Z"), now: late, zone: T.istanbul), .hourly(kickoff: T.utc("2026-12-28T00:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: late, zone: T.istanbul), .passed)
    }

    func testAnOffsetIsNotAZoneId() {
        let late = T.utc("2026-12-18T23:30:00Z")
        XCTAssertEqual(plan(T.utc("2026-12-28T00:00:00Z"), now: late, zone: "+03:00"), .outOfRange)
    }

    func testAWindowOfZeroOrFewerDaysEndsAtTodaysLocalMidnightStart() {
        // now = 01:00 on the 18th in Istanbul; today began at 2026-12-17T21:00Z
        let early = T.utc("2026-12-17T22:00:00Z")
        let current = T.utc("2026-12-17T20:00:00Z")   // 23:00 on the 17th: began two hours ago
        let upcoming = T.utc("2026-12-17T23:00:00Z")  // 02:00 on the 18th
        for days in [0, -1, -5] {
            XCTAssertEqual(plan(current, now: early, days: days), .hourly(kickoff: current), "\(days)")
            XCTAssertEqual(plan(upcoming, now: early, days: days), .outOfRange, "\(days)")
            XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-12-18", now: early, days: days), .outOfRange, "\(days)")
        }
        XCTAssertEqual(plan(upcoming, now: early, days: 1), .hourly(kickoff: upcoming))
    }

    // MARK: - clock changes

    /// London has summer time from 2027-03-28; Istanbul is on UTC+3 all year. On 2027-03-22 the 10-day window ends at
    /// 2027-04-01 00:00 local: 23:00Z in London (BST), 21:00Z in Istanbul.
    private let spring = T.utc("2027-03-22T12:00:00Z")

    func testTheWindowEndsAtLocalMidnightAcrossTheSpringClockChange() {
        // 23:30 BST on 31 March: in range in London, already 01:30 on 1 April in Istanbul
        let late = T.utc("2027-03-31T22:30:00Z")
        XCTAssertEqual(plan(late, now: spring, zone: T.london), .hourly(kickoff: late))
        XCTAssertEqual(plan(late, now: spring, zone: T.istanbul), .outOfRange)
        // exactly the London window edge (not a 24-hour multiple from today's midnight: that would be 00:00Z)
        XCTAssertEqual(plan(T.utc("2027-03-31T22:59:59Z"), now: spring, zone: T.london), .hourly(kickoff: T.utc("2027-03-31T22:59:59Z")))
        XCTAssertEqual(plan(T.utc("2027-03-31T23:00:00Z"), now: spring, zone: T.london), .outOfRange)
        // Istanbul: edge at 21:00Z
        XCTAssertEqual(plan(T.utc("2027-03-31T20:59:59Z"), now: spring, zone: T.istanbul), .hourly(kickoff: T.utc("2027-03-31T20:59:59Z")))
        XCTAssertEqual(plan(T.utc("2027-03-31T21:00:00Z"), now: spring, zone: T.istanbul), .outOfRange)
        // a stadium with no zone is read in UTC: the edge is 2027-04-01T00:00Z
        XCTAssertEqual(plan(T.utc("2027-03-31T23:30:00Z"), now: spring, zone: nil), .hourly(kickoff: T.utc("2027-03-31T23:30:00Z")))
        XCTAssertEqual(plan(T.utc("2027-04-01T00:00:00Z"), now: spring, zone: nil), .outOfRange)
    }

    func testTheShortDayOfTheSpringClockChangeLastsTwentyThreeHours() {
        // 28 March 2027 in London: 00:00 GMT to 00:00 BST = 23 hours
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2027-03-28", now: spring, zone: T.london),
                       .dayOnly(dayStart: T.utc("2027-03-28T00:00:00Z"), dayEnd: T.utc("2027-03-28T23:00:00Z")))
        // the day before, in BST, ends at 2027-03-29T23:00Z for the 29th
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2027-03-29", now: spring, zone: T.london),
                       .dayOnly(dayStart: T.utc("2027-03-28T23:00:00Z"), dayEnd: T.utc("2027-03-29T23:00:00Z")))
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2027-03-29", now: spring, zone: T.istanbul),
                       .dayOnly(dayStart: T.utc("2027-03-28T21:00:00Z"), dayEnd: T.utc("2027-03-29T21:00:00Z")))
    }

    func testTheLongDayOfTheAutumnClockChangeLastsTwentyFiveHours() {
        // 25 October 2026 in London: 00:00 BST to 00:00 GMT = 25 hours
        let autumn = T.utc("2026-10-20T12:00:00Z")
        XCTAssertEqual(plan(nil, .unknown, dateOnly: "2026-10-25", now: autumn, zone: T.london),
                       .dayOnly(dayStart: T.utc("2026-10-24T23:00:00Z"), dayEnd: T.utc("2026-10-26T00:00:00Z")))
        // the window from 20 October ends at 30 October 00:00 GMT
        XCTAssertEqual(plan(T.utc("2026-10-29T23:59:00Z"), now: autumn, zone: T.london), .hourly(kickoff: T.utc("2026-10-29T23:59:00Z")))
        XCTAssertEqual(plan(T.utc("2026-10-30T00:00:00Z"), now: autumn, zone: T.london), .outOfRange)
    }

    func testAWindowThatContainsTheClockChangeKeepsLocalMidnights() {
        // from 24 October the 10 days end at 3 November 00:00 GMT = 03T00:00Z (the 25 Oct day has 25 hours)
        let before = T.utc("2026-10-24T12:00:00Z")
        XCTAssertEqual(plan(T.utc("2026-11-02T23:30:00Z"), now: before, zone: T.london), .hourly(kickoff: T.utc("2026-11-02T23:30:00Z")))
        XCTAssertEqual(plan(T.utc("2026-11-03T00:00:00Z"), now: before, zone: T.london), .outOfRange)
    }
}
