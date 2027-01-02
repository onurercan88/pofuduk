import XCTest
@testable import PofudukCore

final class WidgetSentenceTests: XCTestCase {
    /// The same weather in every hour, unless `later` changes the hours after the first one. Fetched at the moment it is
    /// shown (a reading), or two hours before (a forecast).
    private func content(_ condition: WeatherCondition, hour: Int = 12, temperature: Double = 18, feelsLike: Double? = nil,
                         probability: Int? = 0, wind: Double = 5, uv: Double? = nil, isDay: Bool = true,
                         isReading: Bool = true, daily: [DailyForecast] = [], count: Int = 48,
                         later: (Date, inout HourlyForecast) -> Void = { _, _ in }) -> WidgetContent {
        let now = TestClock.date(hour: hour)
        let hourly = TestClock.hours(count) { _, t in
            var h = HourlyForecast(time: t, temperature: temperature, feelsLike: feelsLike, condition: condition,
                                   precipitationProbability: probability, windSpeedKmh: wind, uvIndex: uv)
            if t > now { later(t, &h) }
            return h
        }
        let current = CurrentWeather(time: now, temperature: temperature, feelsLike: feelsLike ?? temperature, condition: condition,
                                     humidity: 60, windSpeedKmh: wind, uvIndex: uv, isDay: isDay)
        let s = TestClock.snapshot(hourly: hourly, current: current, now: now, daily: daily,
                                   retrievedAt: isReading ? now : now.addingTimeInterval(-7200), source: .appleWeather)
        return WidgetContent(WidgetForecast(s), at: now)
    }

    private func tomorrow(_ condition: WeatherCondition, _ probability: Int?) -> [DailyForecast] {
        [DailyForecast(date: TestClock.date(hour: 0, day: 15), minTemperature: -3.4, maxTemperature: 7.6, condition: condition,
                       precipitationProbability: probability)]
    }

    private func assert(_ c: WidgetContent, _ short: String, _ long: String, line: UInt = #line) {
        XCTAssertEqual(c.sentence, short, line: line)
        XCTAssertEqual(c.longSentence, long, line: line)
    }

    // MARK: - Rules 1 to 6

    func testFallingNow() {
        func now(_ c: WeatherCondition) -> WidgetContent { content(c, probability: 90) }
        assert(now(.hail), "Dolu yağıyor, kapalı bir yerde kal.", "Dolu yağıyor, kapalı bir yerde kal.")
        assert(now(.thunderstorm), "Gök gürültülü sağanak var, dikkatli ol.", "Gök gürültülü sağanak var, dikkatli ol. Açık alanda kalma.")
        assert(now(.heavyRain), "Kuvvetli yağmur var, ıslanma sakın!", "Kuvvetli yağmur var, ıslanma sakın!")
        assert(now(.rain), "Yağmur var, şemsiyemi açtım!", "Yağmur var, şemsiyemi açtım! Sen de şemsiyesiz çıkma.")
        assert(now(.drizzle), "Çiseliyor, şemsiyemi açtım!", "Çiseliyor, şemsiyemi açtım! Sen de şemsiyeni al.")
        assert(now(.snow), "Kar yağıyor, atkımı taktım!", "Kar yağıyor, atkımı taktım! Sen de sıkı giyin.")
        assert(now(.sleet), "Karla karışık yağmur var, sıkı giyin.", "Karla karışık yağmur var, sıkı giyin.")
    }

    /// Thunder within the hour: he has neither the umbrella nor the scarf of the sentence.
    func testFallingNowInAnotherLook() {
        func now(_ c: WeatherCondition) -> WidgetContent {
            content(c, probability: 90) { _, h in h.condition = .thunderstorm }
        }
        for c in [WeatherCondition.rain, .drizzle] {
            XCTAssertEqual(now(c).theme, .stormy)
            assert(now(c), "Yağmur var, şemsiyesiz çıkma.", "Yağmur var, şemsiyesiz çıkma.")
        }
        assert(now(.snow), "Kar yağıyor, sıkı giyin.", "Kar yağıyor, sıkı giyin.")
    }

    func testLikelyThisHour() {
        func hour(_ c: WeatherCondition) -> WidgetContent { content(c, probability: 90, isReading: false) }
        assert(hour(.rain), "Bu saatte yağmur bekliyorum.", "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al.")
        assert(hour(.snow), "Bu saatte kar bekliyorum.", "Bu saatte kar bekliyorum. Sıkı giyin.")
        assert(hour(.sleet), "Bu saatte sulu kar bekliyorum.", "Bu saatte karla karışık yağmur bekliyorum.")
        assert(hour(.thunderstorm), "Bu saatte gök gürültüsü bekliyorum.", "Bu saatte gök gürültülü sağanak bekliyorum.")
        assert(hour(.hail), "Bu saatte dolu bekliyorum.", "Bu saatte dolu bekliyorum.")
    }

    private func from16(_ condition: WeatherCondition, _ probability: Int?) -> WidgetContent {
        content(.cloudy) { t, h in
            guard t >= TestClock.date(hour: 16) else { return }
            h.condition = condition
            h.precipitationProbability = probability
        }
    }

    func testLikelyLater() {
        assert(from16(.rain, 70), "16.00 gibi yağmur bekliyorum.", "Saat 16.00 gibi yağmur bekliyorum. Şemsiyeni yanına al.")
        assert(from16(.snow, 70), "16.00 gibi kar bekliyorum.", "Saat 16.00 gibi kar bekliyorum. Sıkı giyin.")
        assert(from16(.sleet, nil), "16.00 gibi sulu kar bekliyorum.", "Saat 16.00 gibi karla karışık yağmur bekliyorum.")
    }

    func testPossible() {
        func now(_ c: WeatherCondition) -> WidgetContent { content(c, probability: 45, isReading: false) }
        assert(now(.rain), "Bu saatlerde yağmur ihtimali %45.", "Bu saatlerde yağmur ihtimali %45. Kesin değil.")
        assert(now(.thunderstorm), "Bu saatlerde gök gürültüsü ihtimali %45.", "Bu saatlerde gök gürültülü sağanak ihtimali %45.")
        assert(from16(.rain, 40), "16.00 sonrası yağmur ihtimali %40.", "Saat 16.00 sonrası yağmur ihtimali %40. Kesin değil.")
        assert(from16(.snow, 40), "16.00 sonrası kar ihtimali %40.", "Saat 16.00 sonrası kar ihtimali %40. Kesin değil.")
        assert(from16(.hail, 40), "16.00 sonrası dolu ihtimali %40.", "Saat 16.00 sonrası dolu ihtimali %40. Kesin değil.")
        assert(from16(.sleet, 40), "16.00 sonrası sulu kar ihtimali %40.", "Saat 16.00 sonrası karla karışık yağmur ihtimali %40.")
    }

    /// Cannot come out of today's engine (rain without a probability counts as likely), but the sentence is ready.
    func testPossibleWithoutAProbability() {
        let now = TestClock.date(hour: 12)
        var a = WeatherSummaryEngine().analyze(WidgetData.snapshot(.cloudy, now), now: now)
        func make(_ hour: Int) -> (short: String, long: String) {
            a.precipitation = PrecipitationOutlook(kind: .rain, start: TestClock.date(hour: hour), end: TestClock.date(hour: 18),
                                                   lastsUntilEndOfDay: false, intensity: .unknown, maxProbability: nil,
                                                   totalMm: nil, isLikely: false)
            return WidgetSentences.make(a, hourly: [], isReading: true)
        }
        XCTAssertEqual(make(12).short, "Bu saatlerde yağmur olabilir.")
        XCTAssertEqual(make(12).long, "Bu saatlerde yağmur olabilir.")
        XCTAssertEqual(make(16).short, "16.00 sonrası yağmur olabilir.")
        XCTAssertEqual(make(16).long, "Saat 16.00 sonrası yağmur olabilir.")
    }

    /// The forecast says rain, its probability says hardly: he holds the umbrella, so he does not promise a dry day.
    func testRainWithALowProbability() {
        func hour(_ c: WeatherCondition) -> WidgetContent { content(c, probability: 10, isReading: false) }
        for c in [WeatherCondition.drizzle, .rain, .heavyRain] {
            XCTAssertEqual(hour(c).theme, .rainy)
            assert(hour(c), "Bu saatte yağmur olabilir.", "Bu saatte yağmur olabilir.")
        }
        assert(hour(.snow), "Bu saatte kar olabilir.", "Bu saatte kar olabilir.")
        assert(hour(.sleet), "Bu saatte sulu kar olabilir.", "Bu saatte karla karışık yağmur olabilir.")
        assert(hour(.thunderstorm), "Bu saatte gök gürültüsü olabilir.", "Bu saatte gök gürültülü sağanak olabilir.")
        assert(hour(.hail), "Bu saatte dolu olabilir.", "Bu saatte dolu olabilir.")
    }

    /// 14.05 of a forecast made at 12.00, with the hours from 14.00 on as given: condition and probability.
    private func afternoon(_ hours: [(WeatherCondition, Int)]) -> WidgetContent {
        let fetched = TestClock.date(hour: 12)
        let hourly = TestClock.hours(48) { i, t in
            let (condition, probability) = hours.indices.contains(i - 14) ? hours[i - 14] : (.cloudy, 0)
            return HourlyForecast(time: t, temperature: 18, condition: condition, precipitationProbability: probability, windSpeedKmh: 5)
        }
        return WidgetContent(WidgetForecast(TestClock.snapshot(hourly: hourly, now: fetched, source: .appleWeather)),
                             at: TestClock.date(hour: 14, minute: 5))
    }

    /// The period is named after its strongest hour, this hour after itself.
    func testThisHourIsNotNamedAfterALaterOne() {
        let rain = Array(repeating: (WeatherCondition.rain, 80), count: 6)
        for later in [WeatherCondition.thunderstorm, .sleet, .hail] {
            let c = afternoon(rain + [(later, 80)])
            XCTAssertEqual(c.conditionTitle, "Yağmurlu")
            assert(c, "Bu saatte yağmur bekliyorum.", "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al.")
        }
        assert(afternoon([(.rain, 80)] + Array(repeating: (.snow, 80), count: 5)),
               "Bu saatte yağmur bekliyorum.", "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al.")
        assert(afternoon([(.rain, 45), (.thunderstorm, 45)]),
               "Bu saatlerde yağmur ihtimali %45.", "Bu saatlerde yağmur ihtimali %45. Kesin değil.")
        // The hour itself names nothing: the period does.
        assert(afternoon([(.cloudy, 80), (.sleet, 80)]), "Bu saatte sulu kar bekliyorum.", "Bu saatte karla karışık yağmur bekliyorum.")
    }

    /// A reading without rain in an hour that the forecast calls rainy: the noun is that hour's.
    func testAReadingTakesTheNounFromTheHour() {
        let now = TestClock.date(hour: 12)
        let hourly = TestClock.hours(48) { i, t in
            HourlyForecast(time: t, temperature: 18, condition: i == 15 ? .thunderstorm : .rain, precipitationProbability: 80)
        }
        let current = CurrentWeather(time: now, temperature: 18, feelsLike: 18, condition: .cloudy, humidity: 60, windSpeedKmh: 5)
        let s = TestClock.snapshot(hourly: hourly, current: current, now: now, source: .appleWeather)
        assert(WidgetContent(WidgetForecast(s), at: now),
               "Bu saatte yağmur bekliyorum.", "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al.")
    }

    /// The same hours told from a fresh reading under a dry sky and, half an hour later, from the forecast: opening the app
    /// must not turn "olabilir" into "beklemiyorum".
    func testAReadingAndTheForecastAgreeOnAnHourWithALowProbability() {
        // `now` nil: the running hour is dry, and the named rain is still to come.
        func at(_ minute: Int, later: Int = 0, now: Int? = 20) -> WidgetContent {
            let fetched = TestClock.date(hour: 14, minute: 2)
            let hourly = TestClock.hours(48) { i, t in
                let rainy = (i == 14 && now != nil) || (i == 17 && later > 0)
                return HourlyForecast(time: t, temperature: 18, condition: rainy ? .rain : .cloudy,
                                      precipitationProbability: i == 14 ? now ?? 0 : i == 17 ? later : 0, windSpeedKmh: 5)
            }
            let current = CurrentWeather(time: fetched, temperature: 18, feelsLike: 18, condition: .cloudy, humidity: 60, windSpeedKmh: 5)
            let s = TestClock.snapshot(hourly: hourly, current: current, now: fetched, source: .appleWeather)
            return WidgetContent(WidgetForecast(s), at: TestClock.date(hour: 14, minute: minute))
        }
        XCTAssertEqual(at(5).state, .reading)
        XCTAssertEqual(at(45).state, .forecast)
        for minute in [5, 45] { assert(at(minute), "Bu saatte yağmur olabilir.", "Bu saatte yağmur olabilir.") }
        XCTAssertEqual(at(5, later: 80).sentence, "17.00 gibi yağmur bekliyorum.", "a likely rain later comes first under a dry sky")
        XCTAssertEqual(at(5, later: 20).sentence, "Bu saatte yağmur olabilir.")
        assert(at(5, later: 20, now: nil), "Hava bulutlu.", "Hava bulutlu.")
    }

    /// After an hour of rain "Bugün yağış beklemiyorum" would deny it.
    func testFromOneOClockOnTheDrySentenceIsAboutTheRestOfTheDay() {
        func at(_ hour: Int, _ minute: Int = 0) -> WidgetContent {
            let hourly = TestClock.hours(48) { i, t in
                HourlyForecast(time: t, temperature: 18, condition: i == 13 ? .rain : .clear, precipitationProbability: i == 13 ? 80 : 0,
                               windSpeedKmh: 5)
            }
            return WidgetContent(WidgetForecast(TestClock.snapshot(hourly: hourly, now: TestClock.date(hour: 12), source: .appleWeather)),
                                 at: TestClock.date(hour: hour, minute: minute))
        }
        XCTAssertEqual(at(13, 59).sentence, "Bu saatte yağmur bekliyorum.")
        XCTAssertEqual(at(14).sentence, "Günün kalanında yağış beklemiyorum.")
        XCTAssertLessThanOrEqual(at(14).longSentence.count, 60)
        XCTAssertEqual(content(.cloudy, hour: 12).sentence, "Bugün yağış beklemiyorum.")
        XCTAssertEqual(content(.cloudy, hour: 13).sentence, "Günün kalanında yağış beklemiyorum.")
    }

    /// He holds the umbrella now: a wetter period later does not make the rain something that only comes then.
    func testRainInThisHourComesBeforeALaterPeriod() {
        for hours in [[(WeatherCondition.rain, 40), (.cloudy, 0), (.rain, 80)], [(.rain, 20), (.cloudy, 0), (.cloudy, 0), (.rain, 35)]] {
            let c = afternoon(hours)
            XCTAssertEqual(c.theme, .rainy)
            assert(c, "Bu saatte yağmur olabilir.", "Bu saatte yağmur olabilir.")
        }
    }

    /// 15.30 to 16.30 in India: the engine leaves out the running hour after 16.00.
    func testRainInTheRunningHourOfAHalfHourZone() {
        let hourly = TestClock.hours(48) { _, t in
            HourlyForecast(time: t, temperature: 18, condition: .rain, precipitationProbability: 80)
        }
        var s = TestClock.snapshot(hourly: hourly, now: TestClock.date(hour: 11), source: .appleWeather)
        s.place.timeZoneIdentifier = "Asia/Kolkata"
        let c = WidgetContent(WidgetForecast(s), at: TestClock.date(hour: 13, minute: 40))
        XCTAssertEqual(c.forecastNote, "15.30 tahmini")
        assert(c, "Bu saatte yağmur olabilir.", "Bu saatte yağmur olabilir.")
    }

    // MARK: - Rules 7 to 14

    func testWindHeatAndSun() {
        assert(content(.clear, wind: 45), "Bugün rüzgârlı, uçurtmam havada!", "Bugün rüzgârlı, uçurtmam havada! Sıkı giyin.")
        assert(content(.clear, temperature: 30, feelsLike: 32, uv: 9), "Çok sıcak! Su iç, gölgede kal.", "Çok sıcak! Su iç, gölgede kal.")
        assert(content(.clear, temperature: 30, feelsLike: 31.9, uv: 6), "Güneş güçlü, şapkanı unutma!",
               "Güneş güçlü, şapkanı unutma! Güneş kremi de iyi olur.")
        // The day's maximum does not count, and neither does the sun at night.
        assert(content(.clear, uv: 5.9) { _, h in h.uvIndex = 9 }, "Bugün yağış beklemiyorum.",
               "Bugün yağış beklemiyorum. Hadi dışarı çıkalım!")
        assert(content(.clear, temperature: 34, uv: 9, isDay: false), "Bugün yağış beklemiyorum.", "Bugün yağış beklemiyorum.")
    }

    func testTomorrow() {
        func evening(_ c: WeatherCondition, _ p: Int?, hour: Int = 17) -> WidgetContent {
            content(.cloudy, hour: hour, daily: tomorrow(c, p))
        }
        assert(evening(.rain, 60), "Yarın yağış bekliyorum: -3° / 8°.", "Yarın yağış bekliyorum. En düşük -3°, en yüksek 8°.")
        assert(evening(.rain, nil), "Yarın yağış bekliyorum: -3° / 8°.", "Yarın yağış bekliyorum. En düşük -3°, en yüksek 8°.")
        assert(evening(.cloudy, 30), "Yarın yağış olabilir: -3° / 8°.", "Yarın yağış olabilir. En düşük -3°, en yüksek 8°.")
        assert(evening(.cloudy, 29, hour: 21), "Yarın yağış beklemiyorum: -3° / 8°.", "Yarın yağış beklemiyorum. En düşük -3°, en yüksek 8°.")
        assert(evening(.cloudy, nil), "Yarın -3° / 8° bekliyorum.", "Yarın en düşük -3°, en yüksek 8° bekliyorum.")
        XCTAssertEqual(evening(.rain, 60, hour: 16).sentence, "Günün kalanında yağış beklemiyorum.")
        XCTAssertEqual(content(.cloudy, hour: 18).sentence, "Günün kalanında yağış beklemiyorum.", "no tomorrow in the data")
    }

    func testTheNightEndsAtSeven() {
        // 14 November: 9° at 05.00 and 2° at 07.00. 15 November: -4° at 06.00.
        func night(_ hour: Int, count: Int = 48) -> String {
            let now = TestClock.date(hour: hour)
            let hourly = TestClock.hours(count) { i, t in
                HourlyForecast(time: t, temperature: [5: 9, 7: 2, 30: -4][i] ?? 12, condition: .cloudy, precipitationProbability: 0)
            }
            let current = CurrentWeather(time: now, temperature: 12, feelsLike: 12, condition: .cloudy, humidity: 60, windSpeedKmh: 5, isDay: false)
            return WidgetContent(WidgetForecast(TestClock.snapshot(hourly: hourly, current: current, now: now)), at: now).sentence
        }
        XCTAssertEqual(night(2), "Bu gece en düşük 9°. İyi geceler!")
        XCTAssertEqual(night(5), "Bu gece en düşük 9°. İyi geceler!")
        XCTAssertEqual(night(6), "Bugün yağış beklemiyorum.")
        XCTAssertEqual(night(22), "Bu gece en düşük -4°. İyi geceler!")
        XCTAssertEqual(night(22, count: 31), "Bu gece en düşük -4°. İyi geceler!")
        XCTAssertEqual(night(22, count: 30), "Günün kalanında yağış beklemiyorum.", "the hours end before 07.00")
    }

    /// Summer: the sun is up before six, and he smiles.
    func testNoGoodNightAfterSunrise() {
        func early(_ minute: Int) -> WidgetContent {
            let fetched = TestClock.date(hour: 2)
            let hourly = TestClock.hours(48) { _, t in
                HourlyForecast(time: t, temperature: 15, condition: .clear, precipitationProbability: 0, windSpeedKmh: 5)
            }
            let daily = [DailyForecast(date: TestClock.date(hour: 0), minTemperature: 15, maxTemperature: 28, condition: .clear,
                                       precipitationProbability: 0, sunrise: TestClock.date(hour: 5, minute: 10),
                                       sunset: TestClock.date(hour: 20, minute: 30))]
            return WidgetContent(WidgetForecast(TestClock.snapshot(hourly: hourly, now: fetched, daily: daily, source: .appleWeather)),
                                 at: TestClock.date(hour: 5, minute: minute))
        }
        XCTAssertEqual(early(0).sentence, "Bu gece en düşük 15°. İyi geceler!")
        XCTAssertEqual(early(30).theme, .sunny)
        assert(early(30), "Bugün yağış beklemiyorum.", "Bugün yağış beklemiyorum. Hadi dışarı çıkalım!")
    }

    /// The kite is up for the wind of the afternoon; a calm night still gets its good night.
    func testACalmNightBeforeAWindyDay() {
        func night(_ wind: Double, later: Double) -> WidgetContent {
            content(.clear, hour: 2, wind: wind, isDay: false) { t, h in
                if t == TestClock.date(hour: 16) { h.windSpeedKmh = later }
            }
        }
        XCTAssertEqual(night(5, later: 45).theme, .windy)
        XCTAssertEqual(night(5, later: 45).sentence, "Bu gece en düşük 18°. İyi geceler!")
        XCTAssertEqual(night(45, later: 5).sentence, "Bugün rüzgârlı, uçurtmam havada!")
    }

    func testColdDryAndUnknown() {
        assert(content(.cloudy, temperature: 12, feelsLike: 9.9), "Hava soğuk, sıkı giyin.", "Yağış beklemiyorum ama hava soğuk, sıkı giyin.")
        assert(content(.cloudy, temperature: 12, feelsLike: 10), "Bugün yağış beklemiyorum.", "Bugün yağış beklemiyorum.")
        // The hours end before the day does: nothing is said about rain.
        assert(content(.cloudy, temperature: 5, count: 20), "Hava soğuk, sıkı giyin.", "Hava soğuk, sıkı giyin.")
        assert(content(.partlyCloudy, count: 20), "Hava parçalı bulutlu.", "Hava parçalı bulutlu.")
        assert(content(.clear, isDay: false, count: 20), "Hava açık.", "Hava açık.")
    }

    // MARK: - All of them

    func testEverySentenceFitsAndClaimsNothingLive() {
        let temperatures: [Double] = [-25, 9, 18, 45]
        let probabilities: [Int?] = [nil, 0, 30, 60, 100]
        for condition in WeatherCondition.allCases {
            for hour in 0...23 {
                for (i, t) in temperatures.enumerated() {
                    for p in probabilities {
                        // The days take the other temperatures and probabilities in turn.
                        let daily = [DailyForecast(date: TestClock.date(hour: 0, day: 15), minTemperature: -25, maxTemperature: t,
                                                   condition: .cloudy, precipitationProbability: probabilities[(i + hour) % 5])]
                        for isReading in [true, false] {
                            let c = content(condition, hour: hour, temperature: t, probability: p, uv: Double(i * 3),
                                            isDay: (7..<18).contains(hour), isReading: isReading, daily: daily)
                            check(c, "\(condition) \(hour) \(t) \(String(describing: p)) \(isReading)")
                        }
                        // The same weather, but only from three hours later on.
                        let later = content(.cloudy, hour: hour, temperature: t, daily: daily) { time, h in
                            guard time >= TestClock.date(hour: hour + 3) else { return }
                            h.condition = condition
                            h.precipitationProbability = p
                        }
                        check(later, "later \(condition) \(hour) \(t) \(String(describing: p))")
                    }
                }
            }
        }
    }

    private func check(_ c: WidgetContent, _ message: String) {
        XCTAssertLessThanOrEqual(c.sentence.count, 42, "\(message): \(c.sentence)")
        XCTAssertLessThanOrEqual(c.longSentence.count, 60, "\(message): \(c.longSentence)")
        for text in [c.sentence, c.longSentence] {
            let words = text.lowercased(with: Locale(identifier: "tr_TR")).split { !$0.isLetter }.map(String.init)
            if c.state != .reading {
                XCTAssertFalse(words.contains("var") || words.contains("yağıyor") || words.contains("çiseliyor"), "\(message): \(text)")
            }
            XCTAssertFalse(words.contains("canlı") || text.lowercased(with: Locale(identifier: "tr_TR")).contains("şu an"), "\(message): \(text)")
        }
        XCTAssertNotEqual(c.state, .noData, message)
        XCTAssertNotEqual(c.state, .asleep, message)
    }
}
