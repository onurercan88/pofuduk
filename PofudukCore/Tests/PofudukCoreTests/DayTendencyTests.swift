import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// "Yarından Sonraki Günler" beyond the regular forecast: the days of the long-range report, up to day 16.
final class DayTendencyTests: XCTestCase {
    private let engine = DayOutlookEngine()
    private let zone = TestClock.istanbul
    /// 6 December, 09:00 in Istanbul.
    private let now = F.utc(2026, 12, 6, 6)

    private func local(_ day: Int) -> Date { F.utc(2026, 12, day).addingTimeInterval(-3 * 3600) }

    /// A regular forecast from today (the 6th) to the given day.
    private func snapshot(to last: Int, low: Double = 5, high: Double = 12) -> WeatherSnapshot {
        TestClock.snapshot(hourly: [], now: now, daily: (6...last).map {
            DailyForecast(date: local($0), minTemperature: low, maxTemperature: high, condition: .clear, maxWindKmh: 10)
        })
    }

    /// 16 days from 6 December, 03:00 in Istanbul: the 21st is the 16th day and the last whole one. By default member
    /// `i` has highs of 10 + i/10 and lows of 2 + i/10, wind of 8 m/s, and it is dry; there is no cloud cover.
    private func report(run: Date = F.utc(2026, 12, 6), zone: TimeZone? = nil,
                        _ value: @escaping (ForecastVariable, Int, Int) -> Double? = { _, _, _ in nil }) -> EnsembleReport {
        let forecast = F.forecast(run: run, days: 16) { variable, step, member in
            if let special = value(variable, step, member) { return special }
            switch variable {
            case .temperature2mMax: return 10 + Double(member) / 10
            case .temperature2mMin: return 2 + Double(member) / 10
            case .precipitation, .snowFraction, .snowDepth, .windV10m: return 0
            case .windU10m: return 8
            case .temperature2m, .temperature850hPa: return 5
            case .relativeHumidity2m: return 70
            case .seaLevelPressure: return 1015
            case .cloudCover: return nil
            }
        }
        return EnsembleAnalysisEngine().analyze(forecast, timeZone: zone ?? self.zone, now: now)
    }

    private func dayMonths(_ days: [any DayColumnFacts]) -> [String] { days.map { $0.dayMonth } }

    // MARK: Which days

    func testTheRowGoesOnToDaySixteenAndTheRegularDaysStay() throws {
        // Apple Weather: today and nine more.
        let s = snapshot(to: 15)
        let alone = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, goingOnWith: report(), now: now))
        XCTAssertEqual(series.days, alone.days, "the regular days are untouched")
        XCTAssertEqual(series.days.count, 8)
        XCTAssertEqual(dayMonths(series.tendencies),
                       ["16 Aralık", "17 Aralık", "18 Aralık", "19 Aralık", "20 Aralık", "21 Aralık"], "no gap, no day twice")
        XCTAssertEqual(series.title, "8 – 21 Aralık")
        XCTAssertEqual(series.spokenTitle, "8 ile 21 Aralık arası")
        XCTAssertTrue(alone.tendencies.isEmpty)
        XCTAssertEqual(alone.title, "8 – 15 Aralık")
    }

    func testAShortForecastIsContinuedFromItsLastDay() throws {
        let one = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 8), goingOnWith: report(), now: now))
        XCTAssertEqual(dayMonths(one.days), ["8 Aralık"])
        XCTAssertEqual(one.tendencies.first?.dayMonth, "9 Aralık")
        // Only tomorrow: the row starts at the day after it.
        let none = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 7), goingOnWith: report(), now: now))
        XCTAssertTrue(none.days.isEmpty)
        XCTAssertEqual(none.tendencies.first?.dayMonth, "8 Aralık")
    }

    func testWithoutARegularForecastEveryDayIsATendency() throws {
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: report(), now: now))
        XCTAssertTrue(series.days.isEmpty)
        XCTAssertEqual(series.tendencies.count, 14)
        XCTAssertEqual(series.title, "8 – 21 Aralık")
        XCTAssertNil(engine.daysAfterTomorrow(in: nil, now: now), "nothing to show at all")
    }

    func testAForecastThatReachesTheEndNeedsNoTendency() throws {
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 21), goingOnWith: report(), now: now))
        XCTAssertEqual(series.days.count, 14)
        XCTAssertTrue(series.tendencies.isEmpty)
    }

    func testAPartialLastDayIsLeftOut() throws {
        // The run of the evening before ends at 21:00 on the 21st: that day has no night.
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: report(run: F.utc(2026, 12, 5, 18)), now: now))
        XCTAssertEqual(series.tendencies.last?.dayMonth, "20 Aralık")
        XCTAssertEqual(series.title, "8 – 20 Aralık")
    }

    func testNothingStandsBehindAHole() throws {
        var missing = report()
        missing.days.removeAll { $0.dayNumber == 13 }
        XCTAssertEqual(dayMonths(try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: missing, now: now)).tendencies),
                       ["16 Aralık", "17 Aralık"])
        var cold = report()
        cold.days[11].minimumTemperature = nil
        XCTAssertEqual(cold.days[11].dayNumber, 12)
        XCTAssertEqual(dayMonths(try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: cold, now: now)).tendencies),
                       ["16 Aralık"], "a day without temperatures ends the row")
        // Right behind the regular days: none at all rather than a jump.
        var gap = report()
        gap.days.removeAll { $0.dayNumber == 11 }
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: gap, now: now))
        XCTAssertTrue(series.tendencies.isEmpty)
        XCTAssertEqual(series.days.count, 8)
    }

    func testTwoPlacesNeverShareARow() throws {
        var ankara = report()
        ankara.requested = Coordinate(latitude: 39.93, longitude: 32.86)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: ankara, now: now))
        XCTAssertTrue(series.tendencies.isEmpty)
        XCTAssertEqual(series.days.count, 8)
    }

    func testTheDaysAreThoseOfThePlace() throws {
        // 01:00 in Istanbul on the 7th is still the 6th in New York.
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let late = F.utc(2026, 12, 6, 22)
        let there = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: report(zone: newYork), now: late))
        XCTAssertEqual(there.tendencies.first?.dayMonth, "8 Aralık")
        XCTAssertEqual(there.tendencies.first?.weekday, "Salı")
        let here = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: report(), now: late))
        XCTAssertEqual(here.tendencies.first?.dayMonth, "9 Aralık")
    }

    /// In Denver the clocks go forward on 14 March 2027: a day of three windows, and nothing is missing on it.
    func testTheRowGoesOnOverTheChangeOfTheClocks() throws {
        let denver = try XCTUnwrap(TimeZone(identifier: "America/Denver"))
        let now = F.utc(2027, 3, 4, 13)
        let forecast = F.forecast(run: F.utc(2027, 3, 4, 12), days: 16) { variable, _, _ in variable == .precipitation ? 0 : 10 }
        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: denver, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: report, now: now))
        XCTAssertEqual(series.title, "6 – 19 Mart")
        XCTAssertEqual(series.tendencies.count, 14)
    }

    // MARK: What a day says

    func testMediansChanceAndWind() throws {
        // 9 of 31 scenarios have 4 mm a day: 29 %.
        let wet = report { variable, _, member in variable == .precipitation ? (member < 9 ? 1 : 0) : nil }
        let day = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15), goingOnWith: wet, now: now)?.tendencies.first)
        XCTAssertEqual(day.high, 11.5, accuracy: 1e-9)
        XCTAssertEqual(day.low, 3.5, accuracy: 1e-9)
        XCTAssertEqual(day.chance, 29)
        XCTAssertEqual(day.chance, wet.days.first { $0.date == day.date }.map(LongRangeChartDay.init)?.rainChance, "the rain chart's figure")
        XCTAssertEqual(day.symbol, .neutral, "29 % is not likely")
        XCTAssertEqual(day.windValueText, "29 km/sa")
        XCTAssertEqual(day.windLevelText, "orta")
        XCTAssertEqual(day.accessibilityLabel(title: "\(day.dayMonth) \(day.weekday)"),
                       "16 Aralık Çarşamba, eğilim, en yüksek yaklaşık 12 derece, en düşük yaklaşık 4 derece, "
                       + "senaryoların yüzde 29 kadarı yağışlı, rüzgâr orta, saatte yaklaşık 29 kilometre")
    }

    func testNoScenarioWithRainIsSaidInWords() throws {
        let day = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: report(), now: now)?.tendencies.first)
        XCTAssertEqual(day.chance, 0)
        XCTAssertTrue(day.accessibilityLabel(title: "").contains("derece, senaryoların hiçbiri yağışlı değil, rüzgâr"),
                      day.accessibilityLabel(title: ""))
        // One of 31 is not none.
        XCTAssertTrue(try self.day(wet: 1).accessibilityLabel(title: "").contains("senaryoların yüzde 3 kadarı yağışlı"))
        // The bars of the rain and the snow chart are read out with the same words.
        XCTAssertEqual(DayTendency.spokenShare(0, "yağışlı"), "senaryoların hiçbiri yağışlı değil")
        XCTAssertEqual(DayTendency.spokenShare(0, "karlı"), "senaryoların hiçbiri karlı değil")
        XCTAssertEqual(DayTendency.spokenShare(29, "karlı"), "senaryoların yüzde 29 kadarı karlı")
    }

    func testMissingWindAndRainAreNotMadeUp() throws {
        var bare = report()
        for index in bare.days.indices { bare.days[index].windSpeed = nil; bare.days[index].precipitation = nil }
        let day = try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: bare, now: now)?.tendencies.first)
        XCTAssertNil(day.chance)
        XCTAssertNil(day.windValueText)
        XCTAssertNil(day.windLevelText)
        XCTAssertEqual(day.symbol, .neutral)
        XCTAssertEqual(day.accessibilityLabel(title: "8 Aralık Salı"),
                       "8 Aralık Salı, eğilim, en yüksek yaklaşık 12 derece, en düşük yaklaşık 4 derece")
    }

    /// The first day of a report in which `wet` of 31 scenarios have `mm` in every window, `snowy` of them as snow.
    private func day(wet: Int, mm: Double = 1, snowy: Int? = 0, share: Double = 1, low: Double = 4,
                     clouds: @escaping (Int) -> Double? = { _ in nil }) throws -> DayTendency {
        var made = report { variable, _, member in
            switch variable {
            case .cloudCover: return clouds(member)
            case .precipitation: return member < wet ? mm : 0
            case .snowFraction: return member < (snowy ?? 0) ? share : 0
            case .temperature2mMin: return low
            default: return nil
            }
        }
        if snowy == nil { for index in made.days.indices { made.days[index].snow = nil } }
        return try XCTUnwrap(engine.daysAfterTomorrow(in: nil, goingOnWith: made, now: now)?.tendencies.first)
    }

    func testASymbolOnlyForWhatMostScenariosHave() throws {
        XCTAssertEqual(try day(wet: 18).symbol, .neutral, "58 %")
        let rain = try day(wet: 19)
        XCTAssertEqual(rain.symbol, .rain, "61 %: likely starts at 60, as in the report's sentences")
        XCTAssertEqual(rain.chance, 61)
        XCTAssertTrue(rain.accessibilityLabel(title: "").contains("yağmur ihtimali yüksek, senaryoların yüzde 61 kadarı yağışlı"))

        let snow = try day(wet: 25, snowy: 22)
        XCTAssertEqual(snow.symbol, .snow)
        XCTAssertEqual(snow.chance, 71, "the figure under a snow symbol is the snow chart's")
        XCTAssertTrue(snow.accessibilityLabel(title: "").contains("kar ihtimali yüksek, senaryoların yüzde 71 kadarı karlı"))
    }

    func testLightSnowIsSnowEvenBelowOneMillimetre() throws {
        // 0.4 mm of water a day in most scenarios: no wet day by the 1 mm rule, but snow on the ground.
        let day = try day(wet: 28, mm: 0.1, snowy: 28)
        XCTAssertEqual(day.symbol, .snow)
        XCTAssertEqual(day.chance, 90)
    }

    func testAnUnclearKindIsNotCalledRain() throws {
        XCTAssertEqual(try day(wet: 25, snowy: 12).symbol, .rainOrSnow, "39 % of the scenarios have snow")
        XCTAssertEqual(try day(wet: 25, snowy: 25, share: 0.3).symbol, .rainOrSnow, "a little snow in the rain")
        // The model gave no snow for the day (the second model ends a day earlier).
        XCTAssertEqual(try day(wet: 25, snowy: nil, low: 1).symbol, .rainOrSnow)
        XCTAssertEqual(try day(wet: 25, snowy: nil, low: 8).symbol, .rain)
        XCTAssertTrue(try day(wet: 25, snowy: 12).accessibilityLabel(title: "").contains("yağmur ya da kar ihtimali yüksek"))
    }

    // MARK: The sky

    func testWhenNothingIsLikelyToFallTheMedianScenarioGivesTheSky() throws {
        func symbol(_ percent: Double) throws -> DayTendency.Symbol { try day(wet: 0, clouds: { _ in percent }).symbol }
        XCTAssertEqual(try symbol(0), .clear)
        XCTAssertEqual(try symbol(29), .clear)
        XCTAssertEqual(try symbol(30), .partlyCloudy)
        XCTAssertEqual(try symbol(70), .partlyCloudy)
        XCTAssertEqual(try symbol(71), .cloudy)
        XCTAssertEqual(try symbol(100), .cloudy)
        // The scenario in the middle, not the mean: 16 of 31 have next to no clouds, the others are overcast.
        XCTAssertEqual(try day(wet: 0, clouds: { $0 < 16 ? 5 : 100 }).symbol, .clear)
        XCTAssertEqual(try day(wet: 0).symbol, .neutral, "no cloud cover: no sky is made up")
        XCTAssertEqual(try day(wet: 0, clouds: { $0 < 9 ? 10 : nil }).symbol, .neutral, "nine scenarios are too few")
    }

    func testWhatIsLikelyToFallGoesBeforeTheSky() throws {
        XCTAssertEqual(try day(wet: 19, clouds: { _ in 10 }).symbol, .rain)
        XCTAssertEqual(try day(wet: 25, snowy: 22, clouds: { _ in 100 }).symbol, .snow)
        XCTAssertEqual(try day(wet: 25, snowy: 12, clouds: { _ in 100 }).symbol, .rainOrSnow)
        let possible = try day(wet: 18, clouds: { _ in 90 })
        XCTAssertEqual(possible.symbol, .cloudy, "58 % is not likely")
        XCTAssertEqual(possible.chance, 58, "the chance of rain stays under the cloud")
    }

    func testEverySymbolHasItsWordOnTheScreenAndForVoiceOver() throws {
        let clear = try day(wet: 0, clouds: { _ in 10 })
        XCTAssertEqual(clear.accessibilityLabel(title: "8 Aralık Salı"),
                       "8 Aralık Salı, eğilim, en yüksek yaklaşık 12 derece, en düşük yaklaşık 4 derece, çoğunlukla güneşli, "
                       + "senaryoların hiçbiri yağışlı değil, rüzgâr orta, saatte yaklaşık 29 kilometre")
        let words: [(DayTendency.Symbol, String, String?)] = [
            (.rain, "Yağmurlu", "yağmur ihtimali yüksek"), (.snow, "Karlı", "kar ihtimali yüksek"),
            (.rainOrSnow, "Yağmur/kar", "yağmur ya da kar ihtimali yüksek"), (.clear, "Güneşli", "çoğunlukla güneşli"),
            (.partlyCloudy, "Parçalı", ", parçalı bulutlu"), (.cloudy, "Bulutlu", "çoğunlukla bulutlu"), (.neutral, "Sıcaklık", nil),
        ]
        for (symbol, word, spoken) in words {
            var day = clear
            day.symbol = symbol
            XCTAssertEqual(day.shortName, word)
            if let spoken { XCTAssertTrue(day.accessibilityLabel(title: "").contains(spoken), word) }
        }
    }

    /// Reports written before the cloud cover existed have no such key.
    func testAReportWithoutCloudCoverIsStillDecoded() throws {
        let old = report()
        let data = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("cloudCover"))
        XCTAssertEqual(try JSONDecoder().decode(EnsembleReport.self, from: data), old)
        let new = report { variable, _, member in variable == .cloudCover ? Double(member) : nil }
        XCTAssertEqual(try JSONDecoder().decode(EnsembleReport.self, from: JSONEncoder().encode(new)).days[1].cloudCover?.median, 15)
    }

    // MARK: Together

    func testOneScaleForAllColumns() throws {
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: snapshot(to: 15, low: 8, high: 15), goingOnWith: report(), now: now))
        XCTAssertEqual(series.scale, 3...15, "from the tendencies' 3.5 to the regular 15")
        let tendency = series.bar(for: series.tendencies[0]), regular = series.bar(for: series.days[0])
        XCTAssertEqual(tendency.lowerBound, 0.5 / 12, accuracy: 1e-9)
        XCTAssertEqual(tendency.upperBound, 8.5 / 12, accuracy: 1e-9)
        XCTAssertGreaterThan(regular.upperBound, tendency.upperBound)
    }

    func testTheLineUnderTheRowNamesBothKinds() throws {
        let s = snapshot(to: 15)
        XCTAssertEqual(engine.daysAfterTomorrow(in: s, now: now)?.note,
                       "Günlük tahmin; ilerleyen günlerde değişebilir. Diğer günler için yana kaydır.")
        XCTAssertEqual(engine.daysAfterTomorrow(in: snapshot(to: 10), now: now)?.note, "Günlük tahmin; ilerleyen günlerde değişebilir.")
        XCTAssertEqual(engine.daysAfterTomorrow(in: s, goingOnWith: report(), now: now)?.note,
                       "İlk günler günlük tahmin; “eğilim” yazan günler kesin tahmin değil, senaryoların orta değeri. "
                       + "Tarih uzaklaştıkça belirsizlik artar. Diğer günler için yana kaydır.")
        XCTAssertEqual(engine.daysAfterTomorrow(in: nil, goingOnWith: report(), now: now)?.note,
                       "Bu günler kesin tahmin değil, eğilim: senaryoların orta değeri. "
                       + "Tarih uzaklaştıkça belirsizlik artar. Diğer günler için yana kaydır.")
    }

    func testTheSampleDataHasBothKinds() async throws {
        let now = TestClock.date(hour: 15)
        let analysis = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)
        let s = MockWeatherData.snapshot(.rainyAfternoon, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, goingOnWith: analysis.report, now: now))
        XCTAssertEqual(series.days.count, 8)
        XCTAssertGreaterThanOrEqual(series.tendencies.count, 5)
        XCTAssertLessThanOrEqual(series.days.count + series.tendencies.count, 14)
        // The screenshots show every kind of sky, whatever the hour they are made at.
        for hour in [0, 5, 9, 15, 21] {
            let now = TestClock.date(hour: hour)
            let report = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul).report
            let row = try XCTUnwrap(engine.daysAfterTomorrow(in: MockWeatherData.snapshot(.sunny, now: now), goingOnWith: report, now: now))
            XCTAssertEqual(Set(row.tendencies.map(\.symbol)), [.clear, .partlyCloudy, .cloudy], "\(hour):00")
        }
    }
}
