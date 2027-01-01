import XCTest
@testable import PofudukCore

final class WidgetTimelineTests: XCTestCase {
    private func clock(_ dates: [Date]) -> [String] {
        dates.map { TurkishFormatting.clockTime($0, timeZone: TestClock.istanbul) }
    }

    func testEveryHourTheEndOfTheReadingAndTheEndOfAll() {
        let fetched = TestClock.date(hour: 11, minute: 10)
        let f = WidgetData.forecast(.sunny, fetched)
        let changes = WidgetTimeline.changes(f, after: fetched)
        XCTAssertEqual(clock(changes), ["11.40", "12.00", "13.00", "14.00", "15.00", "16.00", "17.00", "17.30", "18.00",
                                        "19.00", "20.00", "21.00", "22.00", "23.00", "23.10"])
        XCTAssertEqual(changes, Array(Set(changes)).sorted())
        XCTAssertEqual(changes.last, f.expiredFrom)
        XCTAssertEqual(WidgetTimeline.entryDates(f, now: fetched), [fetched] + changes)
    }

    func testTheLookChangesWithTheSun() {
        let sunrise = TestClock.date(hour: 7, minute: 30), sunset = TestClock.date(hour: 17, minute: 45)
        func sun(_ s: inout WeatherSnapshot) {
            s.daily[0].sunrise = sunrise
            s.daily[0].sunset = sunset
        }
        let day = WidgetData.forecast(.sunny, TestClock.date(hour: 14, minute: 30), sun)
        XCTAssertTrue(WidgetTimeline.changes(day, after: TestClock.date(hour: 17)).first == sunset)
        XCTAssertEqual(WidgetContent(day, at: TestClock.date(hour: 17)).theme, .sunny)
        XCTAssertEqual(WidgetContent(day, at: sunset).theme, .night)
        XCTAssertEqual(WidgetContent(day, at: sunset).mood, .sleeping)

        let night = WidgetData.forecast(.sunny, TestClock.date(hour: 1), sun)
        XCTAssertTrue(WidgetTimeline.changes(night, after: TestClock.date(hour: 7)).first == sunrise)
        XCTAssertEqual(WidgetContent(night, at: TestClock.date(hour: 7)).theme, .night)
        XCTAssertEqual(WidgetContent(night, at: sunrise).theme, .sunny)
        XCTAssertFalse(WidgetTimeline.changes(night, after: TestClock.date(hour: 1)).contains(sunset), "after the end of all")
    }

    func testAMomentThatIsAChangeItselfIsNotRepeated() {
        let f = WidgetData.forecast(.sunny, TestClock.date(hour: 11))
        XCTAssertEqual(clock(WidgetTimeline.changes(f, after: TestClock.date(hour: 21))), ["22.00", "23.00"])
        XCTAssertEqual(WidgetTimeline.changes(f, after: f.expiredFrom), [])
        XCTAssertEqual(WidgetTimeline.entryDates(f, now: f.expiredFrom), [f.expiredFrom])
    }

    func testTheEndOfTheReadingIsLeftOutJustBeforeAStoredHour() {
        func first(_ minute: Int) -> String {
            let fetched = TestClock.date(hour: 11, minute: minute)
            return clock(WidgetTimeline.changes(WidgetData.forecast(.sunny, fetched), after: fetched))[0]
        }
        XCTAssertEqual(first(24), "11.54")
        XCTAssertEqual(first(25), "12.00")
        XCTAssertEqual(first(30), "12.00")
        XCTAssertEqual(first(31), "12.00")
    }

    func testAnHourWithoutASuccessorEndsAfterAnHour() {
        let fetched = TestClock.date(hour: 11)
        let f = WidgetData.forecast(.sunny, fetched) { s in
            s.hourly.removeAll { $0.time == TestClock.date(hour: 14) || $0.time > TestClock.date(hour: 16) }
        }
        XCTAssertEqual(clock(WidgetTimeline.changes(f, after: fetched)), ["11.30", "12.00", "13.00", "14.00", "15.00", "16.00", "17.00"])
        XCTAssertEqual(WidgetContent(f, at: TestClock.date(hour: 14)).state, .asleep)
        XCTAssertEqual(WidgetContent(f, at: TestClock.date(hour: 15)).state, .forecast)
        XCTAssertEqual(WidgetContent(f, at: TestClock.date(hour: 17)).state, .asleep)
    }

    /// The entries are the stored hours, also where they are not the clock's.
    func testHalfHourZone() {
        let fetched = TestClock.date(hour: 11)   // 13.30 in India
        let f = WidgetData.forecast(.sunny, fetched) { $0.place.timeZoneIdentifier = "Asia/Kolkata" }
        let changes = WidgetTimeline.changes(f, after: TestClock.date(hour: 12))
        XCTAssertEqual(changes.first, TestClock.date(hour: 13))
        XCTAssertEqual(WidgetContent(f, at: changes[0]).forecastNote, "15.30 tahmini")
        XCTAssertEqual(WidgetContent(f, at: changes[0]).hours.first?.label, "16.30")
    }

    func testNoForecastHasOneEntry() {
        let now = TestClock.date(hour: 11)
        XCTAssertEqual(WidgetTimeline.entryDates(nil, now: now), [now])
    }
}
