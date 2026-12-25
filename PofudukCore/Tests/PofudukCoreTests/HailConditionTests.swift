import XCTest
@testable import PofudukCore

/// Hail as a condition of its own: Apple Weather reports it, and it used to be folded into sleet ("karla karışık
/// yağmur"). The hail questions look for it first and only then at the thunderstorms it comes with.
final class HailConditionTests: XCTestCase {
    private let now = TestClock.date(hour: 9) // Saturday 14 November 2026, Istanbul
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TestClock.istanbul
        return c
    }

    /// Hours are numbered from Saturday midnight: 15 is 15:00 today, 40 is 16:00 tomorrow.
    private func forecastHours(_ spans: [(ClosedRange<Int>, WeatherCondition)], probability: Int = 80)
        -> (Int, Date) -> HourlyForecast {
        { i, time in
            if let span = spans.first(where: { $0.0.contains(i) }) {
                return HourlyForecast(time: time, temperature: 12, condition: span.1,
                                      precipitationProbability: probability, precipitationMm: 2)
            }
            return HourlyForecast(time: time, temperature: 12, condition: .cloudy,
                                  precipitationProbability: 5, precipitationMm: 0)
        }
    }

    private func snapshot(current: WeatherCondition = .cloudy, days: [(WeatherCondition, Int?)],
                          hourly: @escaping (Int, Date) -> HourlyForecast) -> WeatherSnapshot {
        let hours = TestClock.hours(72, hourly)
        let start = calendar.startOfDay(for: now)
        let daily = days.enumerated().map { i, day in
            DailyForecast(date: calendar.date(byAdding: .day, value: i, to: start)!, minTemperature: 5, maxTemperature: 12,
                          condition: day.0, precipitationProbability: day.1)
        }
        let cur = CurrentWeather(time: now, temperature: 10, feelsLike: 9, condition: current, humidity: 60, windSpeedKmh: 10)
        return TestClock.snapshot(hourly: hours, current: cur, now: now, daily: daily)
    }

    private func briefing(_ text: String, _ snapshot: WeatherSnapshot) -> Briefing {
        var conversation = ConversationManager()
        let query = conversation.interpret(text, now: now)
        return WeatherAnswerEngine().answer(query, snapshot: snapshot, now: now)
    }

    private func text(_ text: String, _ snapshot: WeatherSnapshot) -> String {
        briefing(text, snapshot).sentences.joined(separator: " ")
    }

    private var dryDays: [(WeatherCondition, Int?)] { Array(repeating: (WeatherCondition.cloudy, 10), count: 10) }
    private var cloudy: (Int, Date) -> HourlyForecast { forecastHours([]) }
    private let localCaveat = WeatherOutlookEngine.hailLocalCaveat

    // MARK: - The condition

    func testAppleHailIsHailAndTheWinterMixStaysSleet() {
        XCTAssertEqual(AppleWeatherConditionMapper.condition(rawValue: "hail"), .hail)
        XCTAssertEqual(AppleWeatherConditionMapper.condition(rawValue: "sleet"), .sleet)
        XCTAssertEqual(AppleWeatherConditionMapper.condition(rawValue: "wintryMix"), .sleet)
    }

    func testHailHasItsOwnWordsAndCountsAsPrecipitation() {
        XCTAssertTrue(WeatherCondition.hail.isPrecipitation)
        XCTAssertEqual(TurkishFormatting.conditionName(.hail), "dolu yağışlı")
        XCTAssertEqual(CharacterPersonalityEngine.precipitationNoun(.hail), "dolu")
        // Old caches without hail still decode, and hail round-trips.
        let data = try? JSONEncoder().encode([WeatherCondition.hail])
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode([WeatherCondition].self, from: $0) }, [.hail])
    }

    func testAHailRunIsAHailPeriodThatIsLikely() {
        let hours = TestClock.hours(72, forecastHours([(15...17, .hail)]))
        let outlook = WeatherSummaryEngine().precipitationOutlook(in: Array(hours[12...20]))
        XCTAssertEqual(outlook?.kind, .hail)
        XCTAssertEqual(outlook?.isLikely, true)
    }

    // MARK: - Hail questions with hail in the forecast

    func testHailLaterTodayIsSaidWithItsOwnWords() {
        let forecast = snapshot(days: dryDays, hourly: forecastHours([(15...17, .hail)]))
        XCTAssertEqual(text("Dolu ne zaman yağacak?", forecast), "Bugün saat 15.00 civarında dolu bekleniyor. \(localCaveat)")
    }

    func testHailFallingNowIsSaidAtOnce() {
        let forecast = snapshot(current: .hail, days: dryDays, hourly: cloudy)
        XCTAssertEqual(text("Dolu yağıyor mu?", forecast), "Şu an dolu yağıyor. \(localCaveat)")
    }

    func testHailOnALaterDayIsFoundByTheDayOrByItsHours() {
        var days = dryDays
        days[3] = (.hail, 70)
        XCTAssertEqual(text("Dolu ne zaman yağacak?", snapshot(days: days, hourly: cloudy)),
                       "İlk dolu ihtimali Salı günü görünüyor; yağış ihtimali yüzde 70. \(localCaveat)")

        // Tomorrow's own forecast says rain, one of its hours says hail.
        days = dryDays
        days[1] = (.rain, 70)
        let forecast = snapshot(days: days, hourly: forecastHours([(40...41, .hail)], probability: 70))
        XCTAssertEqual(text("Dolu ne zaman yağacak?", forecast),
                       "İlk dolu ihtimali yarın görünüyor; yağış ihtimali yüzde 70. \(localCaveat)")
    }

    func testHailIsLookedForBeforeThunderstorms() {
        // A storm this afternoon, hail on Wednesday: the hail is what was asked.
        var days = dryDays
        days[4] = (.hail, 60)
        let forecast = snapshot(days: days, hourly: forecastHours([(15...17, .thunderstorm)]))
        let answer = text("Dolu ne zaman yağacak?", forecast)
        XCTAssertTrue(answer.hasPrefix("İlk dolu ihtimali Çarşamba günü görünüyor"), answer)
        XCTAssertFalse(answer.contains("gök gürültülü"), answer)
        XCTAssertFalse(answer.contains(WeatherOutlookEngine.hailPreface), answer)
    }

    func testHailOnANamedDay() {
        let hours = forecastHours([(40...41, .hail)])
        XCTAssertEqual(text("Yarın dolu yağacak mı?", snapshot(days: dryDays, hourly: hours)),
                       "Yarın saat 16.00 civarında dolu bekleniyor. \(localCaveat)")

        // The day's own forecast says hail, its hours do not.
        var days = dryDays
        days[1] = (.hail, 70)
        XCTAssertEqual(text("Yarın dolu yağacak mı?", snapshot(days: days, hourly: cloudy)),
                       "Yarın dolu ihtimali var. Yağış ihtimali yüzde 70. \(localCaveat)")

        // A day beyond the hours: the day's forecast only, and a doubtful one is not named as a chance.
        days = dryDays
        days[3] = (.hail, 70)
        let tuesday = text("Salı dolu yağacak mı?", snapshot(days: days, hourly: cloudy))
        XCTAssertTrue(tuesday.contains("dolu ihtimali var. Yağış ihtimali yüzde 70."), tuesday)
        XCTAssertTrue(tuesday.hasSuffix(localCaveat), tuesday)
        days[3] = (.hail, 10)
        let doubtful = text("Salı dolu yağacak mı?", snapshot(days: days, hourly: cloudy))
        XCTAssertTrue(doubtful.contains("dolu ve gök gürültülü sağanak görünmüyor."), doubtful)
        XCTAssertFalse(doubtful.contains("ihtimali var"), doubtful)
        XCTAssertFalse(doubtful.contains(localCaveat), doubtful)
    }

    func testSeveralDaysSayTheirOwnKindAndEndWithOneCaveat() {
        // Saturday a thunderstorm, Sunday hail: nothing stands in for hail on Sunday, so no preface; the thunderstorm
        // found makes the answer end with the caveat that it does not tell where the hail falls.
        let forecast = snapshot(days: dryDays, hourly: forecastHours([(15...17, .thunderstorm), (30...32, .hail)]))
        let answer = briefing("Hafta sonu dolu yağacak mı?", forecast).sentences
        XCTAssertEqual(answer, ["Bugün saat 15.00 civarında gök gürültülü sağanak bekleniyor.",
                                "Yarın saat 06.00 civarında dolu bekleniyor.",
                                WeatherOutlookEngine.hailCaveat])
        // Hail on both days: only the local caveat, once.
        let both = snapshot(days: dryDays, hourly: forecastHours([(15...17, .hail), (30...32, .hail)]))
        let sentences = briefing("Hafta sonu dolu yağacak mı?", both).sentences
        XCTAssertEqual(sentences.filter { $0 == localCaveat }.count, 1, "\(sentences)")
        XCTAssertEqual(sentences.last, localCaveat)
        XCTAssertFalse(sentences.contains(WeatherOutlookEngine.hailPreface))
    }

    func testHailNamedDayWhileItFallsAndPartsOfTheDay() {
        // Falling now, asked about today by name.
        let now = snapshot(current: .hail, days: dryDays, hourly: forecastHours([(9...10, .hail)]))
        XCTAssertEqual(text("Bugün dolu yağıyor mu?", now), "Şu an dolu yağıyor. \(localCaveat)")

        // Hail tomorrow at 16:00: the evening has none, the afternoon hour is named without repeating its time.
        let hours = forecastHours([(40...40, .hail)])
        let forecast = snapshot(days: dryDays, hourly: hours)
        XCTAssertEqual(text("Yarın saat 16'da dolu yağar mı?", forecast), "Yarın saat 16.00 civarında dolu bekleniyor. \(localCaveat)")
        let evening = text("Yarın akşam dolu yağar mı?", forecast)
        XCTAssertTrue(evening.hasPrefix("Yarın akşam dolu ve gök gürültülü sağanak görünmüyor."), evening)
        XCTAssertFalse(evening.contains(localCaveat), evening)
    }

    func testWeakAndStrayHailAreNotPromises() {
        // 40 %: a chance, not an expectation.
        let weak = snapshot(days: dryDays, hourly: forecastHours([(15...16, .hail)], probability: 40))
        XCTAssertEqual(text("Dolu ne zaman yağacak?", weak), "Bugün saat 15.00 civarında dolu ihtimali var. \(localCaveat)")
        // 20 %: a stray hour is nothing, and a doubtful hail day is not counted either.
        let stray = text("Dolu ne zaman yağacak?", snapshot(days: dryDays, hourly: forecastHours([(15...16, .hail)], probability: 20)))
        XCTAssertTrue(stray.hasPrefix("Önümüzdeki 9 günde dolu ve gök gürültülü sağanak görünmüyor."), stray)
        var days = dryDays
        days[2] = (.hail, 10)
        let doubtful = text("Dolu ne zaman yağacak?", snapshot(days: days, hourly: cloudy))
        XCTAssertFalse(doubtful.contains("İlk dolu"), doubtful)
    }

    func testRainTurningToHailIsToldAsHail() {
        // It rains now; hail is forecast next, or after dry hours.
        for (hours, words) in [(10...11, "saat 10.00 civarında doluya dönmesi bekleniyor"),
                               (15...16, "ara verebilir; saat 15.00 civarında dolu bekleniyor")] {
            let forecast = snapshot(current: .rain, days: dryDays, hourly: forecastHours([(hours, .hail)]))
            let rain = text("Yağmur ne zaman yağacak?", forecast)
            XCTAssertTrue(rain.contains(words), rain)
            let said = CharacterPersonalityEngine().precipitationSentences(WeatherSummaryEngine().analyze(forecast, now: now)).joined(separator: " ")
            XCTAssertTrue(said.contains(words), said)
        }
    }

    // MARK: - Thunder questions do not take hail for a storm

    func testThunderQuestionsDoNotCountHail() {
        var days = dryDays
        days[3] = (.hail, 70)
        let forecast = snapshot(days: days, hourly: forecastHours([(40...41, .hail)]))
        XCTAssertEqual(text("Gök gürültüsü olacak mı?", forecast),
                       "Önümüzdeki 9 günde gök gürültülü sağanak görünmüyor. Daha uzak günler için şu an tahminim yok.")
        let tomorrow = text("Yarın gök gürültüsü olacak mı?", forecast)
        XCTAssertTrue(tomorrow.hasPrefix("Yarın gök gürültülü sağanak görünmüyor."), tomorrow)
        XCTAssertFalse(tomorrow.contains(localCaveat), tomorrow)
        XCTAssertFalse(tomorrow.contains(WeatherOutlookEngine.hailPreface), tomorrow)
    }

    // MARK: - Elsewhere in the app

    func testADayWithHailIsCalledHailUnlessThereIsAThunderstorm() {
        XCTAssertEqual(DayOutlookEngine.condition(of: [.rain, .hail, .snow, .cloudy]), .hail)
        XCTAssertEqual(DayOutlookEngine.condition(of: [.hail, .thunderstorm]), .thunderstorm)
    }

    func testHailCountsAsSevereAsAThunderstormWhenObserved() {
        XCTAssertEqual(CurrentConditionsReconciler.severity(.hail), CurrentConditionsReconciler.severity(.thunderstorm))
    }
}
