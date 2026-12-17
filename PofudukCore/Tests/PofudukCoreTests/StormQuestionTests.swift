import XCTest
@testable import PofudukCore

/// Owner's report: "dolu ne zaman yağacak" was answered with the rain's talk. Hail has no data of its own in the
/// forecast: it is answered from the thunderstorms, and says so.
final class StormQuestionTests: XCTestCase {
    private let parser = WeatherQueryParser()
    private let now = TestClock.date(hour: 9) // Saturday 14 November 2026, Istanbul
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TestClock.istanbul
        return c
    }

    private func snapshot(current: WeatherCondition = .cloudy, days: [(WeatherCondition, Int?)],
                          hourly: ((Int, Date) -> HourlyForecast)? = nil) -> WeatherSnapshot {
        let hours = TestClock.hours(72) { i, time in
            hourly?(i, time) ?? HourlyForecast(time: time, temperature: 10, condition: .cloudy,
                                               precipitationProbability: 5, precipitationMm: 0)
        }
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

    private func stormyHours(_ range: ClosedRange<Int>, probability: Int = 80) -> (Int, Date) -> HourlyForecast {
        { i, time in
            let storm = range.contains(i)
            return HourlyForecast(time: time, temperature: 18, condition: storm ? .thunderstorm : .cloudy,
                                  precipitationProbability: storm ? probability : 5, precipitationMm: storm ? 2 : 0)
        }
    }

    // MARK: - Parser

    func testHailQuestionsAreHailQuestions() {
        for question in ["Dolu yağacak mı?", "Dolu ne zaman yağacak?", "Ne zaman dolu yağacak", "Dolu var mı?",
                         "Yarın dolu yağar mı", "Dolu bekleniyor mu", "İstanbul'da dolu yağacak mı"] {
            XCTAssertEqual(parser.parse(question).topic, .hail, question)
        }
        XCTAssertEqual(parser.parse("Yarın dolu yağar mı").date, .tomorrow)
        XCTAssertTrue(parser.parse("Dolu ne zaman yağacak?").asksWhen)
        XCTAssertEqual(parser.parse("İstanbul'da dolu yağacak mı").province?.name, "İstanbul")
    }

    func testThunderQuestionsAreThunderQuestions() {
        for question in ["Gök gürültüsü olacak mı?", "Yıldırım düşer mi", "Şimşek çakacak mı", "Bu akşam gök gürültülü mü",
                         "Ne zaman gök gürültüsü olacak"] {
            XCTAssertEqual(parser.parse(question).topic, .thunder, question)
        }
    }

    func testHailAndThunderNamedWithOtherPrecipitationStayRainQuestions() {
        XCTAssertEqual(parser.parse("Dolu ya da kar yağacak mı").topic, .rain)
        XCTAssertEqual(parser.parse("Yağmur ve dolu var mı").topic, .rain)
        XCTAssertEqual(parser.parse("Gök gürültülü yağmur var mı").topic, .rain)
        XCTAssertEqual(parser.parse("Sağanak ve dolu olacak mı").topic, .rain)
    }

    func testHailEndingAndOtherQuestionsAboutItKeepTheirTopic() {
        XCTAssertEqual(parser.parse("Dolu ne zaman dinecek").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Dolu yağarsa dışarı çıkabilir miyim").topic, .goingOut)
        XCTAssertEqual(parser.parse("Dolu için şemsiye alayım mı").topic, .umbrella)
        XCTAssertEqual(parser.parse("Dolu yağarsa ne giymeliyim").topic, .clothing)
    }

    func testHowLongAStormLastsIsTheRainsEnding() {
        for question in ["Gök gürültüsü ne zaman geçecek", "Dolu ne zaman geçer", "Dolu ne kadar sürecek",
                         "Gök gürültüsü devam edecek mi"] {
            XCTAssertEqual(parser.parse(question).topic, .rainTiming, question)
        }
    }

    func testGeneralPrecipitationNamedWithHailIsARainQuestion() {
        XCTAssertEqual(parser.parse("Yağış ya da dolu var mı").topic, .rain)
        XCTAssertEqual(parser.parse("Yarın yağış ve gök gürültüsü olacak mı").topic, .rain)
        // "Dolu yağışı" is the hail's own fall.
        XCTAssertEqual(parser.parse("Dolu yağışı ne zaman").topic, .hail)
    }

    func testAPlaceCalledYildirimOrSimsekIsNoStorm() {
        XCTAssertEqual(parser.parse("Yıldırım'da hava nasıl?").topic, .overview)
        XCTAssertEqual(parser.parse("Şimşek'te yarın hava nasıl").topic, .overview)
    }

    /// Phone report: "Bursa Yıldırım hava durumu" (no apostrophe) read as lightning. Yıldırım is a district of Bursa.
    func testAPlaceCalledYildirimOrSimsekWithoutApostropheIsNoStorm() {
        for question in ["Bursa Yıldırım hava durumu", "bursa yıldırım hava durumu", "Yıldırım Bursa hava durumu",
                         "Bursa Yıldırım hava nasıl", "Bursa Yıldırım yarın hava nasıl", "Bursa Yıldırım nasıl",
                         "Bursa Yıldırım ilçesi hava durumu", "Bursa'nın Yıldırım ilçesinde hava nasıl",
                         "Ankara Şimşek hava durumu"] {
            let intent = parser.parse(question)
            XCTAssertEqual(intent.topic, .overview, question)
            XCTAssertNotNil(intent.province, question)
        }
        XCTAssertEqual(parser.parse("Bursa Yıldırım hava durumu").province?.name, "Bursa")
        XCTAssertEqual(parser.parse("Bursa Yıldırım yarın hava nasıl").date, .tomorrow)
        // The rain question about the district stays a rain question.
        XCTAssertEqual(parser.parse("Bursa Yıldırım ilçesinde yarın yağmur var mı").topic, .rain)
    }

    /// The name with another topic of the question: it is that topic's question, about a place.
    func testAPlaceCalledYildirimKeepsTheTopicOfTheQuestion() {
        let cases: [(String, WeatherTopic)] = [
            ("Bursa Yıldırım yarın kaç derece", .temperature), ("Bursa Yıldırım rüzgar var mı", .wind),
            ("Bursa Yıldırım güneşli mi", .sunny), ("Bursa Yıldırım kar yağacak mı", .snow),
            ("Bursa Yıldırım ne giyeyim", .clothing), ("Bursa Yıldırım şemsiye lazım mı", .umbrella),
            ("Bursa Yıldırım yarın nasıl", .overview), ("Yıldırım Bursa yarın nasıl", .overview),
            ("Bursa Yıldırım Mimar Sinan hava durumu", .overview), ("Hava durumu Bursa Yıldırım", .overview),
            ("Bursa hava durumu Yıldırım", .overview), ("Bursa Yıldırım dolu var mı", .hail),
            ("Yıldırım kaç derece", .temperature), ("Yıldırım Mahallesi hava durumu", .overview),
        ]
        for (question, topic) in cases { XCTAssertEqual(parser.parse(question).topic, topic, question) }
    }

    /// Not in the offline lists: the name is looked up like any other place.
    func testYildirimAloneBeforeHavaIsAPlaceToLookUp() {
        for question in ["Yıldırım hava durumu", "yıldırım havası", "Yıldırım hava nasıl", "Yıldırım için hava",
                         "Yıldırım yarın hava nasıl", "Yıldırım bu akşam hava nasıl", "Hava durumu Yıldırım"] {
            let intent = parser.parse(question)
            XCTAssertEqual(intent.topic, .overview, question)
            XCTAssertEqual(intent.placeMention, "Yıldırım", question)
            XCTAssertTrue(intent.placeMentionIsGuess, question)
        }
        XCTAssertEqual(parser.parse("Şimşek hava durumu").placeMention, "Şimşek")
    }

    /// The same words asked about as lightning stay storm questions, with a province or without.
    func testLightningAskedAboutNextToAProvinceIsStillAStormQuestion() {
        for question in ["Bursa'da yıldırım var mı", "Bursa yıldırım düşer mi", "Bursa yıldırım var mı hava",
                         "İstanbul'da hava nasıl, yıldırım var mı", "Hava nasıl olacak, yıldırım düşer mi",
                         "Hava nasıl, İstanbul'da yıldırım var mı", "Yarın Bursa Yıldırım var mı hava",
                         "Bursa şimşek çakacak mı hava", "Hava durumu İstanbul yıldırım uyarısı var mı",
                         "Bursa yıldırım yarın var mı hava durumu", "Yıldırım İstanbul düşer mi hava durumu",
                         "Bursa yıldırım olabilir mi", "Bursa yıldırım yarın olacak mı", "Yıldırım ne zaman düşecek Bursa hava",
                         "Bursa yıldırım riski var mı hava nasıl", "Bursa yıldırım varmı hava durumu",
                         "Bursa'nın Yıldırım ilçesinde yıldırım düştü mü", "Yıldırım düşer mi", "Yıldırım çarpar mı"] {
            XCTAssertEqual(parser.parse(question).topic, .thunder, question)
        }
        // Going out and the umbrella are still those questions, as before.
        XCTAssertEqual(parser.parse("Yıldırım olduğunda dışarı çıkabilir miyim").topic, .goingOut)
        XCTAssertEqual(parser.parse("Yıldırım düşerse ne giymeliyim").topic, .clothing)
    }

    func testAskingWhereItFallsOrUsingOtherWordsIsStillAStormQuestion() {
        XCTAssertEqual(parser.parse("Şu an dışarıda dolu yağıyor mu").topic, .hail)
        XCTAssertEqual(parser.parse("Dışarıda gök gürültüsü var mı").topic, .thunder)
        XCTAssertEqual(parser.parse("Gök gürlüyor mu").topic, .thunder)
        XCTAssertEqual(parser.parse("Yarın gök gürler mi").topic, .thunder)
    }

    func testHailAndThunderLookAheadWhenNoDayIsNamed() {
        var conversation = ConversationManager()
        XCTAssertTrue(conversation.interpret("Dolu ne zaman yağacak?", now: now).looksAhead)
        conversation = ConversationManager()
        XCTAssertFalse(conversation.interpret("Yarın dolu yağacak mı?", now: now).looksAhead)
        // "Yarın hava nasıl?" and then "Dolu ne zaman yağacak?": asking when is not asking about tomorrow.
        conversation = ConversationManager()
        _ = conversation.interpret("Yarın hava nasıl?", now: now)
        let asksWhen = conversation.interpret("Dolu ne zaman yağacak?", now: now)
        XCTAssertEqual(asksWhen.topic, .hail)
        XCTAssertTrue(asksWhen.looksAhead)
        // Without "ne zaman" a follow-up keeps the day.
        conversation = ConversationManager()
        _ = conversation.interpret("Yarın hava nasıl?", now: now)
        XCTAssertFalse(conversation.interpret("Gök gürültüsü olacak mı?", now: now).looksAhead)
        // The same for thunder: asking when looks ahead.
        conversation = ConversationManager()
        _ = conversation.interpret("Yarın hava nasıl?", now: now)
        let thunderWhen = conversation.interpret("Ne zaman gök gürültüsü olacak", now: now)
        XCTAssertEqual(thunderWhen.topic, .thunder)
        XCTAssertTrue(thunderWhen.looksAhead)
    }

    // MARK: - Hail

    func testHailWithNoThunderstormSaysWhatItLooksAtAndThatNoneIsSeen() {
        let answer = text("Dolu ne zaman yağacak?", snapshot(days: dryDays))
        XCTAssertTrue(answer.hasPrefix("Önümüzdeki 9 günde dolu ve gök gürültülü sağanak görünmüyor."), answer)
        XCTAssertFalse(answer.contains("dolu da beklemiyorum"), "what the forecast shows is said, not a promise: \(answer)")
        XCTAssertTrue(answer.contains("Daha uzak günler için şu an tahminim yok."), answer)
        XCTAssertFalse(answer.contains(WeatherOutlookEngine.hailPreface), "nothing was found to stand in for hail")
        XCTAssertFalse(answer.contains(WeatherOutlookEngine.hailCaveat), "no storm, nothing to be careful about")
        XCTAssertNil(briefing("Dolu ne zaman yağacak?", snapshot(days: dryDays)).action, "no long-range data for storms")
    }

    func testHailThatIsNotAboutRainWhileItRainsNow() {
        // The owner's case: it rains now, and the answer must not be "Şu an yağmur var; sürüp sürmeyeceği kesin değil".
        var days = dryDays
        days[3] = (.thunderstorm, 70)
        let answer = text("Dolu ne zaman yağacak?", snapshot(current: .rain, days: days))
        XCTAssertTrue(answer.hasPrefix(WeatherOutlookEngine.hailPreface), "no hail in the forecast, the storm stands in: \(answer)")
        XCTAssertTrue(answer.contains("İlk gök gürültülü sağanak ihtimali Salı günü görünüyor; yağış ihtimali yüzde 70."), answer)
        XCTAssertTrue(answer.hasSuffix(WeatherOutlookEngine.hailCaveat), answer)
        XCTAssertFalse(answer.contains("sürüp sürmeyeceği kesin değil"), answer)
    }

    func testHailTomorrowIsSaidAsTomorrow() {
        var days = dryDays
        days[1] = (.thunderstorm, 60)
        XCTAssertTrue(text("Dolu var mı?", snapshot(days: days)).contains("İlk gök gürültülü sağanak ihtimali yarın görünüyor"))
    }

    func testAThunderstormLaterTodayAnswersAtOnce() {
        let stormy = snapshot(days: dryDays, hourly: stormyHours(15...17))
        let answer = text("Dolu ne zaman yağacak?", stormy)
        XCTAssertTrue(answer.contains("Bugün saat 15.00 civarında gök gürültülü sağanak bekleniyor."), answer)
        XCTAssertTrue(answer.hasPrefix(WeatherOutlookEngine.hailPreface), answer)
        XCTAssertTrue(answer.hasSuffix(WeatherOutlookEngine.hailCaveat), answer)
        XCTAssertFalse(answer.contains("Önümüzdeki"), "settled today, the coming days are not searched")
    }

    func testAThunderstormNowAnswersAtOnce() {
        let answer = text("Dolu var mı?", snapshot(current: .thunderstorm, days: dryDays))
        XCTAssertTrue(answer.contains("Şu an gök gürültülü sağanak var."), answer)
        XCTAssertTrue(answer.hasSuffix(WeatherOutlookEngine.hailCaveat), answer)
    }

    func testAWeakThunderstormChanceIsSaidAsAChance() {
        let faint = snapshot(days: dryDays, hourly: stormyHours(15...17, probability: 35))
        XCTAssertTrue(text("Dolu ne zaman yağacak?", faint).contains("Bugün saat 15.00 civarında gök gürültülü sağanak ihtimali var."))
    }

    func testADoubtfulThunderstormDayIsNotCounted() {
        var days = dryDays
        days[2] = (.thunderstorm, 10)
        XCTAssertFalse(text("Dolu ne zaman yağacak?", snapshot(days: days)).contains("İlk gök gürültülü"))
    }

    func testHailOnANamedDay() {
        var days = dryDays
        days[1] = (.thunderstorm, 70)
        let stormyTomorrow = snapshot(days: days, hourly: { i, time in
            let storm = (30...32).contains(i)
            return HourlyForecast(time: time, temperature: 18, condition: storm ? .thunderstorm : .cloudy,
                                  precipitationProbability: storm ? 75 : 5, precipitationMm: storm ? 2 : 0)
        })
        let answer = text("Yarın dolu yağacak mı?", stormyTomorrow)
        XCTAssertTrue(answer.contains("Yarın saat"), answer)
        XCTAssertTrue(answer.contains("gök gürültülü sağanak bekleniyor."), answer)
        XCTAssertTrue(answer.hasSuffix(WeatherOutlookEngine.hailCaveat), answer)

        let calm = text("Yarın dolu yağacak mı?", snapshot(days: dryDays))
        XCTAssertTrue(calm.contains("Yarın dolu ve gök gürültülü sağanak görünmüyor."), calm)
        XCTAssertFalse(calm.contains("dolu da beklemiyorum"), calm)
        XCTAssertFalse(calm.contains(WeatherOutlookEngine.hailCaveat), calm)
    }

    func testHailOnANamedDayWithRainSaysTheRain() {
        let rainy = snapshot(days: dryDays, hourly: { i, time in
            let wet = (30...33).contains(i)
            return HourlyForecast(time: time, temperature: 9, condition: wet ? .rain : .cloudy,
                                  precipitationProbability: wet ? 80 : 5, precipitationMm: wet ? 2 : 0)
        })
        let answer = text("Yarın dolu yağacak mı?", rainy)
        XCTAssertTrue(answer.contains("Yarın dolu ve gök gürültülü sağanak görünmüyor."), answer)
        XCTAssertTrue(answer.contains("yağmur bekleniyor"), answer)
    }

    func testADayBeyondTheHoursIsAnsweredFromItsOwnForecast() {
        // The hourly data covers three days; Tuesday has the day's forecast only.
        var days = dryDays
        days[3] = (.thunderstorm, 70)
        let stormy = text("Salı dolu yağacak mı?", snapshot(days: days))
        XCTAssertTrue(stormy.contains("gök gürültülü sağanak ihtimali var. Yağış ihtimali yüzde 70."), stormy)
        XCTAssertTrue(stormy.hasSuffix(WeatherOutlookEngine.hailCaveat), stormy)

        // A doubtful thunderstorm day is "none", and is not named again as a chance.
        days[3] = (.thunderstorm, 10)
        let doubtful = text("Salı dolu yağacak mı?", snapshot(days: days))
        XCTAssertTrue(doubtful.contains("gök gürültülü sağanak görünmüyor."), doubtful)
        XCTAssertFalse(doubtful.contains("ihtimali var"), doubtful)
        XCTAssertFalse(doubtful.contains(WeatherOutlookEngine.hailCaveat), doubtful)

        days[3] = (.rain, 60)
        let rainy = text("Salı dolu yağacak mı?", snapshot(days: days))
        XCTAssertTrue(rainy.contains("gök gürültülü sağanak görünmüyor."), rainy)
        XCTAssertTrue(rainy.contains("yağmur ihtimali var."), rainy)
        XCTAssertFalse(rainy.contains(WeatherOutlookEngine.hailCaveat), rainy)
    }

    func testTheDaysOwnThunderstormForecastCountsWhenTheHoursDoNotShowIt() {
        var days = dryDays
        days[1] = (.thunderstorm, 70)
        let answer = text("Yarın dolu yağacak mı?", snapshot(days: days))
        XCTAssertTrue(answer.contains("Yarın gök gürültülü sağanak ihtimali var. Yağış ihtimali yüzde 70."), answer)
        XCTAssertTrue(answer.hasSuffix(WeatherOutlookEngine.hailCaveat), answer)

        // Not for a part of the day the day's figure does not speak for, and not for today, whose figure covers hours gone.
        let evening = text("Yarın akşam dolu yağar mı?", snapshot(days: days, hourly: stormyHours(30...32)))
        XCTAssertTrue(evening.contains("gök gürültülü sağanak görünmüyor."), evening)
        XCTAssertFalse(evening.contains(WeatherOutlookEngine.hailCaveat), evening)
        days[0] = (.thunderstorm, 70)
        let today = text("Bugün dolu yağacak mı?", snapshot(days: days))
        XCTAssertTrue(today.contains("gök gürültülü sağanak görünmüyor."), today)
    }

    func testPartsOfTheDayAreAnsweredForThatPart() {
        // Saturday 14 November, 09:00. The stormy hours are numbered from midnight: 19 is 19:00 today, 39 is 15:00 tomorrow.
        let hourAnswer = text("Yarın saat 15'te gök gürültüsü olacak mı", snapshot(days: dryDays, hourly: stormyHours(39...39)))
        XCTAssertEqual(hourAnswer, "Yarın saat 15.00 civarında gök gürültülü sağanak bekleniyor.")

        let afternoonStorm = snapshot(days: dryDays, hourly: stormyHours(15...17))
        let notEvening = text("Bu akşam dolu yağacak mı?", afternoonStorm)
        XCTAssertTrue(notEvening.contains("Bu akşam dolu ve gök gürültülü sağanak görünmüyor."), notEvening)
        XCTAssertFalse(notEvening.contains(WeatherOutlookEngine.hailCaveat), notEvening)

        let eveningStorm = text("Bu akşam dolu yağacak mı?", snapshot(days: dryDays, hourly: stormyHours(19...19)))
        XCTAssertTrue(eveningStorm.contains("Bu akşam saat 19.00 civarında gök gürültülü sağanak bekleniyor."), eveningStorm)
        XCTAssertTrue(eveningStorm.hasSuffix(WeatherOutlookEngine.hailCaveat), eveningStorm)
    }

    func testAStormInTheHoursOfALaterDayIsFoundWhateverTheDaySays() {
        // Tomorrow's own forecast says rain, one of its hours says thunderstorm: the question without a day finds it, as
        // the question about tomorrow does.
        var days = dryDays
        days[1] = (.rain, 70)
        let forecast = snapshot(days: days, hourly: stormyHours(40...41, probability: 70))
        let ahead = text("Dolu ne zaman yağacak?", forecast)
        XCTAssertTrue(ahead.contains("İlk gök gürültülü sağanak ihtimali yarın görünüyor; yağış ihtimali yüzde 70."), ahead)
        XCTAssertTrue(text("Yarın dolu yağacak mı?", forecast).contains("gök gürültülü sağanak bekleniyor."))
    }

    func testAStrayThunderstormHourIsNotAChance() {
        let stray = text("Dolu ne zaman yağacak?", snapshot(days: dryDays, hourly: stormyHours(15...17, probability: 20)))
        XCTAssertFalse(stray.contains("Bugün saat"), stray)
        XCTAssertTrue(stray.contains("Önümüzdeki 9 günde dolu ve gök gürültülü sağanak görünmüyor."), stray)
    }

    func testSeveralDaysSayTheHailPrefaceAndCaveatOnce() {
        // "Hafta sonu": Saturday (today) and Sunday, each with its own line, the preface first and the caveat last.
        var days = dryDays
        days[1] = (.thunderstorm, 70)
        let stormySunday = snapshot(days: days, hourly: stormyHours(30...32, probability: 75))
        let answer = briefing("Hafta sonu dolu yağacak mı?", stormySunday).sentences
        XCTAssertEqual(answer.first, WeatherOutlookEngine.hailPreface)
        XCTAssertEqual(answer.last, WeatherOutlookEngine.hailCaveat)
        XCTAssertEqual(answer.filter { $0 == WeatherOutlookEngine.hailPreface }.count, 1, "preface once")
        XCTAssertEqual(answer.filter { $0 == WeatherOutlookEngine.hailCaveat }.count, 1, "caveat once")
        XCTAssertTrue(answer.contains { $0.hasPrefix("Bugün dolu ve gök gürültülü sağanak görünmüyor") }, answer.joined(separator: " "))
        XCTAssertTrue(answer.contains { $0.contains("gök gürültülü sağanak bekleniyor") }, answer.joined(separator: " "))

        // Nothing found: no preface (nothing stands in for hail) and no caveat.
        let calm = briefing("Hafta sonu dolu yağacak mı?", snapshot(days: dryDays)).sentences
        XCTAssertFalse(calm.contains(WeatherOutlookEngine.hailPreface))
        XCTAssertFalse(calm.contains(WeatherOutlookEngine.hailCaveat))
        XCTAssertEqual(calm.count, 2, "one line for each day: \(calm)")
    }

    // MARK: - Thunder

    func testThunderHasNoHailTalk() {
        let answer = text("Gök gürültüsü olacak mı?", snapshot(days: dryDays))
        XCTAssertFalse(answer.contains("Dolu"), answer)
        XCTAssertTrue(answer.contains("Önümüzdeki 9 günde gök gürültülü sağanak görünmüyor."), answer)

        let stormy = text("Şimşek çakacak mı", snapshot(days: dryDays, hourly: stormyHours(15...17)))
        XCTAssertEqual(stormy, "Bugün saat 15.00 civarında gök gürültülü sağanak bekleniyor.")
    }

    func testThunderOnANamedDay() {
        XCTAssertTrue(text("Yarın yıldırım düşer mi", snapshot(days: dryDays))
            .contains("Yarın gök gürültülü sağanak görünmüyor."))
        var days = dryDays
        days[1] = (.thunderstorm, 70)
        let stormy = text("Yarın yıldırım düşer mi", snapshot(days: days, hourly: stormyHours(40...41)))
        XCTAssertTrue(stormy.contains("gök gürültülü sağanak bekleniyor."), stormy)
        XCTAssertFalse(stormy.contains("Dolu"), stormy)
    }

    func testAThunderstormOnALaterDayHasNoHailCaveat() {
        var days = dryDays
        days[3] = (.thunderstorm, 70)
        XCTAssertEqual(text("Gök gürültüsü olacak mı?", snapshot(days: days)),
                       "İlk gök gürültülü sağanak ihtimali Salı günü görünüyor; yağış ihtimali yüzde 70.")
    }

    func testHailAndThunderNeverOfferTheLongRangeScreen() {
        let forecast = snapshot(days: dryDays)
        for question in ["Dolu ne zaman yağacak?", "Gök gürültüsü olacak mı?"] {
            var conversation = ConversationManager()
            let query = conversation.interpret(question, now: now)
            XCTAssertFalse(WeatherAnswerEngine().needsLongRange(for: query, snapshot: forecast, now: now), question)
        }
    }

    func testTheHailAnswerIsNeverTheRainAnswer() {
        // The owner's case: it rains now and the rain is a weak chance: the rain answer says it is not certain it goes on.
        let wet = snapshot(current: .rain, days: dryDays, hourly: { i, time in
            let weak = (9...10).contains(i)
            return HourlyForecast(time: time, temperature: 10, condition: weak ? .rain : .cloudy,
                                  precipitationProbability: weak ? 40 : 5, precipitationMm: weak ? 0.5 : 0)
        })
        let rain = text("Yağmur ne zaman yağacak?", wet)
        XCTAssertTrue(rain.contains("sürüp sürmeyeceği kesin değil"), "the fixture must reproduce the report: \(rain)")
        let hail = text("Dolu ne zaman yağacak?", wet)
        XCTAssertNotEqual(rain, hail)
        XCTAssertFalse(hail.contains("sürüp sürmeyeceği kesin değil"), hail)
        XCTAssertTrue(hail.contains("dolu ve gök gürültülü sağanak görünmüyor"), hail)
    }
}
