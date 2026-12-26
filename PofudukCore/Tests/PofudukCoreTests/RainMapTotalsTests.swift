import XCTest
@testable import PofudukCore

/// "Toplam yağış": the cases of the Android `RainMapTotalsTest` (plus a few more), so both apps tell the same numbers.
final class RainMapTotalsTests: XCTestCase {
    /// 2026-12-10 20:00 UTC = 23.00 in İstanbul.
    private let start = Date(timeIntervalSince1970: 1_796_932_800)

    private func at(_ index: Int) -> Date { start.addingTimeInterval(Double(index) * 3600) }

    private func hour(_ index: Int, _ mm: Double?, _ condition: WeatherCondition = .rain) -> HourlyForecast {
        HourlyForecast(time: at(index), temperature: 3, condition: condition, precipitationMm: mm)
    }

    private func total(_ hours: [HourlyForecast], from: Int = 0, until: Int = 24) -> RainMapTotals.Amount {
        RainMapTotals.total(hours, from: at(from), until: at(until))
    }

    func testAddsTheHoursThatBeginInsideTheWindowAndLeavesTheEndOut() {
        let hours = (0..<6).map { hour($0, 1) }
        XCTAssertEqual(total(hours).rainMm, 6, accuracy: 1e-9)
        // hours 1, 2 and 3: the window ends where hour 4 begins
        XCTAssertEqual(total(hours, from: 1, until: 4).rainMm, 3, accuracy: 1e-9)
        XCTAssertEqual(total(hours, from: 6, until: 9).rainMm, 0, accuracy: 1e-9)
    }

    func testAnHourBeforeTheWindowDoesNotCount() {
        XCTAssertEqual(total([hour(-1, 5), hour(0, 2)]).rainMm, 2, accuracy: 1e-9)
    }

    func testSnowHoursCountInCentimetresAtSevenCmForTenMmOfWater() {
        let amount = total([hour(0, 10, .snow), hour(1, 5, .snow)])
        XCTAssertEqual(amount.snowCm, 10.5, accuracy: 1e-9)
        XCTAssertEqual(amount.rainMm, 0, accuracy: 1e-9)
    }

    func testSleetAndAnUnclassifiedWetHourAreRain() {
        let amount = total([hour(0, 2, .sleet), hour(1, 1.5, .cloudy), hour(2, 1, .hail), hour(3, 0.5, .thunderstorm)])
        XCTAssertEqual(amount.rainMm, 5, accuracy: 1e-9)
        XCTAssertEqual(amount.snowCm, 0, accuracy: 1e-9)
    }

    func testHoursWithoutAnAmountOrWithZeroAddNothing() {
        let hours = [hour(0, nil), hour(1, 0), hour(2, -1), hour(3, 1), hour(4, .nan), hour(5, .infinity)]
        XCTAssertEqual(total(hours).rainMm, 1, accuracy: 1e-9)
    }

    func testRainAndSnowInOneWindowAreToldApart() {
        let amount = total([hour(0, 4), hour(1, 3, .snow)])
        XCTAssertEqual(amount.rainMm, 4, accuracy: 1e-9)
        XCTAssertEqual(amount.snowCm, 2.1, accuracy: 1e-9)
        XCTAssertEqual(RainMapTotals.lines(amount), ["Yaklaşık 4 mm yağmur", "Yaklaşık 2 cm kar"])
    }

    func testADryWindowSaysSo() {
        let amount = total([hour(0, 0.04), hour(1, nil)])
        XCTAssertTrue(amount.isDry)
        XCTAssertEqual(RainMapTotals.lines(amount), ["Yağış beklenmiyor"])
        XCTAssertEqual(RainMapTotals.spoken(amount), "yağış beklenmiyor")
    }

    func testAnEmptyForecastIsDry() {
        XCTAssertTrue(total([]).isDry)
    }

    func testMillimetresAreWrittenWithACommaBelowTenAndWholeFromTen() {
        func rain(_ mm: Double) -> String { RainMapTotals.lines(.init(rainMm: mm, snowCm: 0))[0] }
        XCTAssertEqual(rain(0.5), "1 mm'den az yağmur")
        XCTAssertEqual(rain(0.99), "1 mm'den az yağmur")
        XCTAssertEqual(rain(1), "Yaklaşık 1 mm yağmur")
        XCTAssertEqual(rain(2.44), "Yaklaşık 2,4 mm yağmur")
        XCTAssertEqual(rain(3), "Yaklaşık 3 mm yağmur")
        XCTAssertEqual(rain(2.96), "Yaklaşık 3 mm yağmur")
        XCTAssertEqual(rain(9.96), "Yaklaşık 10 mm yağmur")
        XCTAssertEqual(rain(10), "Yaklaşık 10 mm yağmur")
        XCTAssertEqual(rain(12.4), "Yaklaşık 12 mm yağmur")
        XCTAssertEqual(rain(129.7), "Yaklaşık 130 mm yağmur")
    }

    func testSnowIsToldInWholeCentimetresAndUnderOneCentimetreAsLessThanOne() {
        func snow(_ cm: Double) -> String { RainMapTotals.lines(.init(rainMm: 0, snowCm: cm))[0] }
        XCTAssertEqual(snow(0.35), "1 cm'den az kar")
        XCTAssertEqual(snow(1), "Yaklaşık 1 cm kar")
        XCTAssertEqual(snow(2.6), "Yaklaşık 3 cm kar")
        XCTAssertEqual(snow(14.7), "Yaklaşık 15 cm kar")
    }

    func testTheThresholdsMatchTheWetHourOfTheRestOfTheApp() {
        XCTAssertFalse(RainMapTotals.Amount(rainMm: 0.09, snowCm: 0).hasRain)
        XCTAssertTrue(RainMapTotals.Amount(rainMm: 0.1, snowCm: 0).hasRain)
        // 0.1 mm of snow water is 0.07 cm
        XCTAssertFalse(RainMapTotals.Amount(rainMm: 0, snowCm: 0.06).hasSnow)
        XCTAssertTrue(RainMapTotals.Amount(rainMm: 0, snowCm: 0.07).hasSnow)
    }

    func testTheSpokenSentenceSpellsTheUnitsOut() {
        XCTAssertEqual(RainMapTotals.spoken(.init(rainMm: 4, snowCm: 2.1)),
                       "yaklaşık 4 milimetre yağmur, yaklaşık 2 santimetre kar")
        XCTAssertEqual(RainMapTotals.spoken(.init(rainMm: 2.44, snowCm: 0)), "yaklaşık 2,4 milimetre yağmur")
        XCTAssertEqual(RainMapTotals.spoken(.init(rainMm: 0.5, snowCm: 0.35)),
                       "1 milimetreden az yağmur, 1 santimetreden az kar")
    }

    func testAMadeUpHugeAmountDoesNotCrash() {
        let amount = total([hour(0, 1e300), hour(1, 1e300, .snow)])
        XCTAssertFalse(RainMapTotals.lines(amount).isEmpty)
        XCTAssertEqual(RainMapTotals.rainText(.greatestFiniteMagnitude), "Yaklaşık 1000000 mm yağmur")
    }

    func testTheWindowRunsFromTheFirstImageToTheEndOfTheShownOne() throws {
        let starts = (0..<24).map(at)
        let upTo = try XCTUnwrap(RainMapTotals.window(frameStarts: starts, shownIndex: 3, wholeMap: false))
        XCTAssertEqual(upTo.from, at(0))
        XCTAssertEqual(upTo.until, at(4))  // the shown hour (index 3) is included
        let whole = try XCTUnwrap(RainMapTotals.window(frameStarts: starts, shownIndex: 3, wholeMap: true))
        XCTAssertEqual(whole.from, at(0))
        XCTAssertEqual(whole.until, at(24))
    }

    func testTheWindowStaysInsideTheImagesAndIsNilWithoutThem() throws {
        let starts = (0..<3).map(at)
        XCTAssertEqual(RainMapTotals.window(frameStarts: starts, shownIndex: 99, wholeMap: false)?.until, at(3))
        XCTAssertEqual(RainMapTotals.window(frameStarts: starts, shownIndex: -5, wholeMap: false)?.until, at(1))
        XCTAssertNil(RainMapTotals.window(frameStarts: [], shownIndex: 0, wholeMap: false))
    }

    func testAPeriodCountsFromTheRunningHour() throws {
        let running = try XCTUnwrap(RainMapTotals.window(of: RainMapFrame(start: at(-2), hours: 6), now: at(1).addingTimeInterval(1500)))
        XCTAssertEqual([running.from, running.until], [at(1), at(4)])
        let later = try XCTUnwrap(RainMapTotals.window(of: RainMapFrame(start: at(4), hours: 6), now: at(1).addingTimeInterval(1500)))
        XCTAssertEqual([later.from, later.until], [at(4), at(10)])
        XCTAssertNotNil(RainMapTotals.window(of: RainMapFrame(start: at(-2), hours: 6), now: at(4).addingTimeInterval(-1)))
        XCTAssertNil(RainMapTotals.window(of: RainMapFrame(start: at(-2), hours: 6), now: at(4)), "it is over")
    }
}
