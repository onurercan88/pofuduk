import XCTest
@testable import PofudukCore

final class WatchComplicationTests: XCTestCase {
    let now = TestClock.date(hour: 9)

    private func glance(now at: Date? = nil, retrievedAt: Date? = nil, hourly: [HourlyForecast]? = nil) -> WatchGlance {
        let at = at ?? now
        let hours = hourly ?? TestClock.hours { i, t in
            HourlyForecast(time: t, temperature: 12 + Double(min(i, 24 - i)) * 0.6, condition: .clear,
                           precipitationProbability: 0, precipitationMm: 0)
        }
        var snap = TestClock.snapshot(hourly: hours, now: at, retrievedAt: retrievedAt)
        snap.place.source = .manual
        return WatchGlanceBuilder.make(snapshot: snap, now: at)
    }

    // MARK: - Content

    func testFreshShowsTemperatureConditionAndSentence() {
        let g = glance()
        let c = WatchComplicationContent(glance: g, at: now)
        XCTAssertEqual(c.state, .fresh)
        XCTAssertEqual(c.temperature, "20°")
        XCTAssertEqual(c.conditionTitle, "Güneşli")
        XCTAssertEqual(c.condition, .clear)
        XCTAssertEqual(c.placeName, "Kadıköy, İstanbul")
        XCTAssertEqual(c.inlineText, "20° Güneşli")
        XCTAssertEqual(c.headline, "20° Güneşli")
        XCTAssertEqual(c.summary, g.summary)
        XCTAssertEqual(c.detail, "Bugün için yağış beklenmiyor.")
        XCTAssertNil(c.ageLine)
    }

    func testRectangularDetailIsThePrecipitationOutlookNotTheRange() {
        let hourly = TestClock.hours { i, t in
            let wet = (14...16).contains(i)
            return HourlyForecast(time: t, temperature: 14, condition: wet ? .rain : .clear,
                                  precipitationProbability: wet ? 85 : 3, precipitationMm: wet ? 1.2 : 0)
        }
        let g = glance(hourly: hourly)
        XCTAssertTrue(g.summary.contains("sıcaklık"), g.summary)
        let c = WatchComplicationContent(glance: g, at: now)
        XCTAssertTrue(c.detail.contains("yağmur"), c.detail)
        XCTAssertFalse(c.detail.contains("sıcaklık"), c.detail)
        XCTAssertTrue(c.detail.hasSuffix("."), c.detail)
    }

    func testOutlookKeepsAOneSentenceSummaryAndTimes() {
        XCTAssertEqual(WatchComplicationContent.outlook(of: "Bugün için yağış beklenmiyor."), "Bugün için yağış beklenmiyor.")
        XCTAssertEqual(WatchComplicationContent.outlook(of: "Bugün 16 ile 24 derece. Saat 14.00 sonrasında yağmur ihtimali yüzde 60 civarında."),
                       "Saat 14.00 sonrasında yağmur ihtimali yüzde 60 civarında.")
        XCTAssertEqual(WatchComplicationContent.outlook(of: ""), "")
    }

    func testStaleSaysItIsOldInEveryFamily() {
        let c = WatchComplicationContent(glance: glance(), at: now.addingTimeInterval(3 * 3600))
        XCTAssertEqual(c.state, .stale)
        XCTAssertEqual(c.staleClock, "09.00")
        XCTAssertEqual(c.inlineText, "20° · eski veri 09.00")
        XCTAssertEqual(c.ageLine, "Eski veri · 09.00")
        // The sentence is as old as the reading: the age takes its place.
        XCTAssertEqual(c.detail, "Eski veri · 09.00")
        XCTAssertTrue(c.accessibilityLabel.contains("Eski veri, saat 09.00 itibarıyla."), c.accessibilityLabel)
    }

    func testExpiredShowsNoWeather() {
        let c = WatchComplicationContent(glance: glance(), at: now.addingTimeInterval(7 * 3600))
        XCTAssertEqual(c.state, .expired)
        XCTAssertEqual(c.temperature, "--")
        XCTAssertEqual(c.conditionTitle, "")
        XCTAssertNil(c.condition)
        XCTAssertEqual(c.summary, "")
        XCTAssertEqual(c.inlineText, "Güncel veri yok")
        XCTAssertEqual(c.headline, "Güncel veri yok")
        XCTAssertEqual(c.detail, "")
        XCTAssertFalse(c.accessibilityLabel.contains("derece"), c.accessibilityLabel)
        XCTAssertTrue(c.accessibilityLabel.contains("Güncel veri yok"), c.accessibilityLabel)
    }

    func testNewDayShowsNoWeatherEvenWhenTheDataIsMinutesOld() {
        let late = TestClock.date(hour: 23, minute: 50)
        let c = WatchComplicationContent(glance: glance(now: late), at: TestClock.date(hour: 0, minute: 10, day: 15))
        XCTAssertEqual(c.state, .expired)
        XCTAssertEqual(c.temperature, "--")
    }

    func testNoDataYet() {
        let c = WatchComplicationContent(glance: nil, at: now)
        XCTAssertEqual(c.state, .noData)
        XCTAssertEqual(c.temperature, "--")
        XCTAssertEqual(c.inlineText, "Pofuduk: veri yok")
        XCTAssertEqual(c.headline, "Veri yok")
        XCTAssertEqual(c.accessibilityLabel, "Pofuduk. Pofuduk'u iPhone'unda bir kez aç.")
    }

    func testAccessibilityLabelIsTheWatchAppsOwn() {
        let g = glance()
        XCTAssertEqual(WatchComplicationContent(glance: g, at: now).accessibilityLabel, g.accessibilityLabel(at: now))
    }

    func testNegativeTemperatureKeepsItsSign() {
        var g = glance()
        g.temperature = -3.4
        XCTAssertEqual(WatchComplicationContent(glance: g, at: now).temperature, "-3°")
    }

    // MARK: - When the data stops being shown

    func testExpiredFromMatchesTheFreshnessRule() {
        let g = glance()
        let from = g.expiredFrom
        XCTAssertEqual(g.freshness(at: from.addingTimeInterval(-1)), .stale)
        XCTAssertEqual(g.freshness(at: from), .expired)
        // Retrieved 09.00: six hours later (15.00), before the day ends.
        XCTAssertEqual(from, TestClock.date(hour: 15))
    }

    func testExpiredFromIsMidnightWhenTheDayEndsFirst() {
        let late = TestClock.date(hour: 21)
        let g = glance(now: late)
        XCTAssertEqual(g.expiredFrom, TestClock.date(hour: 0, day: 15))
        XCTAssertEqual(g.freshness(at: g.expiredFrom.addingTimeInterval(-1)), .stale)
        XCTAssertEqual(g.freshness(at: g.expiredFrom), .expired)
    }

    func testExpiredFromCountsFromRetrievalNotFromTheSummary() {
        let g = glance(retrievedAt: now.addingTimeInterval(-2 * 3600))
        // Retrieved 07.00 → 13.00.
        XCTAssertEqual(g.expiredFrom, TestClock.date(hour: 13))
    }

    // MARK: - Timeline

    func testTimelineListsTheMomentsTheContentChanges() {
        let g = glance()
        let plan = WatchTimelinePlan(glance: g, now: now)
        XCTAssertEqual(plan.entryDates, [now, g.expiresAt, g.expiredFrom])
        XCTAssertNil(plan.reloadAfter)
        let states = plan.entryDates.map { WatchComplicationContent(glance: g, at: $0).state }
        XCTAssertEqual(states, [.fresh, .stale, .expired])
    }

    func testTimelineStartingWhenStaleHasNoFreshEntry() {
        let g = glance()
        let later = now.addingTimeInterval(2 * 3600)
        let plan = WatchTimelinePlan(glance: g, now: later)
        XCTAssertEqual(plan.entryDates, [later, g.expiredFrom])
        XCTAssertEqual(plan.entryDates.map { WatchComplicationContent(glance: g, at: $0).state }, [.stale, .expired])
    }

    func testTimelineSkipsTheStaleStepWhenTheDayEndsFirst() {
        // Retrieved 23.50, fresh until 00.20, but the new day starts at 00.00.
        let late = TestClock.date(hour: 23, minute: 50)
        let g = glance(now: late)
        let plan = WatchTimelinePlan(glance: g, now: late)
        XCTAssertEqual(plan.entryDates, [late, TestClock.date(hour: 0, day: 15)])
        XCTAssertEqual(plan.entryDates.map { WatchComplicationContent(glance: g, at: $0).state }, [.fresh, .expired])
    }

    func testTimelineEntriesAreStrictlyIncreasing() {
        let g = glance()
        let dates = WatchTimelinePlan(glance: g, now: now).entryDates
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(Set(dates).count, dates.count)
    }

    func testTimelineWithNothingToShowLooksAgainLater() {
        let none = WatchTimelinePlan(glance: nil, now: now)
        XCTAssertEqual(none.entryDates, [now])
        XCTAssertEqual(none.reloadAfter, now.addingTimeInterval(2 * 3600))

        let tooOld = now.addingTimeInterval(7 * 3600)
        let expired = WatchTimelinePlan(glance: glance(), now: tooOld)
        XCTAssertEqual(expired.entryDates, [tooOld])
        XCTAssertEqual(expired.reloadAfter, tooOld.addingTimeInterval(2 * 3600))
    }
}
