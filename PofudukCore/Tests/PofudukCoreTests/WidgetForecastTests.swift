import XCTest
@testable import PofudukCore

final class WidgetForecastTests: XCTestCase {
    private let eleven = TestClock.date(hour: 11)

    // MARK: - What is kept

    func testDemoAndEmptyForecastsAreRefused() {
        XCTAssertNil(WidgetForecast(MockWeatherData.snapshot(.sunny, now: eleven)))
        XCTAssertNil(WidgetForecast(WidgetData.snapshot(.sunny, eleven) { $0.hourly = [] }))
        // Hours, but none of them near the time of the fetch.
        XCTAssertNil(WidgetForecast(WidgetData.snapshot(.sunny, eleven) { $0.hourly = Array($0.hourly.prefix(5)) }))
    }

    func testOnlyTheNeededHoursAndDaysAreKept() {
        let fetched = TestClock.date(hour: 11, minute: 20)
        let yesterday = TestClock.date(hour: 0, day: 13)
        let s = WidgetData.forecast(.sunny, fetched) { s in
            var day = s.daily[0]
            day.date = yesterday
            s.daily.insert(day, at: 0)
            s.expiresAt = fetched.addingTimeInterval(1234)
            s.crossCheckSource = .openMeteo
        }.snapshot
        XCTAssertEqual(s.hourly.first?.time, eleven)
        XCTAssertEqual(s.hourly.last?.time, TestClock.date(hour: 3, day: 16))
        XCTAssertEqual(s.hourly.count, 41)
        XCTAssertEqual(s.daily.map(\.date), [14, 15, 16].map { TestClock.date(hour: 0, day: $0) })
        XCTAssertEqual(s.expiresAt, fetched.addingTimeInterval(1234))
        XCTAssertEqual(s.crossCheckSource, .openMeteo)
        XCTAssertEqual(s.retrievedAt, fetched)
    }

    func testThePlaceIsKeptToAboutOneKilometre() {
        let s = WidgetData.forecast(.sunny, eleven) { $0.place.coordinate = Coordinate(latitude: 40.98765, longitude: 29.02512) }
        XCTAssertEqual(s.snapshot.place.coordinate, Coordinate(latitude: 40.99, longitude: 29.03))
        XCTAssertEqual(s.snapshot.place.displayName, "Kadıköy, İstanbul")
    }

    func testExpiresAfterTwelveHoursOrWithTheLastHour() {
        XCTAssertEqual(WidgetData.forecast(.sunny, eleven).expiredFrom, TestClock.date(hour: 23))
        let short = WidgetData.forecast(.sunny, eleven) { $0.hourly = Array($0.hourly.prefix(15)) }
        XCTAssertEqual(short.expiredFrom, TestClock.date(hour: 15))
    }

    // MARK: - Storage

    func testRoundTrip() throws {
        let f = WidgetData.forecast(.rainyAfternoon, eleven.addingTimeInterval(12.345)) { $0.crossCheckSource = .openMeteo }
        XCTAssertEqual(WidgetForecast.decode(try f.encoded()), f)
    }

    func testCorruptDataAndOtherFormatsReadAsNothing() throws {
        XCTAssertNil(WidgetForecast.decode(Data()))
        XCTAssertNil(WidgetForecast.decode(Data("{\"schemaVersion\":1}".utf8)))
        let text = String(decoding: try WidgetData.forecast(.sunny, eleven).encoded(), as: UTF8.self)
        let other = text.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":2")
        XCTAssertNotEqual(text, other)
        XCTAssertNil(WidgetForecast.decode(Data(other.utf8)))
    }

    func testSampleIsLabelledAndFromElevenOClock() {
        let now = TestClock.date(hour: 21, minute: 47)
        XCTAssertEqual(WidgetForecast.sampleMoment(now: now), eleven)
        let sample = WidgetForecast.sample(now: now)
        XCTAssertEqual(sample.snapshot.source, .demo)
        let content = WidgetContent(sample, at: WidgetForecast.sampleMoment(now: now))
        XCTAssertEqual(content.state, .reading)
        XCTAssertEqual(content.sentence, "14.00 gibi yağmur bekliyorum.")
        XCTAssertEqual(content.sourceText(appleName: "Apple Weather"), "Örnek veri")
    }

    // MARK: - Replacing

    private func moved(_ s: inout WeatherSnapshot) {
        s.place = Place(name: "Ankara", coordinate: Coordinate(latitude: 39.93, longitude: 32.86),
                        timeZoneIdentifier: "Europe/Istanbul", source: .manual)
    }

    func testTheSamePlaceIsReplacedOnlyByANewerForecast() {
        let stored = WidgetData.forecast(.sunny, eleven)
        let now = TestClock.date(hour: 12)
        func replaces(_ new: WidgetForecast) -> Bool { WidgetForecast.shouldReplace(stored: stored, new: new, now: now) }
        XCTAssertTrue(WidgetForecast.shouldReplace(stored: nil, new: stored, now: now))
        XCTAssertFalse(replaces(WidgetData.forecast(.cloudy, eleven)))
        XCTAssertFalse(replaces(WidgetData.forecast(.cloudy, eleven.addingTimeInterval(-60))))
        XCTAssertTrue(replaces(WidgetData.forecast(.cloudy, eleven.addingTimeInterval(1))))
    }

    func testAnotherPlaceAlwaysReplaces() {
        let stored = WidgetData.forecast(.sunny, eleven)
        let older = WidgetData.forecast(.sunny, TestClock.date(hour: 8), moved)
        XCTAssertTrue(WidgetForecast.shouldReplace(stored: stored, new: older, now: eleven))
    }

    /// The first load had no answer from the second source; the next one reads the same forecast from the cache and has it.
    func testTheSameForecastIsReplacedWhenItGainsTheSecondOpinion() {
        let plain = WidgetData.forecast(.sunny, eleven)
        let checked = WidgetData.forecast(.rainyAfternoon, eleven) { $0.crossCheckSource = .openMeteo }
        let now = TestClock.date(hour: 11, minute: 10)
        XCTAssertEqual(WidgetForecast.toStore(stored: plain, new: checked, now: now), checked)
        XCTAssertNil(WidgetForecast.toStore(stored: checked, new: plain, now: now), "the added rain is never lost")
        XCTAssertNil(WidgetForecast.toStore(stored: checked, new: checked, now: now))
        let older = WidgetData.forecast(.sunny, TestClock.date(hour: 10)) { $0.crossCheckSource = .openMeteo }
        XCTAssertNil(WidgetForecast.toStore(stored: plain, new: older, now: now))
    }

    /// Without a connection or a fix the same spot comes back as "Son bilinen konum" or without its district, with an old
    /// copy of the weather: only the label is taken over.
    func testTheSameSpotUnderAnotherLabelKeepsTheStoredWeather() {
        let stored = WidgetData.forecast(.rainyAfternoon, eleven) {
            $0.place.source = .gps
            $0.crossCheckSource = .openMeteo
        }
        let now = TestClock.date(hour: 12)
        for fetched in [eleven, TestClock.date(hour: 8)] {
            let copy = WidgetData.forecast(.sunny, fetched) {
                $0.place.source = .lastKnown
                $0.place.district = nil
            }
            XCTAssertFalse(WidgetForecast.shouldReplace(stored: stored, new: copy, now: now))
            var expected = stored.snapshot
            expected.place = copy.snapshot.place
            XCTAssertEqual(WidgetForecast.toStore(stored: stored, new: copy, now: now)?.snapshot, expected)
        }
        let newer = WidgetData.forecast(.sunny, now) { $0.place.source = .lastKnown }
        XCTAssertEqual(WidgetForecast.toStore(stored: stored, new: newer, now: now), newer)
        XCTAssertEqual(WidgetForecast.toStore(stored: nil, new: newer, now: now), newer)
        let elsewhere = WidgetData.forecast(.sunny, TestClock.date(hour: 8), moved)
        XCTAssertEqual(WidgetForecast.toStore(stored: stored, new: elsewhere, now: now), elsewhere)
    }

    /// The phone's clock was a day ahead and is right again: the widget must not sleep until the old date comes.
    func testAForecastFromTheFutureIsReplaced() {
        let stored = WidgetData.forecast(.sunny, TestClock.date(hour: 11, day: 15))
        let new = WidgetData.forecast(.sunny, eleven)
        XCTAssertTrue(WidgetForecast.shouldReplace(stored: stored, new: new, now: eleven))
        XCTAssertTrue(WidgetForecast.ownFetchMayReplace(asked: new.snapshot.place, stored: stored, new: new, now: eleven))
    }

    func testALateOwnFetchUndoesNothing() {
        let asked = WidgetData.forecast(.sunny, eleven)
        let new = WidgetData.forecast(.sunny, TestClock.date(hour: 13))
        let now = TestClock.date(hour: 13)
        func may(_ stored: WidgetForecast?) -> Bool {
            WidgetForecast.ownFetchMayReplace(asked: asked.snapshot.place, stored: stored, new: new, now: now)
        }
        XCTAssertTrue(may(asked))
        XCTAssertFalse(may(nil), "deleted meanwhile")
        XCTAssertFalse(may(WidgetData.forecast(.sunny, eleven, moved)), "another place meanwhile")
        XCTAssertFalse(may(WidgetData.forecast(.sunny, now)), "the app was faster")
    }

    // MARK: - Refreshing

    func testARefreshIsDueAfter110Minutes() {
        let stored = WidgetData.forecast(.sunny, eleven)
        let place = stored.snapshot.place
        func isDue(_ seconds: TimeInterval, _ place: Place) -> Bool {
            WidgetRefresh.isDue(stored: stored, place: place, now: eleven.addingTimeInterval(seconds))
        }
        XCTAssertFalse(isDue(0, place))
        XCTAssertFalse(isDue(109 * 60, place))
        XCTAssertTrue(isDue(110 * 60, place))
        XCTAssertTrue(isDue(-1, place), "clock set back")
        XCTAssertTrue(WidgetRefresh.isDue(stored: nil, place: place, now: eleven))

        var near = place
        near.coordinate = Coordinate(latitude: 40.9912, longitude: 29.0288)
        XCTAssertFalse(isDue(60, near), "the same ~1 km square")
        near.coordinate.latitude = 41.02
        XCTAssertTrue(isDue(60, near))
    }

    func testNextReload() {
        let stored = WidgetData.forecast(.sunny, eleven)
        func next(_ now: Date, failed: Bool = false) -> Date? {
            WidgetRefresh.nextReload(stored: stored, now: now, fetchFailed: failed)
        }
        XCTAssertNil(WidgetRefresh.nextReload(stored: nil, now: eleven, fetchFailed: true))
        XCTAssertEqual(next(TestClock.date(hour: 13), failed: true), TestClock.date(hour: 13, minute: 30))
        XCTAssertEqual(next(TestClock.date(hour: 11, minute: 5)), TestClock.date(hour: 12, minute: 50))
        XCTAssertEqual(next(TestClock.date(hour: 12, minute: 45)), TestClock.date(hour: 13))
    }
}
