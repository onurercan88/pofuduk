import XCTest
@testable import PofudukCore

/// `KickoffRule`: final / provisional / unknown; mirrored by the Android `KickoffRuleTest`.
final class MatchDayKickoffRuleTests: XCTestCase {
    private typealias T = MatchDayTestData
    private let now = T.utc("2026-12-18T09:00:00Z")

    private func classify(_ kickoff: Date?, uefa: Bool = false, dateOnly: String? = nil) -> KickoffConfidence {
        KickoffRule.classify(T.fixture(kickoff: kickoff, dateOnly: dateOnly, uefa: uefa), now: now)
    }

    func testNoTimeOfDayIsUnknown() {
        XCTAssertEqual(classify(nil, dateOnly: "2026-12-20"), .unknown)
        XCTAssertEqual(classify(nil), .unknown)
    }

    func testAUefaMatchWithoutATimeIsStillUnknown() {
        XCTAssertEqual(classify(nil, uefa: true, dateOnly: "2027-01-20"), .unknown)
    }

    func testATimeWithinTenDaysIsFinal() {
        XCTAssertEqual(classify(now.addingTimeInterval(3 * 3600)), .final)
        XCTAssertEqual(classify(T.utc("2026-12-27T17:00:00Z")), .final)
    }

    func testExactlyTwoHundredFortyHoursIsStillFinal() {
        XCTAssertEqual(classify(now.addingTimeInterval(240 * 3600)), .final)
    }

    func testOneSecondBeyondTwoHundredFortyHoursIsProvisional() {
        XCTAssertEqual(classify(now.addingTimeInterval(240 * 3600 + 1)), .provisional)
        XCTAssertEqual(classify(T.utc("2027-01-05T17:00:00Z")), .provisional)
    }

    func testAUefaMatchWithATimeIsFinalHoweverFarAway() {
        XCTAssertEqual(classify(T.utc("2027-02-18T20:00:00Z"), uefa: true), .final)
        XCTAssertEqual(classify(now.addingTimeInterval(241 * 3600), uefa: true), .final)
    }

    func testAMatchInThePastFollowsTheSameRulesAndIsFinal() {
        XCTAssertEqual(classify(now.addingTimeInterval(-3600)), .final)
        XCTAssertEqual(classify(T.utc("2026-01-10T17:00:00Z")), .final)
        XCTAssertEqual(classify(T.utc("2026-01-10T17:00:00Z"), uefa: true), .final)
    }

    func testMidnightUtcIsAPlaceholderAndUnknownWhereverItLies() {
        XCTAssertEqual(classify(T.utc("2026-12-20T00:00:00Z")), .unknown)   // inside 10 days
        XCTAssertEqual(classify(T.utc("2027-02-18T00:00:00Z")), .unknown)   // beyond 10 days
        XCTAssertEqual(classify(T.utc("2026-01-10T00:00:00Z")), .unknown)   // in the past
        XCTAssertEqual(classify(Date(timeIntervalSince1970: 0)), .unknown)
        XCTAssertEqual(classify(T.utc("2026-12-20T00:00:00Z"), dateOnly: "2026-12-20"), .unknown)
    }

    func testMidnightUtcIsUnknownEvenForAUefaMatch() {
        XCTAssertEqual(classify(T.utc("2027-02-18T00:00:00Z"), uefa: true), .unknown)
        XCTAssertEqual(classify(T.utc("2026-12-20T00:00:00Z"), uefa: true), .unknown)
        XCTAssertEqual(classify(T.utc("2026-01-10T00:00:00Z"), uefa: true), .unknown)
    }

    func testOneSecondFromMidnightUtcIsARealTime() {
        XCTAssertEqual(classify(T.utc("2026-12-20T00:00:01Z")), .final)
        XCTAssertEqual(classify(T.utc("2026-12-19T23:59:59Z")), .final)
        XCTAssertEqual(classify(T.utc("2027-02-18T00:00:01Z")), .provisional)
        XCTAssertEqual(classify(T.utc("2027-02-17T23:59:59Z")), .provisional)
        XCTAssertEqual(classify(T.utc("2027-02-18T00:00:01Z"), uefa: true), .final)
        // midnight in the stadium's zone is not midnight UTC
        XCTAssertEqual(classify(T.utc("2026-12-19T21:00:00Z")), .final)
    }
}
