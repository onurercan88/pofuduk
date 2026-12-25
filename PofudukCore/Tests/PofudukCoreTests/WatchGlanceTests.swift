import XCTest
@testable import PofudukCore

final class WatchGlanceTests: XCTestCase {
    let now = TestClock.date(hour: 9)

    private func dryHours(_ now: Date) -> [HourlyForecast] {
        TestClock.hours { i, t in
            HourlyForecast(time: t, temperature: 12 + Double(min(i, 24 - i)) * 0.6, condition: .clear,
                           precipitationProbability: 0, precipitationMm: 0)
        }
    }

    private func glance(hourly: [HourlyForecast]? = nil, current: CurrentWeather? = nil, now: Date? = nil,
                        source: WeatherDataSource = .openMeteo, cross: WeatherDataSource? = nil,
                        placeSource: LocationSource = .manual,
                        attribution: WatchAppleAttribution? = nil) -> WatchGlance {
        let at = now ?? self.now
        var snap = TestClock.snapshot(hourly: hourly ?? dryHours(at), current: current, now: at, source: source)
        snap.crossCheckSource = cross
        snap.place.source = placeSource
        return WatchGlanceBuilder.make(snapshot: snap, now: at, attribution: attribution)
    }

    private func rainy(probability: Int, from: Int = 14, to: Int = 16, condition: WeatherCondition = .rain) -> [HourlyForecast] {
        TestClock.hours { i, t in
            let wet = (from...to).contains(i)
            return HourlyForecast(time: t, temperature: 14, condition: wet ? condition : .clear,
                                  precipitationProbability: wet ? probability : 3, precipitationMm: wet ? 1.2 : 0)
        }
    }

    // MARK: - Summary

    func testDryMorningSummaryGivesRangeAndNoRain() {
        let g = glance()
        XCTAssertTrue(g.summary.hasPrefix("Bugün sıcaklık"), g.summary)
        XCTAssertTrue(g.summary.hasSuffix("Bugün için yağış beklenmiyor."), g.summary)
        XCTAssertEqual(g.theme, .sunny)
        XCTAssertEqual(g.mood, .happy)
        XCTAssertNotNil(g.low)
        XCTAssertNotNil(g.high)
    }

    func testLikelyRainNamesTheStartTime() {
        let g = glance(hourly: rainy(probability: 80))
        XCTAssertTrue(g.summary.contains("Saat 14.00 civarında yağmur başlaması bekleniyor ve yaklaşık 3 saat sürebilir."), g.summary)
        // Dry now: the look stays sunny, the wording carries the rain.
        XCTAssertEqual(g.theme, .sunny)
    }

    func testPossibleRainKeepsOnlyTheFirstPart() {
        let g = glance(hourly: rainy(probability: 40))
        XCTAssertTrue(g.summary.contains("Saat 14.00 sonrasında yağmur ihtimali yüzde 40 civarında."), g.summary)
        XCTAssertFalse(g.summary.contains("Kesin değil"), g.summary)
    }

    func testPossibleRainWhileItIsFallingStartsWithTheRainNow() {
        let current = CurrentWeather(time: now, temperature: 11, feelsLike: 11, condition: .drizzle, humidity: 90, windSpeedKmh: 8)
        let hour = Calendar(identifier: .gregorian).dateComponents(in: TestClock.istanbul, from: now).hour!
        let g = glance(hourly: rainy(probability: 40, from: hour, to: hour + 1), current: current)
        XCTAssertTrue(g.summary.hasSuffix("Şu sıralar çisenti var; sürüp sürmeyeceği kesin değil, yağış ihtimali yüzde 40 civarında."), g.summary)
    }

    /// The watch has no umbrella sentence that would tell the end of the possible hours.
    func testRainNowIsToldWithItsLength() {
        let current = CurrentWeather(time: now, temperature: 11, feelsLike: 11, condition: .rain, humidity: 90, windSpeedKmh: 8)
        let hour = Calendar(identifier: .gregorian).dateComponents(in: TestClock.istanbul, from: now).hour!
        var hours = rainy(probability: 80, from: hour, to: hour + 4)
        for i in (hour + 2)...(hour + 4) { hours[i].precipitationProbability = 40 }
        let g = glance(hourly: hours, current: current)
        XCTAssertTrue(g.summary.hasSuffix("Şu sıralar yağmur var ve yaklaşık 2 saat sürebilir."), g.summary)
    }

    func testRainingNowAndDryAfterwardsIsNotCalledDry() {
        let current = CurrentWeather(time: now, temperature: 11, feelsLike: 11, condition: .rain, humidity: 90, windSpeedKmh: 8)
        let g = glance(current: current)
        XCTAssertTrue(g.summary.hasSuffix("Şu anki yağışın ardından bugün başka yağış beklenmiyor."), g.summary)
        XCTAssertEqual(g.theme, .rainy)
    }

    func testAfternoonSummaryTalksAboutTheRestOfTheDay() {
        let afternoon = TestClock.date(hour: 15)
        let g = glance(now: afternoon)
        XCTAssertTrue(g.summary.contains("Günün geri kalanında"), g.summary)
        XCTAssertTrue(g.summary.hasSuffix("Günün geri kalanında yağış beklenmiyor."), g.summary)
    }

    func testThunderstormLaterMakesTheMoodWarning() {
        let g = glance(hourly: rainy(probability: 85, from: 15, to: 17, condition: .thunderstorm))
        XCTAssertEqual(g.mood, .warning)
        XCTAssertTrue(g.summary.contains("gök gürültülü sağanak"), g.summary)
    }

    func testSnowKeepsSnowWording() {
        let hourly = TestClock.hours { i, t in
            let wet = (10...13).contains(i)
            return HourlyForecast(time: t, temperature: -2, condition: wet ? .snow : .cloudy,
                                  precipitationProbability: wet ? 85 : 5, precipitationMm: wet ? 0.8 : 0)
        }
        let g = glance(hourly: hourly)
        XCTAssertTrue(g.summary.contains("kar başlaması bekleniyor"), g.summary)
    }

    func testSummaryHasNoGreetingOrClosing() {
        let g = glance(hourly: rainy(probability: 80))
        for forbidden in ["Günaydın", "Ben Pofuduk", "Şemsiyeni unutma", "MGM"] {
            XCTAssertFalse(g.summary.contains(forbidden), g.summary)
        }
    }

    func testConditionTitleIsCapitalised() {
        XCTAssertEqual(glance().conditionTitle, "Güneşli")
        var g = glance()
        g.condition = .drizzle
        XCTAssertEqual(g.conditionTitle, "Çisentili")
        g.condition = .partlyCloudy
        XCTAssertEqual(g.conditionTitle, "Parçalı bulutlu")
    }

    func testLocationNote() {
        XCTAssertNil(glance(placeSource: .gps).locationNote)
        XCTAssertEqual(glance(placeSource: .ipApproximate).locationNote, "Yaklaşık konum")
        XCTAssertEqual(glance(placeSource: .lastKnown).locationNote, "Son bilinen konum")
    }

    // MARK: - Freshness

    func testFreshInsideTheForecastWindow() {
        let g = glance()
        XCTAssertEqual(g.freshness(at: now), .fresh)
        XCTAssertEqual(g.freshness(at: now.addingTimeInterval(29 * 60)), .fresh)
        XCTAssertEqual(g.freshnessLine(at: now), "Güncelleme: 09.00")
    }

    func testStaleAfterTheWindowButWithinSixHours() {
        let g = glance()
        XCTAssertEqual(g.freshness(at: now.addingTimeInterval(30 * 60)), .stale)
        XCTAssertEqual(g.freshness(at: now.addingTimeInterval(5 * 3600 + 59 * 60)), .stale)
        XCTAssertEqual(g.freshnessLine(at: now.addingTimeInterval(2 * 3600)), "Eski veri · 09.00 itibarıyla")
        XCTAssertTrue(g.showsWeather(at: now.addingTimeInterval(2 * 3600)))
    }

    func testExpiredAfterSixHours() {
        let g = glance()
        let later = now.addingTimeInterval(6 * 3600)
        XCTAssertEqual(g.freshness(at: later), .expired)
        XCTAssertFalse(g.showsWeather(at: later))
        XCTAssertEqual(g.freshnessLine(at: later), "Güncel veri yok")
    }

    func testExpiredWhenANewDayStarts() {
        let lateEvening = TestClock.date(hour: 23, minute: 50)
        let g = glance(now: lateEvening)
        XCTAssertEqual(g.freshness(at: lateEvening.addingTimeInterval(5 * 60)), .fresh)
        // 00.10: the data is only 20 minutes old, but "bugün" is another day now.
        XCTAssertEqual(g.freshness(at: TestClock.date(hour: 0, minute: 10, day: 15)), .expired)
    }

    func testSixHourLimitCountsFromRetrievalNotFromTheSummary() {
        var snap = TestClock.snapshot(hourly: dryHours(now), now: now, retrievedAt: now.addingTimeInterval(-2 * 3600))
        snap.place.source = .manual
        let g = WatchGlanceBuilder.make(snapshot: snap, now: now)
        // Retrieved 07.00, summary written 09.00: expired at 13.00, not at 15.00.
        XCTAssertEqual(g.freshness(at: TestClock.date(hour: 12, minute: 59)), .stale)
        XCTAssertEqual(g.freshness(at: TestClock.date(hour: 13)), .expired)
    }

    // MARK: - Accessibility

    func testAccessibilityLabelFresh() {
        let g = glance(placeSource: .ipApproximate)
        let label = g.accessibilityLabel(at: now)
        XCTAssertTrue(label.hasPrefix("Kadıköy, İstanbul."), label)
        XCTAssertTrue(label.contains("Yaklaşık konum"), label)
        XCTAssertTrue(label.contains("Şu an 20 derece, hava güneşli."), label)
        XCTAssertTrue(label.hasSuffix("Güncelleme saati 09.00."), label)
    }

    func testAccessibilityLabelStaleSaysItIsOld() {
        let g = glance()
        let label = g.accessibilityLabel(at: now.addingTimeInterval(3 * 3600))
        XCTAssertTrue(label.contains("Eski veri, saat 09.00 itibarıyla."), label)
        XCTAssertTrue(label.contains("O saatte 20 derece"), label)
        XCTAssertFalse(label.contains("Şu an"), label)
    }

    func testAccessibilityLabelExpiredHasNoWeather() {
        let g = glance()
        let label = g.accessibilityLabel(at: now.addingTimeInterval(7 * 3600))
        XCTAssertTrue(label.hasSuffix(WatchGlance.expiredMessage), label)
        XCTAssertFalse(label.contains("derece"), label)
    }

    func testDemoIsLabelled() {
        let snap = MockWeatherData.snapshot(.sunny, now: now)
        let g = WatchGlanceBuilder.make(snapshot: snap, now: now)
        XCTAssertTrue(g.isDemo)
        XCTAssertTrue(g.accessibilityLabel(at: now).hasPrefix("Örnek veri."))
        XCTAssertEqual(g.sourceCredits().map(\.kind), [.demo])
        XCTAssertEqual(g.sourceCredits().first?.text, "Kaynak: Örnek veri")
    }

    // MARK: - Sources

    private let attribution = WatchAppleAttribution(
        serviceName: "Apple Weather",
        markLightURL: URL(string: "https://example.test/light.png"),
        markDarkURL: URL(string: "https://example.test/dark.png"),
        legalPageURL: URL(string: "https://example.test/legal")!)

    func testAppleForecastCredit() {
        let g = glance(source: .appleWeather, attribution: attribution)
        XCTAssertEqual(g.sourceCredits().map(\.kind), [.appleWeather])
        XCTAssertEqual(g.sourceCredits().first?.url, URL(string: "https://example.test/legal"))
        XCTAssertEqual(g.attribution, attribution)
    }

    func testAppleWithOpenMeteoSecondOpinionNeedsBothCredits() {
        let g = glance(source: .appleWeather, cross: .openMeteo, attribution: attribution)
        let credits = g.sourceCredits()
        XCTAssertEqual(credits.map(\.kind), [.appleWeather, .openMeteo])
        XCTAssertEqual(credits[1].text, "Yağış kontrolü: Open-Meteo.com (CC BY 4.0)")
        XCTAssertEqual(credits[1].url, URL(string: "https://open-meteo.com/"))
    }

    func testOpenMeteoForecastCheckedByAppleCreditsBoth() {
        let g = glance(source: .openMeteo, cross: .appleWeather, attribution: attribution)
        let credits = g.sourceCredits()
        XCTAssertEqual(credits.map(\.kind), [.openMeteo, .appleWeather])
        XCTAssertEqual(credits[0].text, "Hava verisi: Open-Meteo.com (CC BY 4.0)")
        XCTAssertEqual(credits[1].text, "Anlık durum doğrulaması: Apple Weather")
        XCTAssertNotNil(g.attribution)
    }

    func testOpenMeteoOnlyCarriesNoAppleAttribution() {
        let g = glance(source: .openMeteo, attribution: attribution)
        XCTAssertNil(g.attribution)
        XCTAssertEqual(g.sourceCredits().map(\.kind), [.openMeteo])
    }

    func testAppleCreditFallsBackToTheLegalPage() {
        let g = glance(source: .appleWeather)
        XCTAssertNil(g.attribution)
        XCTAssertEqual(g.sourceCredits().first?.url, WatchGlance.appleLegalPage)
    }

    // MARK: - Transport

    func testEncodingRoundTrip() throws {
        let g = glance(hourly: rainy(probability: 80), source: .appleWeather, cross: .openMeteo, attribution: attribution)
        let decoded = try WatchGlance.decode(try g.encoded())
        XCTAssertEqual(decoded, g)
    }

    func testEncodedGlanceIsSmall() throws {
        let data = try glance(source: .appleWeather, cross: .openMeteo, attribution: attribution).encoded()
        XCTAssertLessThan(data.count, 2048)
    }

    func testNewerSchemaIsRejected() throws {
        var g = glance()
        g.schemaVersion = WatchGlance.currentSchemaVersion + 1
        XCTAssertThrowsError(try WatchGlance.decode(try g.encoded())) {
            XCTAssertEqual($0 as? WatchGlanceError, .unsupportedSchema(WatchGlance.currentSchemaVersion + 1))
        }
    }

    func testGarbageIsRejected() {
        XCTAssertThrowsError(try WatchGlance.decode(Data("nope".utf8)))
        XCTAssertThrowsError(try WatchGlance.decode(Data("{\"schemaVersion\":1}".utf8)))
    }
}
