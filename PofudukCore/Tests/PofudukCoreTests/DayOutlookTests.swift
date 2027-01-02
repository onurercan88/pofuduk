import XCTest
@testable import PofudukCore

final class DayOutlookTests: XCTestCase {
    let engine = DayOutlookEngine()
    let zone = TestClock.istanbul

    private func local(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func daily(_ month: Int, _ day: Int, low: Double = 5, high: Double = 12, condition: WeatherCondition = .cloudy,
                       chance: Int? = nil, mm: Double? = nil, wind: Double? = nil) -> DailyForecast {
        DailyForecast(date: local(month, day), minTemperature: low, maxTemperature: high, condition: condition,
                      precipitationProbability: chance, precipitationSumMm: mm, maxWindKmh: wind)
    }

    private func snapshot(_ days: [DailyForecast], now: Date) -> WeatherSnapshot {
        TestClock.snapshot(hourly: [], now: now, daily: days)
    }

    // MARK: Wind and rain

    func testWindLevelBands() {
        XCTAssertEqual(engine.windLevel(0), .light)
        XCTAssertEqual(engine.windLevel(19.9), .light)
        XCTAssertEqual(engine.windLevel(20), .moderate)
        XCTAssertEqual(engine.windLevel(39.9), .moderate)
        XCTAssertEqual(engine.windLevel(40), .strong, "same boundary as the strong-wind warnings")
        XCTAssertEqual(engine.windLevel(60), .veryStrong)
        XCTAssertLessThan(WindLevel.light, .veryStrong)
    }

    func testOutlookCarriesWindAndRain() {
        let day = engine.outlook(for: daily(12, 7, low: 4.4, high: 11.6, condition: .rain, chance: 80, mm: 6, wind: 44.4), timeZone: zone)
        XCTAssertEqual(day.wind, .strong)
        XCTAssertEqual(day.windValueText, "44 km/sa")
        XCTAssertEqual(day.windLevelText, "kuvvetli")
        XCTAssertEqual(day.rain, .likely)
        XCTAssertEqual(day.rainChance, 80)
        XCTAssertEqual(day.dayMonth, "7 Aralık")
        XCTAssertEqual(day.weekday, "Pazartesi")
    }

    /// Phone screenshot: "Rüzgâr: hafif · 20 km/sa".
    func testWindWordFollowsTheShownNumber() {
        let up = engine.outlook(for: daily(12, 7, wind: 19.6), timeZone: zone)
        XCTAssertEqual([up.windValueText, up.windLevelText], ["20 km/sa", "orta"])
        let down = engine.outlook(for: daily(12, 7, wind: 19.4), timeZone: zone)
        XCTAssertEqual([down.windValueText, down.windLevelText], ["19 km/sa", "hafif"])
    }

    func testNoWindDataMeansNoWindText() {
        let day = engine.outlook(for: daily(12, 7, wind: nil), timeZone: zone)
        XCTAssertNil(day.wind)
        XCTAssertNil(day.windValueText)
        XCTAssertFalse(day.accessibilityLabel(title: "Yarın").contains("rüzgâr"), "never makes up wind")
    }

    func testRainExpectationUsesTheSameRulesAsTheBriefing() {
        XCTAssertEqual(engine.outlook(for: daily(12, 7, chance: 40, mm: 2), timeZone: zone).rain, .possible)
        XCTAssertEqual(engine.outlook(for: daily(12, 7, chance: 10), timeZone: zone).rain, .none)
        // A high chance with ~0 mm and no wet condition is not a wet day.
        XCTAssertEqual(engine.outlook(for: daily(12, 7, chance: 70, mm: 0), timeZone: zone).rain, .none)
    }

    func testAccessibilityLabelIsOneCompleteSentence() {
        let day = engine.outlook(for: daily(12, 8, low: 5, high: 12.4, condition: .partlyCloudy, chance: 30, wind: 25), timeZone: zone)
        XCTAssertEqual(day.accessibilityLabel(title: "8 Aralık Salı"),
                       "8 Aralık Salı, parçalı bulutlu, en yüksek 12 derece, en düşük 5 derece, yağış ihtimali yüzde 30, rüzgâr orta, saatte 25 kilometreye kadar")
        let cold = engine.outlook(for: daily(12, 8, low: -4, high: 0, wind: 5), timeZone: zone)
        XCTAssertTrue(cold.accessibilityLabel(title: "Yarın").contains("en düşük eksi 4 derece"))
    }

    // MARK: Tomorrow's four parts

    /// Today the 6th at 16:00. Tomorrow and the night after it are cloudy, except the hours given (counted from
    /// tomorrow's midnight, so 24...29 are the night after). Each six hours are one degree warmer than the last.
    private func tomorrow(_ special: [Int: WeatherCondition], day: WeatherCondition = .snow, chance: Int = 70,
                          sunrise: Date? = nil, sunset: Date? = nil, hours: Range<Int> = 0..<30) throws -> DayOutlook {
        let now = local(12, 6, hour: 16)
        let hourly = hours.map { hour in
            let condition = special[hour] ?? .cloudy
            return HourlyForecast(time: local(12, 7, hour: 0).addingTimeInterval(Double(hour) * 3600),
                                  temperature: Double(hour / 6 + 1), condition: condition,
                                  precipitationProbability: condition.isPrecipitation ? chance : 5)
        }
        var forecast = daily(12, 7, low: 1, high: 5, condition: day, chance: 55, wind: 20)
        forecast.sunrise = sunrise
        forecast.sunset = sunset
        let s = TestClock.snapshot(hourly: hourly, now: now, daily: [daily(12, 6), forecast])
        return try XCTUnwrap(engine.tomorrow(in: s, now: now))
    }

    /// Phone report: the card said "Karlı" for a day with snow only between 6 and 8.
    func testAShortMorningSnowIsSaidForTheMorningOnly() throws {
        let day = try tomorrow([6: .snow, 7: .snow, 13: .clear, 14: .clear, 15: .clear, 16: .clear])
        XCTAssertEqual(day.parts.map(\.slot.turkishName), ["Sabah", "Öğle", "Akşam", "Gece"])
        XCTAssertEqual(day.parts.map(\.condition), [.snow, .clear, .cloudy, .cloudy])
        XCTAssertEqual(day.parts.map(\.shortName), ["Karlı", "Güneşli", "Bulutlu", "Bulutlu"])
        XCTAssertEqual(day.parts.map(\.temperature), [2, 3, 4, 5])
        XCTAssertEqual(day.parts.map(\.rainChance), [70, 5, 5, 5])
        XCTAssertEqual(day.headline, "Sabah kar")
        XCTAssertEqual(day.accessibilityLabel(title: "Yarın"),
                       "Yarın, Sabah kar, en yüksek 5 derece, en düşük 1 derece, "
                       + "Sabah karlı, 2 derece, yağış ihtimali yüzde 70, Öğle güneşli, 3 derece, Akşam bulutlu, 4 derece, "
                       + "Gece bulutlu, 5 derece, rüzgâr orta, saatte 20 kilometreye kadar")
    }

    func testTheNightIsTheOneAfterTheEvening() throws {
        // 02:00 tomorrow is tonight: not on the card, and not a reason to call tomorrow rainy.
        let tonight = try tomorrow([2: .rain], day: .rain)
        XCTAssertEqual(tonight.parts.map(\.condition), [.cloudy, .cloudy, .cloudy, .cloudy])
        XCTAssertEqual(tonight.headline, "Bulutlu")
        // 02:00 the day after is tomorrow night.
        let after = try tomorrow([26: .rain], day: .cloudy)
        XCTAssertEqual(after.parts.map(\.condition), [.cloudy, .cloudy, .cloudy, .rain])
        XCTAssertEqual(after.headline, "Gece yağmur")
    }

    func testHeadlineSaysWhenEachThingFalls() throws {
        XCTAssertEqual(try tomorrow([8: .snow, 13: .snow]).headline, "Sabah ve öğlen kar")
        XCTAssertEqual(try tomorrow([8: .snow, 20: .rain, 26: .rain]).headline, "Sabah kar, akşam ve gece yağmur")
        XCTAssertEqual(try tomorrow([8: .rain, 20: .rain, 26: .rain]).headline, "Sabah, akşam ve gece yağmur")
        XCTAssertEqual(try tomorrow([8: .snow, 14: .snow, 20: .snow, 26: .snow]).headline, "Gün boyu kar")
        XCTAssertEqual(try tomorrow([:], day: .cloudy).headline, "Bulutlu")
        // The day is called wet but no hour is: a chance, without a time.
        XCTAssertEqual(try tomorrow([:], day: .rain).headline, "Yağmur ihtimali var")
    }

    /// Phone screenshot: "Sabah kar" with a 32 % chance.
    func testAPossibleSnowIsCalledAChance() throws {
        XCTAssertEqual(try tomorrow([6: .snow, 7: .snow], chance: 32).headline, "Sabah kar ihtimali")
        XCTAssertEqual(try tomorrow([8: .snow, 14: .snow, 20: .snow, 26: .snow], chance: 59).headline, "Gün boyu kar ihtimali")
        XCTAssertEqual(try tomorrow([6: .snow], chance: 60).headline, "Sabah kar", "60 % is where the app says likely")
    }

    func testSunIsUpBetweenSunriseAndSunset() {
        var day = daily(12, 7)
        day.sunrise = local(12, 7, hour: 8)
        day.sunset = local(12, 7, hour: 17).addingTimeInterval(40 * 60)
        func isUp(_ days: [DailyForecast], _ hour: Int) -> Bool {
            days.isDaylight(at: local(12, 7, hour: hour).addingTimeInterval(1800), timeZone: zone)
        }
        // The hourly strip asks for the middle of each hour: 17.30 is still light, 18.30 is not.
        XCTAssertEqual([7, 8, 17, 18, 20].map { isUp([day], $0) }, [false, true, true, false, false])
        XCTAssertEqual([5, 6, 17, 18].map { isUp([daily(12, 7)], $0) }, [false, true, true, false], "no sun times: 06–18")
    }

    func testMostNotableFallingKindAndMostCommonSky() {
        XCTAssertEqual(DayOutlookEngine.condition(of: [.rain, .rain, .snow, .cloudy]), .snow)
        XCTAssertEqual(DayOutlookEngine.condition(of: [.snow, .thunderstorm]), .thunderstorm)
        XCTAssertEqual(DayOutlookEngine.condition(of: [.clear, .clear, .cloudy]), .clear)
        XCTAssertEqual(DayOutlookEngine.condition(of: [.clear, .cloudy]), .cloudy, "a tie goes to the cloudier one")
    }

    func testSunOrMoonFollowsTheSunTimesWhenKnown() throws {
        XCTAssertEqual(try tomorrow([:]).parts.map(\.isDay), [true, true, false, false])
        // A June evening: 21:00 is still light when the sun sets at 22:00.
        let late = try tomorrow([:], sunrise: local(12, 7, hour: 2), sunset: local(12, 7, hour: 22))
        XCTAssertEqual(late.parts.map(\.isDay), [true, true, true, false])
    }

    func testNoPartsUnlessTheHoursCoverTheWholeDay() throws {
        let day = try tomorrow([8: .snow], hours: 0..<18)
        XCTAssertTrue(day.parts.isEmpty, "the evening is not guessed")
        XCTAssertEqual(day.headline, "Karlı")
        XCTAssertTrue(day.accessibilityLabel(title: "Yarın").contains("yağış ihtimali yüzde 55"))
        XCTAssertTrue(try tomorrow([:], hours: 0..<24).parts.isEmpty, "nor is the night after")
    }

    // MARK: Which days

    func testDaysAfterTomorrowAreThe8th9thAnd10thOnThe6th() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot((6...10).map { daily(12, $0) }, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.days.map(\.dayMonth), ["8 Aralık", "9 Aralık", "10 Aralık"])
        XCTAssertEqual(series.days.map(\.weekday), ["Salı", "Çarşamba", "Perşembe"])
        XCTAssertEqual(series.title, "8 – 9 – 10 Aralık")
        XCTAssertEqual(series.spokenTitle, "8, 9 ve 10 Aralık")
        XCTAssertEqual(engine.tomorrow(in: s, now: now)?.dayMonth, "7 Aralık")
    }

    func testAllTheDaysTheForecastHasAreShownAndTheTitleNamesTheEnds() throws {
        // Apple Weather: today and nine more.
        let now = local(12, 6, hour: 9)
        let s = snapshot((6...15).map { daily(12, $0) }, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.days.count, 8)
        XCTAssertEqual(series.title, "8 – 15 Aralık")
        XCTAssertEqual(series.spokenTitle, "8 ile 15 Aralık arası")

        let turn = local(11, 28, hour: 9)
        let across = snapshot([(11, 28), (11, 29), (11, 30), (12, 1), (12, 2), (12, 3)].map { daily($0.0, $0.1) }, now: turn)
        let long = try XCTUnwrap(engine.daysAfterTomorrow(in: across, now: turn))
        XCTAssertEqual(long.title, "30 Kasım – 3 Aralık")
        XCTAssertEqual(long.spokenTitle, "30 Kasım ile 3 Aralık arası")
    }

    // MARK: Fog and words

    /// 8 December, called foggy by the source, with fog in the given hours and `sky` in the others.
    private func column(fog: Set<Int>, hours: Range<Int> = 0..<24, sky: @escaping (Int) -> WeatherCondition = { _ in .clear },
                        day: WeatherCondition = .fog) throws -> DayOutlook {
        let now = local(12, 6, hour: 9)
        let hourly = hours.map { hour in
            HourlyForecast(time: local(12, 8, hour: hour), temperature: 8, condition: fog.contains(hour) ? .fog : sky(hour))
        }
        let s = TestClock.snapshot(hourly: hourly, now: now, daily: (6...9).map { daily(12, $0, condition: $0 == 8 ? day : .cloudy) })
        return try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now)?.days.first)
    }

    /// The same day keeps its word when it moves from the columns to tomorrow's card.
    func testTomorrowIsNotFoggyForItsDawn() throws {
        let now = local(12, 7, hour: 9)
        func tomorrow(fog: ClosedRange<Int>) throws -> DayOutlook {
            let hourly = (0..<24).map { hour in
                HourlyForecast(time: local(12, 8, hour: hour), temperature: 8, condition: fog.contains(hour) ? .fog : .clear)
            }
            let s = TestClock.snapshot(hourly: hourly, now: now, daily: (7...9).map { daily(12, $0, condition: $0 == 8 ? .fog : .cloudy) })
            return try XCTUnwrap(engine.tomorrow(in: s, now: now))
        }
        let dawn = try tomorrow(fog: 4...7)
        XCTAssertEqual(dawn.headline, "Güneşli")
        XCTAssertFalse(dawn.parts.contains { $0.condition == .fog })
        XCTAssertEqual(try tomorrow(fog: 6...12).headline, "Sisli")
    }

    func testAFoggyDawnDoesNotMakeAFoggyDay() throws {
        let dawn = try column(fog: [4, 5, 6, 7, 8])
        XCTAssertEqual(dawn.condition, .clear)
        XCTAssertEqual(dawn.shortName, "Güneşli")
        XCTAssertTrue(dawn.accessibilityLabel(title: "").contains("güneşli"), dawn.accessibilityLabel(title: ""))
        XCTAssertEqual(try column(fog: [6, 7], sky: { $0 < 12 ? .partlyCloudy : .cloudy }).condition, .cloudy, "what most hours have")
        XCTAssertEqual(try column(fog: [6, 7, 8, 9, 10], sky: { $0 < 15 ? .partlyCloudy : .clear }).condition, .partlyCloudy,
                       "five hours of fog are the most of any sky, but not half of the daytime")
        XCTAssertEqual(try column(fog: [6, 7], sky: { $0 == 16 ? .drizzle : .clear }).condition, .drizzle, "what falls goes first")
        XCTAssertEqual(try column(fog: Set(0..<6).union(18..<24)).condition, .clear, "the night has no part in it")
    }

    func testARealFogStays() throws {
        XCTAssertEqual(try column(fog: Set(6..<12)).condition, .fog, "half of the daytime")
        XCTAssertEqual(try column(fog: Set(0..<24)).condition, .fog)
        XCTAssertEqual(try column(fog: Set(6..<12)).shortName, "Sisli")
        // No hours, or not all of them: the source's word.
        XCTAssertEqual(try column(fog: [], hours: 0..<0).condition, .fog)
        XCTAssertEqual(try column(fog: [6], hours: 0..<10).condition, .fog)
    }

    func testOnlyAFoggyDayIsLookedAtByItsHours() throws {
        XCTAssertEqual(try column(fog: [], day: .rain).condition, .rain)
        XCTAssertEqual(try column(fog: Set(0..<24), day: .clear).condition, .clear)
    }

    func testEveryRegularDayHasItsWord() {
        let words: [(WeatherCondition, String)] = [
            (.clear, "Güneşli"), (.partlyCloudy, "Parçalı"), (.cloudy, "Bulutlu"), (.fog, "Sisli"), (.rain, "Yağmurlu"),
            (.snow, "Karlı"), (.thunderstorm, "Gök gürültülü"),
        ]
        for (condition, word) in words {
            XCTAssertEqual(engine.outlook(for: daily(12, 8, condition: condition), timeZone: zone).shortName, word)
        }
    }

    func testLateEveningStillCountsFromTodaysDate() throws {
        let now = local(12, 6, hour: 23)
        let s = snapshot((6...10).map { daily(12, $0) }, now: now)
        XCTAssertEqual(try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now)).days.first?.dayMonth, "8 Aralık")
    }

    func testShortForecastGivesOnlyTheDaysItHas() throws {
        // WeatherAPI's free plan: today, tomorrow and one more day.
        let now = local(12, 6, hour: 9)
        let s = snapshot((6...8).map { daily(12, $0) }, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.days.map(\.dayMonth), ["8 Aralık"])
        XCTAssertEqual(series.title, "8 Aralık")
        XCTAssertEqual(series.spokenTitle, "8 Aralık")
        // Nothing beyond tomorrow: no card at all.
        let tiny = snapshot((6...7).map { daily(12, $0) }, now: now)
        XCTAssertNil(engine.daysAfterTomorrow(in: tiny, now: now))
        XCTAssertNil(engine.tomorrow(in: snapshot([daily(12, 6)], now: now), now: now))
    }

    func testMissingMiddleDayIsSkippedNotInvented() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot([daily(12, 6), daily(12, 7), daily(12, 8), daily(12, 10)], now: now)
        XCTAssertEqual(try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now)).days.map(\.dayMonth), ["8 Aralık", "10 Aralık"])
    }

    func testTitleAcrossAMonthChange() throws {
        let now = local(11, 28, hour: 9)
        let s = snapshot([(11, 28), (11, 29), (11, 30), (12, 1), (12, 2)].map { daily($0.0, $0.1) }, now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.title, "30 Kasım – 1 – 2 Aralık")
        XCTAssertEqual(series.spokenTitle, "30 Kasım, 1 ve 2 Aralık")
    }

    func testCountParameterAndTimeZone() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot((6...10).map { daily(12, $0) }, now: now)
        XCTAssertEqual(engine.daysAfterTomorrow(in: s, now: now, count: 2)?.days.count, 2)
        XCTAssertNil(engine.daysAfterTomorrow(in: s, now: now, count: 0))
        // The place's day decides, not the phone's: 23:30 on the 6th in Istanbul is still the 6th.
        let late = local(12, 6, hour: 23).addingTimeInterval(1800)
        XCTAssertEqual(engine.tomorrow(in: s, now: late)?.dayMonth, "7 Aralık")
    }

    // MARK: Temperature bars

    func testScaleIsSharedAndNeverTooTight() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot([daily(12, 6), daily(12, 7),
                          daily(12, 8, low: 4.2, high: 9.7), daily(12, 9, low: 6, high: 14.1), daily(12, 10, low: 2, high: 8)], now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.scale, 2...15)
        let coldest = series.bar(for: series.days[2])
        XCTAssertEqual(coldest.lowerBound, 0, accuracy: 1e-9)
        let warmest = series.bar(for: series.days[1])
        XCTAssertEqual(warmest.upperBound, (14.1 - 2) / 13, accuracy: 1e-9)
        XCTAssertGreaterThan(warmest.upperBound, coldest.upperBound, "a warmer day is drawn higher")

        // A mild stretch: the scale widens to at least 6 degrees instead of stretching 1 degree over the whole bar.
        let mild = snapshot([daily(12, 6), daily(12, 7), daily(12, 8, low: 9, high: 11)], now: now)
        let narrow = try XCTUnwrap(engine.daysAfterTomorrow(in: mild, now: now))
        XCTAssertGreaterThanOrEqual(narrow.scale.upperBound - narrow.scale.lowerBound, DayOutlookEngine.minimumScaleSpan)
        XCTAssertLessThan(narrow.bar(for: narrow.days[0]).upperBound - narrow.bar(for: narrow.days[0]).lowerBound, 0.5)
    }

    func testBarIsNeverThinnerThanASliverAndStaysInsideTheScale() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot([daily(12, 6), daily(12, 7), daily(12, 8, low: 10, high: 10), daily(12, 9, low: 0, high: 20)], now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        for day in series.days {
            let bar = series.bar(for: day)
            XCTAssertGreaterThanOrEqual(bar.upperBound - bar.lowerBound, DayOutlookEngine.minimumBarFraction - 1e-9)
            XCTAssertGreaterThanOrEqual(bar.lowerBound, 0)
            XCTAssertLessThanOrEqual(bar.upperBound, 1 + 1e-9)
        }
    }

    func testBelowZeroScale() throws {
        let now = local(12, 6, hour: 9)
        let s = snapshot([daily(12, 6), daily(12, 7), daily(12, 8, low: -7.5, high: -1.2)], now: now)
        let series = try XCTUnwrap(engine.daysAfterTomorrow(in: s, now: now))
        XCTAssertEqual(series.scale.lowerBound, -8)
        XCTAssertGreaterThanOrEqual(series.scale.upperBound - series.scale.lowerBound, DayOutlookEngine.minimumScaleSpan)
    }
}

final class ClothingByDayTests: XCTestCase {
    let engine = ClothingRecommendationEngine()
    let now = TestClock.date(hour: 8)

    /// Today cold, tomorrow hot, so the two pieces of advice cannot be mixed up.
    private func snapshot() -> WeatherSnapshot {
        TestClock.snapshot(hourly: TestClock.hours(72) { i, t in
            let tomorrow = (24..<48).contains(i)
            let temp = tomorrow ? 31.0 : 6.0
            return HourlyForecast(time: t, temperature: temp, feelsLike: temp, condition: .clear,
                                  precipitationProbability: 0, precipitationMm: 0, windSpeedKmh: 8, uvIndex: 3)
        }, now: now)
    }

    func testOffsetZeroIsTodayAndOffsetOneIsTomorrow() throws {
        let s = snapshot()
        let today = try XCTUnwrap(engine.recommend(for: s, dayOffset: 0, now: now))
        XCTAssertEqual(today, engine.recommend(for: s, now: now), "today's advice is unchanged")
        XCTAssertTrue(today.briefingSentence.hasPrefix("Bugün"))
        let tomorrow = try XCTUnwrap(engine.recommend(for: s, dayOffset: 1, now: now))
        XCTAssertTrue(tomorrow.briefingSentence.hasPrefix("Yarın"), tomorrow.briefingSentence)
        XCTAssertTrue(tomorrow.summary.contains("Yarın"), tomorrow.summary)
        XCTAssertFalse(tomorrow.summary.contains("Bugün"), tomorrow.summary)
        XCTAssertNotEqual(tomorrow.items, today.items)
        XCTAssertTrue(tomorrow.items.contains { $0.id == "lightClothes" })
        XCTAssertTrue(today.items.contains { $0.id == "coat" })
    }

    func testLaterDaysAreLabelledNeutrallyAndMissingDaysGiveNil() throws {
        let s = snapshot()
        XCTAssertTrue(try XCTUnwrap(engine.recommend(for: s, dayOffset: 2, now: now)).briefingSentence.hasPrefix("O gün"))
        XCTAssertNil(engine.recommend(for: s, dayOffset: 3, now: now), "no hourly data for that day")
        XCTAssertNil(engine.recommend(for: TestClock.snapshot(hourly: [], now: now), dayOffset: 1, now: now))
    }
}
