import XCTest
@testable import PofudukCore

final class WidgetContentTests: XCTestCase {
    private let eleven = TestClock.date(hour: 11)

    private func assertNoWeather(_ c: WidgetContent, line: UInt = #line) {
        XCTAssertNil(c.temperature, line: line)
        XCTAssertNil(c.condition, line: line)
        XCTAssertNil(c.range, line: line)
        XCTAssertNil(c.dataTime, line: line)
        XCTAssertNil(c.smallDataLine, line: line)
        XCTAssertNil(c.forecastNote, line: line)
        XCTAssertEqual(c.conditionTitle, "", line: line)
        XCTAssertEqual(c.hours, [], line: line)
        XCTAssertEqual(c.sources, [], line: line)
        XCTAssertEqual(c.sourceText(appleName: "Apple Weather"), "", line: line)
        XCTAssertEqual(c.theme, .cloudy, line: line)
        XCTAssertTrue(c.isDay, line: line)
        for text in [c.sentence, c.longSentence, c.headerLine, c.dataLine ?? "", c.accessibilityLabel] {
            XCTAssertNil(text.rangeOfCharacter(from: .decimalDigits), text, line: line)
        }
    }

    // MARK: - The scenarios of the specification

    func testRainLaterToday() {
        let c = WidgetData.content(.rainyAfternoon, eleven)
        XCTAssertEqual(c.state, .reading)
        XCTAssertEqual(c.placeName, "Kadıköy")
        XCTAssertEqual(c.placeFull, "Kadıköy, İstanbul")
        XCTAssertNil(c.placeNote)
        XCTAssertEqual(c.temperature, "22°")
        XCTAssertEqual(c.conditionTitle, "Güneşli")
        XCTAssertEqual(c.condition, .clear)
        XCTAssertTrue(c.isDay)
        XCTAssertEqual(c.theme, .sunny)
        XCTAssertEqual(c.mood, .happy)
        XCTAssertEqual(c.range, "16° / 24°")
        XCTAssertEqual(c.sentence, "14.00 gibi yağmur bekliyorum.")
        XCTAssertEqual(c.longSentence, "Saat 14.00 gibi yağmur bekliyorum. Şemsiyeni yanına al.")
        XCTAssertEqual(c.dataTime, "Cmt 11.00")
        XCTAssertNil(c.forecastNote)
        XCTAssertEqual(c.dataLine, "Veri: Cmt 11.00")
        XCTAssertEqual(c.smallDataLine, "Veri 11.00")
        XCTAssertEqual(c.headerLine, "Kadıköy, İstanbul")
        XCTAssertEqual(c.hours.map(\.label), ["12.00", "13.00", "14.00", "15.00", "16.00"])
        XCTAssertEqual(c.hours.map(\.chance), [nil, nil, "%80", "%80", "%80"])
        XCTAssertEqual(c.hours.map(\.temperature), ["23°", "23°", "24°", "24°", "24°"])
        XCTAssertEqual(c.hours.map(\.condition), [.partlyCloudy, .partlyCloudy, .rain, .rain, .rain])
    }

    func testTheForecastOfThisHour() {
        let c = WidgetData.content(.rainyAfternoon, eleven, at: TestClock.date(hour: 14, minute: 20))
        XCTAssertEqual(c.state, .forecast)
        XCTAssertEqual(c.temperature, "24°")
        XCTAssertEqual(c.condition, .rain)
        XCTAssertEqual(c.theme, .rainy)
        XCTAssertEqual(c.sentence, "Bu saatte yağmur bekliyorum.")
        XCTAssertEqual(c.longSentence, "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al.")
        XCTAssertEqual(c.forecastNote, "14.00 tahmini")
        XCTAssertEqual(c.dataTime, "Cmt 11.00")
        XCTAssertEqual(c.dataLine, "14.00 tahmini · Veri: Cmt 11.00")
        XCTAssertEqual(c.smallDataLine, "Veri 11.00")
        XCTAssertEqual(c.hours.first?.label, "15.00")
    }

    func testTheEveningTellsTomorrow() {
        let c = WidgetData.content(.rainyAfternoon, eleven, at: TestClock.date(hour: 18, minute: 5))
        XCTAssertEqual(c.state, .forecast)
        XCTAssertFalse(c.isDay)
        XCTAssertEqual(c.theme, .night)
        XCTAssertEqual(c.mood, .sleeping)
        XCTAssertEqual(c.sentence, "Yarın yağış bekliyorum: 17° / 25°.")
        XCTAssertEqual(c.longSentence, "Yarın yağış bekliyorum. En düşük 17°, en yüksek 25°.")
        XCTAssertEqual(c.hours.map(\.isDay), [false, false, false, false, false])
    }

    func testTwelveHoursLaterHeSleeps() {
        let c = WidgetData.content(.rainyAfternoon, eleven, at: TestClock.date(hour: 23))
        XCTAssertEqual(c.state, .asleep)
        XCTAssertEqual(c.mood, .sleeping)
        XCTAssertEqual(c.placeName, "Kadıköy")
        XCTAssertEqual(c.sentence, "Uyuyakalmışım! Dokun, bakayım.")
        XCTAssertEqual(c.longSentence, c.sentence)
        XCTAssertEqual(c.dataLine, "Güncel veri yok")
        assertNoWeather(c)
    }

    func testTheOtherScenarios() {
        func check(_ scenario: MockWeatherData.Scenario, _ fetched: Date, _ sentence: String,
                   mood: CharacterMood? = nil, long: String? = nil, line: UInt = #line) {
            let c = WidgetData.content(scenario, fetched)
            XCTAssertEqual(c.sentence, sentence, line: line)
            if let mood { XCTAssertEqual(c.mood, mood, line: line) }
            if let long { XCTAssertEqual(c.longSentence, long, line: line) }
        }
        check(.rainyAfternoon, TestClock.date(hour: 14, minute: 10), "Yağmur var, şemsiyemi açtım!", long: "Yağmur var, şemsiyemi açtım! Sen de şemsiyesiz çıkma.")
        check(.snowy, TestClock.date(hour: 10), "Kar yağıyor, atkımı taktım!", mood: .celebrating)
        check(.stormy, TestClock.date(hour: 9), "12.00 gibi gök gürültüsü bekliyorum.", mood: .warning)
        check(.stormy, TestClock.date(hour: 13), "Gök gürültülü sağanak var, dikkatli ol.")
        check(.windy, TestClock.date(hour: 11), "Bugün rüzgârlı, uçurtmam havada!")
        check(.sunny, TestClock.date(hour: 11), "Güneş güçlü, şapkanı unutma!")
        check(.sunny, TestClock.date(hour: 23), "Bu gece en düşük 13°. İyi geceler!")
        check(.cloudy, TestClock.date(hour: 10), "Bugün yağış beklemiyorum.", long: "Bugün yağış beklemiyorum.")
    }

    func testNoData() {
        let c = WidgetContent(nil, at: eleven)
        XCTAssertEqual(c.state, .noData)
        XCTAssertEqual(c.placeName, "Pofuduk")
        XCTAssertEqual(c.mood, .happy)
        XCTAssertEqual(c.sentence, "Merhaba! Dokun, havayı anlatayım.")
        XCTAssertNil(c.dataLine)
        assertNoWeather(c)
    }

    // MARK: - Borders

    func testTheReadingLastsHalfAnHour() {
        func state(_ seconds: TimeInterval) -> WidgetContent.State {
            WidgetData.content(.sunny, eleven, at: eleven.addingTimeInterval(seconds)).state
        }
        XCTAssertEqual(state(29 * 60 + 59), .reading)
        XCTAssertEqual(state(30 * 60), .forecast)
        XCTAssertEqual(state(12 * 3600 - 1), .forecast)
        XCTAssertEqual(state(12 * 3600), .asleep)
    }

    func testAClockThatWasSetBack() {
        XCTAssertEqual(WidgetData.content(.sunny, eleven, at: eleven.addingTimeInterval(-600)).state, .reading)
        let c = WidgetData.content(.sunny, eleven, at: eleven.addingTimeInterval(-11 * 60))
        XCTAssertEqual(c.state, .asleep)
        assertNoWeather(c)
    }

    func testAMissingHourIsNotFilledFromItsNeighbour() {
        func content(_ hour: Int, _ minute: Int) -> WidgetContent {
            WidgetData.content(.sunny, eleven, at: TestClock.date(hour: hour, minute: minute)) { s in
                s.hourly.removeAll { $0.time == TestClock.date(hour: 14) }
            }
        }
        XCTAssertEqual(content(13, 59).forecastNote, "13.00 tahmini")
        XCTAssertEqual(content(14, 0).state, .asleep)
        XCTAssertEqual(content(15, 0).forecastNote, "15.00 tahmini")
    }

    func testAShortHourlyListEndsEarlier() {
        func content(_ hour: Int, _ minute: Int) -> WidgetContent {
            WidgetData.content(.sunny, eleven, at: TestClock.date(hour: hour, minute: minute)) { $0.hourly = Array($0.hourly.prefix(14)) }
        }
        XCTAssertEqual(content(13, 59).state, .forecast)
        XCTAssertEqual(content(13, 59).hours, [])
        XCTAssertEqual(content(14, 0).state, .asleep)
    }

    /// The day changes while the data stays: the range and the sentence are those of the new day.
    func testAfterMidnight() {
        let fetched = TestClock.date(hour: 20)
        XCTAssertEqual(WidgetData.content(.cloudy, fetched, at: TestClock.date(hour: 23, minute: 59)).range, "11° / 17°")
        let c = WidgetData.content(.cloudy, fetched, at: TestClock.date(hour: 0, day: 15))
        XCTAssertEqual(c.range, "12° / 18°")
        XCTAssertEqual(c.dataTime, "Cmt 20.00")
        XCTAssertEqual(c.forecastNote, "00.00 tahmini")
        XCTAssertEqual(c.sentence, "Bu gece en düşük 11°. İyi geceler!")
        XCTAssertEqual(WidgetData.content(.cloudy, fetched, at: TestClock.date(hour: 7, day: 15)).sentence, "Bugün yağış beklemiyorum.")
    }

    func testTheHourTakesItsValuesFromTheForecast() {
        // Feels like the temperature where the source does not say; no wind is no strong wind.
        let c = WidgetData.content(.windy, eleven, at: TestClock.date(hour: 12)) { s in
            for i in s.hourly.indices {
                s.hourly[i].feelsLike = nil
                s.hourly[i].windSpeedKmh = nil
                s.hourly[i].windGustKmh = nil
            }
        }
        XCTAssertEqual(c.theme, .sunny)
        XCTAssertEqual(c.sentence, "Bugün yağış beklemiyorum.")
        XCTAssertEqual(c.longSentence, "Bugün yağış beklemiyorum. Hadi biraz dışarı çıkalım!")
    }

    /// The source gives no day: the stored hours of today have to do.
    func testTheRangeWithoutADailyForecast() {
        let c = WidgetData.content(.sunny, TestClock.date(hour: 22)) { s in
            s.daily = []
            s.hourly = Array(s.hourly.prefix(24))
        }
        XCTAssertEqual(c.range, "16° / 19°")
    }

    func testSmallChancesAreNotShown() {
        let c = WidgetData.content(.cloudy, eleven) { s in
            for i in s.hourly.indices { s.hourly[i].precipitationProbability = [19, 20, nil, 0, 29][i % 5] }
        }
        XCTAssertEqual(c.hours.map(\.chance), [nil, nil, "%29", nil, "%20"])
    }

    // MARK: - Place, sources, label

    func testPlaceNotes() {
        func content(_ source: LocationSource) -> WidgetContent {
            WidgetData.content(.sunny, eleven) { $0.place.source = source }
        }
        XCTAssertEqual(content(.ipApproximate).headerLine, "Kadıköy · Yaklaşık konum")
        XCTAssertEqual(content(.lastKnown).headerLine, "Kadıköy · Son bilinen konum")
        XCTAssertEqual(content(.gps).headerLine, "Kadıköy, İstanbul")
        let city = WidgetData.content(.sunny, eleven) { $0.place.district = nil }
        XCTAssertEqual(city.placeName, "İstanbul")
        XCTAssertEqual(city.headerLine, "İstanbul")
    }

    func testSources() {
        func sources(_ source: WeatherDataSource, _ cross: WeatherDataSource?) -> String {
            WidgetData.content(.sunny, eleven) { $0.source = source; $0.crossCheckSource = cross }.sourceText(appleName: "X Weather")
        }
        XCTAssertEqual(sources(.appleWeather, nil), "X Weather")
        XCTAssertEqual(sources(.appleWeather, .appleWeather), "X Weather")
        XCTAssertEqual(sources(.appleWeather, .openMeteo), "X Weather, Open-Meteo.com")
        XCTAssertEqual(sources(.openMeteo, .appleWeather), "Open-Meteo.com, X Weather")
        XCTAssertEqual(sources(.weatherAPI, nil), "WeatherAPI.com")
    }

    func testSpokenLabels() {
        XCTAssertEqual(WidgetData.content(.rainyAfternoon, eleven) { $0.crossCheckSource = .openMeteo }.accessibilityLabel,
                       "Pofuduk. Kadıköy, İstanbul. 22 derece, güneşli. Saat 14.00 gibi yağmur bekliyorum. Şemsiyeni yanına al. "
                       + "Verinin saati Cumartesi 11.00. Kaynak: Apple Weather, Open-Meteo.com.")
        let later = WidgetData.content(.rainyAfternoon, eleven, at: TestClock.date(hour: 14, minute: 20)) { $0.place.source = .lastKnown }
        XCTAssertEqual(later.accessibilityLabel,
                       "Pofuduk. Kadıköy, İstanbul. Son bilinen konum. Saat 14.00 tahmini: 24 derece, yağmurlu. "
                       + "Bu saatte yağmur bekliyorum. Şemsiyeni yanına al. Verinin saati Cumartesi 11.00. Kaynak: Apple Weather.")
        XCTAssertEqual(WidgetData.content(.sunny, eleven, at: TestClock.date(hour: 23)).accessibilityLabel,
                       "Pofuduk. Kadıköy, İstanbul. Güncel veri yok. Yenilemek için dokun.")
        XCTAssertEqual(WidgetContent(nil, at: eleven).accessibilityLabel, "Pofuduk. Havayı göstermem için dokun.")
    }

    func testEveryWeekdayIsShortened() {
        let days = (14...20).map { WidgetData.content(.sunny, TestClock.date(hour: 9, day: $0)).dataTime }
        XCTAssertEqual(days, ["Cmt", "Paz", "Pzt", "Sal", "Çar", "Per", "Cum"].map { "\($0) 09.00" })
    }
}
