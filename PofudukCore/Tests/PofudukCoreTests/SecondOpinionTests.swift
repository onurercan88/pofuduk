import XCTest
@testable import PofudukCore

private struct FixedForecast: WeatherRepository {
    let value: WeatherSnapshot
    func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot { value }
}

private struct StubProvider: WeatherProvider {
    var source: WeatherDataSource { .openMeteo }
    var maxForecastDays: Int { 5 }
    let result: Result<WeatherSnapshot, Error>
    func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot { try result.get() }
}

final class SecondOpinionTests: XCTestCase {
    private let now = TestClock.date(hour: 9)

    /// A windy, dry day; `wet` maps an hour of the day to its amount (chance 80 %).
    private func forecast(_ source: WeatherDataSource, wet: [Int: Double] = [:],
                          current: WeatherCondition = .windy) -> WeatherSnapshot {
        let hours = TestClock.hours { index, time in
            let mm = wet[index]
            return HourlyForecast(time: time, temperature: 12, condition: mm == nil ? .windy : .rain,
                                  precipitationProbability: mm == nil ? 10 : 80, precipitationMm: mm ?? 0)
        }
        let day = DailyForecast(date: TestClock.date(hour: 0), minTemperature: 8, maxTemperature: 14,
                                condition: .windy, precipitationProbability: 10, precipitationSumMm: 0)
        let weather = CurrentWeather(time: now, temperature: 12, feelsLike: 10, condition: current,
                                     humidity: 70, windSpeedKmh: 35)
        return TestClock.snapshot(hourly: hours, current: weather, now: now, daily: [day], source: source)
    }

    func testRainFromEitherSourceCounts() {
        let merged = PrecipitationMerger.merge(forecast(.appleWeather),
                                               with: forecast(.openMeteo, wet: [7: 4, 10: 2, 11: 3], current: .rain), now: now)
        XCTAssertEqual(merged.current.condition, .rain)
        XCTAssertEqual(merged.hourly[7].condition, .windy, "Past hours are left alone")
        XCTAssertEqual(merged.hourly[10].condition, .rain)
        XCTAssertEqual(merged.hourly[11].precipitationMm, 3)
        XCTAssertEqual(merged.hourly[12].condition, .windy)
        XCTAssertEqual(merged.daily[0].precipitationSumMm, 5)
        XCTAssertEqual(merged.daily[0].precipitationProbability, 80)
        XCTAssertEqual(merged.daily[0].condition, .rain)
        XCTAssertEqual(merged.source, .appleWeather)
        XCTAssertEqual(merged.crossCheckSource, .openMeteo)
    }

    func testSecondSourceNeverRemovesRainAndIsNotCreditedWhenUnused() {
        let primary = forecast(.appleWeather, wet: [10: 2], current: .rain)
        let merged = PrecipitationMerger.merge(primary, with: forecast(.openMeteo), now: now)
        XCTAssertEqual(merged, primary)
    }

    func testRepositoryChecksOnlyAppleAndSurvivesFailure() async throws {
        let fixed = now
        let wet = forecast(.openMeteo, wet: [10: 2])
        func result(_ base: WeatherSnapshot, _ second: Result<WeatherSnapshot, Error>) async throws -> WeatherSnapshot {
            let repo = PrecipitationSecondOpinionRepository(base: FixedForecast(value: base),
                                                           second: StubProvider(result: second), now: { fixed })
            return try await repo.snapshot(for: base.place, forceRefresh: false)
        }
        let apple = forecast(.appleWeather)
        let checked = try await result(apple, .success(wet))
        XCTAssertEqual(checked.hourly[10].condition, .rain)
        let failed = try await result(apple, .failure(WeatherError.network))
        XCTAssertEqual(failed, apple)
        let fallback = forecast(.weatherAPI)
        let untouched = try await result(fallback, .success(wet))
        XCTAssertEqual(untouched, fallback)
    }

    func testWindyAppleHourWithRainShowsRain() {
        func condition(_ raw: String, chance: Double, mm: Double) -> WeatherCondition {
            AppleWeatherSnapshotBuilder.hourCondition(.init(time: now, temperature: 12, feelsLike: 10, condition: raw,
                                                            precipitationChance: chance, precipitationMm: mm,
                                                            windKmh: 35, gustKmh: nil, uvIndex: 1))
        }
        XCTAssertEqual(condition("windy", chance: 0.6, mm: 1.2), .rain)
        XCTAssertEqual(condition("breezy", chance: 0.4, mm: 0.2), .drizzle)
        XCTAssertEqual(condition("windy", chance: 0.1, mm: 1.2), .windy)
        XCTAssertEqual(condition("windy", chance: 0.9, mm: 0), .windy)
    }

    func testRemainingAmountIsSaid() {
        let snapshot = forecast(.appleWeather, wet: [7: 9, 10: 2, 15: 4])
        let analysis = WeatherSummaryEngine().analyze(snapshot, now: now)
        XCTAssertEqual(analysis.restOfDayPrecipitationMm, 6)
        let query = ResolvedQuery(topic: .rain, date: .today, dayPart: nil, province: nil)
        let text = WeatherAnswerEngine().answer(query, snapshot: snapshot, now: now).fullText
        XCTAssertTrue(text.contains("toplam yaklaşık 6 milimetre"), text)
    }
}
