import XCTest
@testable import PofudukCore

final class WatchOwnFetchTests: XCTestCase {
    let now = TestClock.date(hour: 9)

    private func glance(now at: Date? = nil) -> WatchGlance {
        let at = at ?? now
        let hours = TestClock.hours { _, t in
            HourlyForecast(time: t, temperature: 14, condition: .clear, precipitationProbability: 0, precipitationMm: 0)
        }
        var snap = TestClock.snapshot(hourly: hours, now: at, retrievedAt: nil)
        snap.place.source = .gps
        return WatchGlanceBuilder.make(snapshot: snap, now: at)
    }

    // MARK: - When to fetch

    func testNothingStoredMeansFetch() {
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: nil, lastFailedAttempt: nil, now: now))
    }

    func testAFreshReadingFromTheIPhoneIsShownWithoutFetching() {
        let g = glance()
        XCTAssertFalse(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: now))
        XCTAssertFalse(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: g.expiresAt.addingTimeInterval(-1)))
    }

    func testStaleAndExpiredReadingsAreReplaced() {
        let g = glance()
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: g.expiresAt))
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: now.addingTimeInterval(3 * 3600)))
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: now.addingTimeInterval(7 * 3600)))
    }

    func testANewDayIsFetchedEvenWhenTheDataIsMinutesOld() {
        let late = TestClock.date(hour: 23, minute: 50)
        let g = glance(now: late)
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: g, lastFailedAttempt: nil, now: TestClock.date(hour: 0, minute: 10, day: 15)))
    }

    func testAFailedAttemptJustNowRulesOutAnother() {
        let failed = now
        XCTAssertFalse(WatchOwnFetch.isNeeded(glance: nil, lastFailedAttempt: failed, now: now.addingTimeInterval(60)))
        XCTAssertFalse(WatchOwnFetch.isNeeded(glance: nil, lastFailedAttempt: failed,
                                              now: now.addingTimeInterval(WatchOwnFetch.retryInterval - 1)))
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: nil, lastFailedAttempt: failed,
                                             now: now.addingTimeInterval(WatchOwnFetch.retryInterval)))
    }

    func testAFailureInTheFutureDoesNotBlock() {
        // The clock was set back: don't lock the fetch out until the "future" failure has passed.
        XCTAssertTrue(WatchOwnFetch.isNeeded(glance: nil, lastFailedAttempt: now.addingTimeInterval(3600), now: now))
    }

    // MARK: - Background refresh

    func testBackgroundRefreshIsAskedForWhenTheReadingStopsBeingFresh() {
        let g = glance()
        XCTAssertGreaterThan(g.expiresAt.timeIntervalSince(now), WatchOwnFetch.minimumBackgroundGap)
        XCTAssertEqual(WatchOwnFetch.nextBackgroundRefresh(glance: g, now: now), g.expiresAt)
    }

    func testBackgroundRefreshIsNeverSoonerThanTheMinimumGap() {
        let g = glance()
        let nearlyOver = g.expiresAt.addingTimeInterval(-5 * 60)
        XCTAssertEqual(WatchOwnFetch.nextBackgroundRefresh(glance: g, now: nearlyOver),
                       nearlyOver.addingTimeInterval(WatchOwnFetch.minimumBackgroundGap))
        let later = now.addingTimeInterval(4 * 3600)
        XCTAssertEqual(WatchOwnFetch.nextBackgroundRefresh(glance: g, now: later),
                       later.addingTimeInterval(WatchOwnFetch.minimumBackgroundGap))
        XCTAssertEqual(WatchOwnFetch.nextBackgroundRefresh(glance: nil, now: now),
                       now.addingTimeInterval(WatchOwnFetch.minimumBackgroundGap))
    }

    // MARK: - What the watch says when it cannot fetch

    func testLocationIssuesBecomeWatchProblems() {
        XCTAssertEqual(WatchFetchProblem(issue: .permissionDenied), .permissionDenied)
        XCTAssertEqual(WatchFetchProblem(issue: .servicesDisabled), .servicesDisabled)
        XCTAssertEqual(WatchFetchProblem(issue: .gpsUnavailable), .locationUnavailable)
        XCTAssertEqual(WatchFetchProblem(issue: .noManualPlace), .locationUnavailable)
        XCTAssertEqual(WatchFetchProblem(issue: .ipUnavailable), .locationUnavailable)
    }

    func testOnlyTheMissingPermissionAsksForIt() {
        let all: [WatchFetchProblem] = [.needsPermission, .permissionDenied, .servicesDisabled, .locationUnavailable, .forecastUnavailable]
        XCTAssertEqual(all.filter(\.asksForPermission), [.needsPermission])
        XCTAssertEqual(WatchFetchProblem.needsPermission.actionTitle, "Konuma izin ver")
        XCTAssertEqual(WatchFetchProblem.forecastUnavailable.actionTitle, "Tekrar dene")
        for problem in all {
            XCTAssertFalse(problem.message.isEmpty)
            XCTAssertFalse(problem.message.contains("iPhone"), problem.message)
        }
    }

    func testTheEmptyScreenNoLongerSendsYouToTheIPhone() {
        XCTAssertFalse(WatchGlance.noDataMessage.contains("iPhone"))
        XCTAssertFalse(WatchGlance.expiredMessage.contains("iPhone"))
    }
}
