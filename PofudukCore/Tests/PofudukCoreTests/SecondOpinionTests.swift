import XCTest
@testable import PofudukCore

private struct FixedForecast: WeatherRepository {
    let value: WeatherSnapshot
    func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot { value }
}

/// The same hours, fetched just now.
private struct RenewedForecast: WeatherRepository {
    let value: WeatherSnapshot
    let now: @Sendable () -> Date
    func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
        var renewed = value
        renewed.retrievedAt = now()
        renewed.expiresAt = renewed.retrievedAt.addingTimeInterval(1800)
        return renewed
    }
}

/// Like `RenewedForecast`, with a forecast that can be replaced by another source's.
private actor ChangingForecast: WeatherRepository {
    private var value: WeatherSnapshot
    private let now: @Sendable () -> Date

    init(_ value: WeatherSnapshot, now: @escaping @Sendable () -> Date) {
        self.value = value
        self.now = now
    }

    func set(_ value: WeatherSnapshot) { self.value = value }

    func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
        var renewed = value
        renewed.retrievedAt = now()
        renewed.expiresAt = renewed.retrievedAt.addingTimeInterval(1800)
        return renewed
    }
}

private struct StubProvider: WeatherProvider {
    var source: WeatherDataSource { .openMeteo }
    var maxForecastDays: Int { 5 }
    let result: Result<WeatherSnapshot, Error>
    func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot { try result.get() }
}

/// Gives its answers one after the other, each after `delay`; like `URLSessionHTTPClient` it does not react to being cancelled.
private actor ScriptedProvider: WeatherProvider {
    nonisolated var source: WeatherDataSource { .openMeteo }
    nonisolated var maxForecastDays: Int { 5 }
    private var answers: [WeatherSnapshot?]
    private let delay: TimeInterval

    init(_ answers: [WeatherSnapshot?], delay: TimeInterval = 0) {
        self.answers = answers
        self.delay = delay
    }

    func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot {
        let answer = answers.removeFirst()
        let delay = self.delay
        await withCheckedContinuation { done in
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { done.resume() }
        }
        guard let answer else { throw WeatherError.network }
        return answer
    }
}

private final class SettableClock: @unchecked Sendable {
    var time: Date
    init(_ time: Date) { self.time = time }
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

    /// Open-Meteo's "now" is the quarter of an hour before the full hour: its rain fell in the hour that has just ended.
    func testRainThatJustEndedIsKnownButCountsForNothingElse() {
        let merged = PrecipitationMerger.merge(forecast(.appleWeather),
                                               with: forecast(.openMeteo, wet: [8: 4, 11: 2], current: .rain), now: now)
        XCTAssertEqual(merged.hourly[8].condition, .rain)
        XCTAssertEqual(merged.hourly[8].precipitationMm, 4)
        XCTAssertEqual(merged.daily[0].precipitationSumMm, 2, "Only what is still to come is added to the day")
        XCTAssertEqual(WeatherSummaryEngine().analyze(merged, now: now).laterPrecipitation, .resumes)

        let primary = forecast(.appleWeather)
        XCTAssertEqual(PrecipitationMerger.merge(primary, with: forecast(.openMeteo, wet: [8: 4]), now: now), primary,
                       "Nothing of it is shown: no credit")
    }

    func testSecondSourceNeverRemovesRainAndIsNotCreditedWhenUnused() {
        let primary = forecast(.appleWeather, wet: [10: 2], current: .rain)
        let merged = PrecipitationMerger.merge(primary, with: forecast(.openMeteo), now: now)
        XCTAssertEqual(merged, primary)
    }

    /// A cold morning: the given condition and chance per hour of the day, other hours dry and cloudy.
    private func cold(_ source: WeatherDataSource, current: WeatherCondition, day: WeatherCondition,
                      hours wet: [Int: (WeatherCondition, Int)], observedAt: Date? = nil) -> WeatherSnapshot {
        let hours = TestClock.hours { index, time in
            let entry = wet[index]
            return HourlyForecast(time: time, temperature: 2, condition: entry?.0 ?? .cloudy,
                                  precipitationProbability: entry?.1 ?? 5, precipitationMm: entry == nil ? 0 : 0.4)
        }
        let today = DailyForecast(date: TestClock.date(hour: 0), minTemperature: 1, maxTemperature: 4,
                                  condition: day, precipitationProbability: 50, precipitationSumMm: 1)
        let weather = CurrentWeather(time: observedAt ?? now, temperature: 2, feelsLike: -7, condition: current,
                                     humidity: 84, windSpeedKmh: 27)
        return TestClock.snapshot(hourly: hours, current: weather, now: now, daily: [today], source: source)
    }

    /// Phone report, Küçükçekmece: "hava karlı", then "yağmur ihtimali yüzde 49".
    func testSnowFromTheSecondSourceIsSnowEverywhere() {
        let apple = cold(.appleWeather, current: .drizzle, day: .drizzle,
                         hours: [9: (.drizzle, 49), 10: (.drizzle, 44), 11: (.drizzle, 35)])
        let openMeteo = cold(.openMeteo, current: .snow, day: .snow,
                             hours: [9: (.rain, 70), 10: (.snow, 60), 11: (.snow, 45)])
        let merged = PrecipitationMerger.merge(apple, with: openMeteo, now: now)
        XCTAssertEqual(merged.current.condition, .snow)
        XCTAssertEqual(merged.hourly[9].condition, .snow, "It is snowing now, so the current hour is snow")
        XCTAssertEqual(merged.hourly[10].condition, .snow)
        XCTAssertEqual(merged.hourly[11].condition, .snow)
        XCTAssertEqual(merged.hourly[10].precipitationProbability, 44, "Only the type changes")
        XCTAssertEqual(merged.daily[0].condition, .snow)
        XCTAssertEqual(merged.crossCheckSource, .openMeteo)

        let analysis = WeatherSummaryEngine().analyze(merged, now: now)
        XCTAssertEqual(analysis.precipitation?.kind, .snow)
        let said = CharacterPersonalityEngine().precipitationSentences(analysis).joined(separator: " ")
        XCTAssertTrue(said.contains("Şu sıralar kar var") && said.contains("ihtimali yüzde 49"), said)
        XCTAssertFalse(said.contains("yağmur"), said)
    }

    func testSecondSourceSnowKeepsThunderstormsDryHoursAndOldObservations() {
        let apple = cold(.appleWeather, current: .rain, day: .cloudy, hours: [10: (.thunderstorm, 70)])
        let openMeteo = cold(.openMeteo, current: .snow, day: .snow, hours: [10: (.snow, 60), 12: (.snow, 20)],
                             observedAt: now.addingTimeInterval(-3600))
        let merged = PrecipitationMerger.merge(apple, with: openMeteo, now: now)
        XCTAssertEqual(merged.current.condition, .rain, "An hour-old reading says nothing about now")
        XCTAssertEqual(merged.hourly[10].condition, .thunderstorm)
        XCTAssertEqual(merged.hourly[12].condition, .cloudy, "A 20 % chance does not add snow to a dry hour")
        XCTAssertEqual(merged.daily[0].condition, .cloudy)
    }

    /// Hail stays hail like a thunderstorm does: the second source's snow does not rename it (now, hours, or the day).
    func testSecondSourceSnowDoesNotRenameHail() {
        let apple = cold(.appleWeather, current: .hail, day: .hail, hours: [9: (.hail, 70), 10: (.hail, 60)])
        let openMeteo = cold(.openMeteo, current: .snow, day: .snow, hours: [9: (.snow, 60), 10: (.snow, 60)])
        let merged = PrecipitationMerger.merge(apple, with: openMeteo, now: now)
        XCTAssertEqual(merged.current.condition, .hail)
        XCTAssertEqual(merged.hourly[9].condition, .hail)
        XCTAssertEqual(merged.hourly[10].condition, .hail)
        XCTAssertEqual(merged.daily[0].condition, .hail)
    }

    /// The "Yarın" card shows tomorrow evening on its own, more than 24 hours ahead in the morning.
    func testTomorrowEveningIsCheckedAndTheDayAfterIsNot() {
        func snapshot(_ source: WeatherDataSource, wet: Set<Int>) -> WeatherSnapshot {
            let hours = TestClock.hours(72) { index, time in
                HourlyForecast(time: time, temperature: 2, condition: wet.contains(index) ? .snow : .cloudy,
                               precipitationProbability: wet.contains(index) ? 70 : 5,
                               precipitationMm: wet.contains(index) ? 1 : 0)
            }
            return TestClock.snapshot(hourly: hours, now: now, source: source)
        }
        // Hour 46 is tomorrow 22:00, hour 49 the day after at 01:00.
        let merged = PrecipitationMerger.merge(snapshot(.appleWeather, wet: []),
                                               with: snapshot(.openMeteo, wet: [46, 49]), now: now)
        XCTAssertEqual(merged.hourly[46].condition, .snow)
        XCTAssertEqual(merged.hourly[49].condition, .cloudy)
    }

    func testRunningPeriodIsNamedAfterTheSnowFallingNow() {
        let snapshot = cold(.appleWeather, current: .snow, day: .rain,
                            hours: [9: (.snow, 70), 10: (.rain, 70), 11: (.rain, 70)])
        XCTAssertEqual(WeatherSummaryEngine().analyze(snapshot, now: now).precipitation?.kind, .snow)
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

    /// Rain only the second source saw does not vanish because it did not answer this time, but it does when it takes it back.
    func testRainStaysWhenTheSecondSourceDoesNotAnswer() async throws {
        let apple = forecast(.appleWeather), wet = forecast(.openMeteo, wet: [15: 2]), dry = forecast(.openMeteo)
        let clock = SettableClock(now)
        func repository(_ answers: [WeatherSnapshot?]) -> PrecipitationSecondOpinionRepository {
            PrecipitationSecondOpinionRepository(base: RenewedForecast(value: apple, now: { clock.time }),
                                                 second: ScriptedProvider(answers), now: { clock.time })
        }
        func rain(_ repository: PrecipitationSecondOpinionRepository, after hours: Double) async throws -> Bool {
            clock.time = now.addingTimeInterval(hours * 3600)
            let snapshot = try await repository.snapshot(for: apple.place, forceRefresh: true)
            XCTAssertEqual(snapshot.crossCheckSource != nil, snapshot.hourly[15].condition == .rain)
            return snapshot.hourly[15].condition == .rain
        }
        let silent = repository([wet, nil, nil])
        for (hours, expected) in [(0, true), (2.9, true), (3, false)] {
            let seen = try await rain(silent, after: hours)
            XCTAssertEqual(seen, expected, "\(hours) hours after its only answer")
        }
        let changed = repository([wet, dry])
        let before = try await rain(changed, after: 0), after = try await rain(changed, after: 1)
        XCTAssertTrue(before)
        XCTAssertFalse(after, "its newest answer counts")
    }

    /// The second source, once the main one for want of Apple's, took the rain back: its older answer must not return it.
    func testANewerMainForecastOfTheSecondSourceReplacesItsOlderAnswer() async throws {
        let apple = forecast(.appleWeather), wet = forecast(.openMeteo, wet: [15: 2]), dry = forecast(.openMeteo)
        let clock = SettableClock(now), base = ChangingForecast(apple, now: { clock.time })
        let repository = PrecipitationSecondOpinionRepository(base: base, second: ScriptedProvider([wet, nil]), now: { clock.time })
        func condition(after hours: Double, main: WeatherSnapshot) async throws -> WeatherCondition {
            clock.time = now.addingTimeInterval(hours * 3600)
            await base.set(main)
            return try await repository.snapshot(for: apple.place, forceRefresh: true).hourly[15].condition
        }
        let first = try await condition(after: 0, main: apple)
        let fallback = try await condition(after: 1, main: dry)
        let last = try await condition(after: 2, main: apple)
        XCTAssertEqual([first, fallback, last], [.rain, .windy, .windy])
    }

    func testALateSecondAnswerCounts() async throws {
        let apple = forecast(.appleWeather), fixed = now
        let repository = PrecipitationSecondOpinionRepository(
            base: FixedForecast(value: apple), second: ScriptedProvider([forecast(.openMeteo, wet: [10: 2])], delay: 0.3),
            timeout: 0.05, now: { fixed })
        let snapshot = try await repository.snapshot(for: apple.place, forceRefresh: false)
        XCTAssertEqual(snapshot.hourly[10].condition, .rain)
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
