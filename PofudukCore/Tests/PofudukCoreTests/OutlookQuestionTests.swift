import XCTest
@testable import PofudukCore

/// Owner's report: "kar var mı / kar ne zaman yağacak" and "İstanbul'da ne zaman güneşli günler olacak" were both
/// answered with "Şu an yağmur var; sürüp sürmeyeceği kesin değil".
final class OutlookQuestionTests: XCTestCase {
    private let parser = WeatherQueryParser()
    private let now = TestClock.date(hour: 9) // Saturday 14 November 2026, Istanbul
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TestClock.istanbul
        return c
    }

    /// A snapshot with the given sky for each day, today first; dry hours unless `hourly` says otherwise.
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

    private func longRangeDay(_ offset: Int, rain: Int? = nil, snow: Int? = nil) -> OutlookDay {
        OutlookDay(date: calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!,
                   rainChance: rain, snowChance: snow)
    }

    private func briefing(_ text: String, _ snapshot: WeatherSnapshot, longRange: [OutlookDay]? = nil) -> Briefing {
        var conversation = ConversationManager()
        let query = conversation.interpret(text, now: now)
        return WeatherAnswerEngine().answer(query, snapshot: snapshot, now: now, longRange: longRange)
    }

    private func text(_ text: String, _ snapshot: WeatherSnapshot, longRange: [OutlookDay]? = nil) -> String {
        briefing(text, snapshot, longRange: longRange).sentences.joined(separator: " ")
    }

    /// Ten dry days: nothing to find.
    private var dryDays: [(WeatherCondition, Int?)] { Array(repeating: (WeatherCondition.cloudy, 10), count: 10) }

    // MARK: - Parser

    func testSnowQuestions() {
        for question in ["Kar var mı?", "Kar ne zaman yağacak?", "Ne zaman kar yağacak?", "Yarın kar yağacak mı?",
                         "İstanbul'da kar yağar mı", "Bu hafta kar var mı", "Kar yağışı olacak mı"] {
            XCTAssertEqual(parser.parse(question).topic, .snow, question)
        }
        XCTAssertEqual(parser.parse("Kars'ta kar var mı").topic, .snow)
        XCTAssertEqual(parser.parse("Kars'ta kar var mı").province?.name, "Kars")
        XCTAssertEqual(parser.parse("Yarın kar yağacak mı?").date, .tomorrow)
    }

    func testSnowEndingAndOtherRainStayRainQuestions() {
        XCTAssertEqual(parser.parse("Kar ne zaman duracak?").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Kar yağışı ne zaman bitecek").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Yağmur ne zaman yağacak?").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Yağmur ve kar var mı").topic, .rain)
        XCTAssertEqual(parser.parse("Dolu ya da kar yağacak mı").topic, .rain)
        XCTAssertEqual(parser.parse("Yağmur var mı?").topic, .rain)
        XCTAssertEqual(parser.parse("Kar yağarsa ne giymeliyim").topic, .clothing)
    }

    func testWordsThatOnlyStartLikeSnowAreNot() {
        for question in ["Karar verdim hava nasıl", "Kara yolu hava nasıl", "Karışık hava mı"] {
            XCTAssertNotEqual(parser.parse(question).topic, .snow, question)
        }
        let karaman = parser.parse("Karaman'da hava nasıl")
        XCTAssertEqual(karaman.province?.name, "Karaman")
        XCTAssertNotEqual(karaman.topic, .snow)
    }

    func testSunnyQuestions() {
        for question in ["İstanbul'da ne zaman güneşli günler olacak?", "Hava ne zaman açılacak?",
                         "Bu hafta güneş görünecek mi?", "Hafta sonu hava güneşli mi?", "Yağmursuz günler ne zaman?",
                         "Ne zaman hava güzel olacak", "Güneş ne zaman açacak", "Havalar ne zaman düzelecek"] {
            XCTAssertEqual(parser.parse(question).topic, .sunny, question)
        }
        XCTAssertEqual(parser.parse("İstanbul'da ne zaman güneşli günler olacak?").province?.name, "İstanbul")
    }

    func testSunAndRainEndingAreNotSunny() {
        XCTAssertEqual(parser.parse("Güneş ne zaman batacak?").topic, .sun)
        XCTAssertEqual(parser.parse("Güneş ne zaman doğacak").topic, .sun)
        XCTAssertEqual(parser.parse("Gün batımı kaçta").topic, .sun)
        XCTAssertEqual(parser.parse("Yağmur ne zaman duracak, hava ne zaman açılır").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Güneşli bir günde ne giymeliyim").topic, .clothing)
        XCTAssertEqual(parser.parse("Güneş kremi sürmeli miyim").topic, .uv)
    }

    func testOnlyAnUndatedQuestionLooksAhead() {
        var conversation = ConversationManager()
        XCTAssertTrue(conversation.interpret("Kar ne zaman yağacak?", now: now).looksAhead)
        conversation = ConversationManager()
        XCTAssertFalse(conversation.interpret("Yarın kar yağacak mı?", now: now).looksAhead)
        conversation = ConversationManager()
        XCTAssertFalse(conversation.interpret("Akşam kar var mı?", now: now).looksAhead)
        // "Yarın hava nasıl?" and then "Kar var mı?": still about tomorrow.
        conversation = ConversationManager()
        _ = conversation.interpret("Yarın hava nasıl?", now: now)
        let followUp = conversation.interpret("Kar var mı?", now: now)
        XCTAssertEqual(followUp.topic, .snow)
        XCTAssertFalse(followUp.looksAhead)
    }

    // MARK: - Snow outlook

    func testSnowThatIsNotFallingNowButComesInTheRegularForecast() {
        // The owner's case: it rains now, "Kar ne zaman yağacak?".
        var days = dryDays
        days[3] = (.snow, 70)
        let answer = text("Kar ne zaman yağacak?", snapshot(current: .rain, days: days))
        XCTAssertTrue(answer.contains("Şu an yağmur var, kar değil."), answer)
        XCTAssertTrue(answer.contains("İlk kar ihtimali Salı günü görünüyor; yağış ihtimali yüzde 70."), answer)
        XCTAssertFalse(answer.contains("sürüp sürmeyeceği kesin değil"), answer)
    }

    func testSnowTomorrowIsSaidAsTomorrow() {
        var days = dryDays
        days[1] = (.snow, 60)
        XCTAssertTrue(text("Kar var mı?", snapshot(days: days)).contains("İlk kar ihtimali yarın görünüyor"))
    }

    func testSnowFallingNowOrLaterTodayAnswersAtOnce() {
        let falling = text("Kar var mı?", snapshot(current: .snow, days: dryDays))
        XCTAssertEqual(falling, "Şu an kar yağıyor.")

        let later = snapshot(days: dryDays) { i, time in
            let snowy = (15...17).contains(i)
            return HourlyForecast(time: time, temperature: -1, condition: snowy ? .snow : .cloudy,
                                  precipitationProbability: snowy ? 80 : 5, precipitationMm: snowy ? 1 : 0)
        }
        let answer = text("Kar ne zaman yağacak?", later)
        XCTAssertTrue(answer.contains("Bugün saat 15.00 civarında kar bekleniyor."), answer)
    }

    func testNoSnowIsSaidWithTheDaysLookedAt() {
        let answer = text("Kar ne zaman yağacak?", snapshot(days: dryDays))
        XCTAssertTrue(answer.contains("Önümüzdeki 9 günde kar görünmüyor."), answer)
        XCTAssertTrue(answer.contains("Daha uzak günler için şu an tahminim yok."), answer)
        XCTAssertNil(briefing("Kar ne zaman yağacak?", snapshot(days: dryDays)).action, "no report, no button")
    }

    func testSleetIsNotCalledSnow() {
        var days = dryDays
        days[2] = (.sleet, 65)
        let answer = text("Kar ne zaman yağacak?", snapshot(days: days))
        XCTAssertTrue(answer.contains("Karla karışık yağmur ihtimali Pazartesi günü"), answer)
        XCTAssertFalse(answer.contains("İlk kar ihtimali"), answer)
    }

    func testADoubtfulSnowDayIsNotCountedAsSnow() {
        var days = dryDays
        days[2] = (.snow, 10)
        XCTAssertFalse(text("Kar ne zaman yağacak?", snapshot(days: days)).contains("İlk kar ihtimali"))
    }

    func testSnowInTheLongRangeReportOpensItsScreen() {
        let longRange = (1...15).map { longRangeDay($0, rain: 30, snow: $0 >= 12 ? 45 : 0) }
        let answer = briefing("Kar ne zaman yağacak?", snapshot(days: dryDays), longRange: longRange)
        let joined = answer.sentences.joined(separator: " ")
        XCTAssertTrue(joined.contains("Uzun vadeli tahminde ilk kar ihtimali 26 Kasım Perşembe civarında görünüyor, yüzde 45 kadar."), joined)
        XCTAssertTrue(joined.contains("O kadar uzak günler daha belirsiz."), joined)
        XCTAssertEqual(answer.sentences.last, WeatherOutlookEngine.detailSentence)
        XCTAssertEqual(answer.action, .openLongRange(nil))
    }

    func testTheButtonOpensTheNamedPlace() throws {
        var conversation = ConversationManager()
        let query = conversation.interpret("Kars'ta kar ne zaman yağacak?", now: now)
        let kars = try XCTUnwrap(query.province)
        let longRange = (1...15).map { longRangeDay($0, rain: 30, snow: 0) }
        let answer = WeatherAnswerEngine().answer(query, snapshot: snapshot(days: dryDays), now: now, longRange: longRange)
        XCTAssertEqual(answer.action, .openLongRange(kars.place))
    }

    func testNoSnowInformationInTheReportIsNotNoSnow() {
        let longRange = (1...15).map { longRangeDay($0, rain: 30, snow: nil) }
        let answer = text("Kar ne zaman yağacak?", snapshot(days: dryDays), longRange: longRange)
        XCTAssertTrue(answer.contains("Uzun vadeli tahminde kar bilgisi yok."), answer)
        XCTAssertFalse(answer.contains("O kadar uzak günler daha belirsiz."), answer)
    }

    func testPartialLongRangeDaysAreNotUsed() {
        var longRange = (1...15).map { longRangeDay($0, rain: 30, snow: 0) }
        longRange.append(OutlookDay(date: calendar.date(byAdding: .day, value: 16, to: calendar.startOfDay(for: now))!,
                                    isPartial: true, rainChance: 30, snowChance: 90))
        XCTAssertFalse(text("Kar ne zaman yağacak?", snapshot(days: dryDays), longRange: longRange).contains("ilk kar ihtimali"))
    }

    // MARK: - Sunny outlook

    func testSunnyDaysAreFoundInTheRegularForecast() {
        var days = dryDays
        days[0] = (.rain, 80)
        days[1] = (.rain, 70)
        days[2] = (.rain, 60)
        days[3] = (.partlyCloudy, 10)
        days[4] = (.clear, 5)
        let answer = text("İstanbul'da ne zaman güneşli günler olacak?", snapshot(current: .rain, days: days))
        XCTAssertTrue(answer.contains("Şu an yağmur var."), answer)
        XCTAssertTrue(answer.contains("Salı günü hava"), answer)
        XCTAssertTrue(answer.contains("güneşli ya da parçalı bulutlu 2 gün var"), answer)
        XCTAssertFalse(answer.contains("sürüp sürmeyeceği kesin değil"), answer)
    }

    func testARainyDayIsNotSunnyEvenIfItsSkyIsClearInTheSummary() {
        var days = dryDays
        days = days.map { (.cloudy, $0.1) }
        days[2] = (.clear, 80)
        XCTAssertFalse(text("Ne zaman güneşli günler olacak?", snapshot(days: days)).contains("Pazartesi günü hava"))
    }

    func testSunnyFromTheLongRangeSaysOnlyThatItIsDry() {
        let days = Array(repeating: (WeatherCondition.rain, Optional(80)), count: 10)
        let longRange = (1...15).map { longRangeDay($0, rain: $0 >= 11 ? 10 : 70) }
        let answer = briefing("Ne zaman güneşli günler olacak?", snapshot(days: days), longRange: longRange)
        let joined = answer.sentences.joined(separator: " ")
        XCTAssertTrue(joined.contains("Yağış ihtimalinin düşük olduğu ilk gün 25 Kasım Çarşamba civarında."), joined)
        XCTAssertTrue(joined.contains("Güneş mi bulut mu olacağı o kadar uzak günler için kesin değil."), joined)
        XCTAssertFalse(joined.contains("güneşli"), "a dry day is not called sunny: " + joined)
        XCTAssertEqual(answer.action, .openLongRange(nil))
    }

    func testNoSunnyDayIsSaidHonestly() {
        let days = Array(repeating: (WeatherCondition.rain, Optional(80)), count: 10)
        let answer = text("Ne zaman güneşli günler olacak?", snapshot(days: days))
        XCTAssertTrue(answer.contains("Önümüzdeki 9 günde belirgin bir güneşli gün görünmüyor."), answer)
        XCTAssertTrue(answer.contains("Daha uzak günler için şu an tahminim yok."), answer)
    }

    // MARK: - Rain outlook

    func testWhenWillItRainLooksAheadWhenTodayIsDry() {
        var days = dryDays
        days[2] = (.rain, 70)
        let answer = text("Yağmur ne zaman yağacak?", snapshot(days: days))
        XCTAssertTrue(answer.contains("Bugün yağış beklenmiyor. Bir sonraki yağmur ihtimali Pazartesi günü görünüyor; yağış ihtimali yüzde 70."), answer)
    }

    func testWhenWillItRainKeepsItsAnswerWhileItIsRaining() {
        let rainy = MockWeatherData.snapshot(.rainyAfternoon, now: TestClock.date(hour: 15))
        var conversation = ConversationManager()
        let query = conversation.interpret("Yağmur ne zaman yağacak?", now: TestClock.date(hour: 15))
        let engine = WeatherAnswerEngine()
        XCTAssertFalse(engine.needsLongRange(for: query, snapshot: rainy, now: TestClock.date(hour: 15)))
        XCTAssertNil(engine.answer(query, snapshot: rainy, now: TestClock.date(hour: 15)).action)
    }

    // MARK: - A named day

    func testASnowQuestionWithADayAnswersForThatDay() {
        let tomorrowSnow = snapshot(days: dryDays) { i, time in
            let snowy = (30...33).contains(i)   // tomorrow 06:00-09:00
            return HourlyForecast(time: time, temperature: -2, condition: snowy ? .snow : .cloudy,
                                  precipitationProbability: snowy ? 85 : 5, precipitationMm: snowy ? 1 : 0)
        }
        let yes = text("Yarın kar yağacak mı?", tomorrowSnow)
        XCTAssertTrue(yes.contains("06.00"), yes)
        XCTAssertFalse(yes.contains("kar beklenmiyor"), yes)

        let no = text("Yarın kar yağacak mı?", snapshot(days: dryDays))
        XCTAssertTrue(no.contains("kar beklenmiyor"), no)
        XCTAssertNil(briefing("Yarın kar yağacak mı?", snapshot(days: dryDays)).action)
    }

    func testADayForecastThatSaysSnowIsNotAnsweredNoSnow() {
        var days = dryDays
        days[1] = (.snow, 70)
        let answer = text("Yarın kar yağacak mı?", snapshot(days: days))
        XCTAssertTrue(answer.contains("kar ihtimali var. Yağış ihtimali yüzde 70."), answer)
    }

    func testASunnyQuestionWithADayGivesThatDaysWeather() {
        let answer = text("Yarın hava güneşli mi?", snapshot(days: dryDays))
        XCTAssertFalse(answer.contains("Daha uzak günler"), answer)
        XCTAssertFalse(answer.isEmpty)
    }

    // MARK: - Found in review

    /// Rain 18.00–19.00 and snow from 20.00 (hour indices are hours of today).
    private func rainThenSnow(current: WeatherCondition = .cloudy, rain: ClosedRange<Int>, snow: ClosedRange<Int>)
        -> WeatherSnapshot {
        snapshot(current: current, days: dryDays) { i, time in
            let condition: WeatherCondition = rain.contains(i) ? .rain : (snow.contains(i) ? .snow : .cloudy)
            return HourlyForecast(time: time, temperature: 0, condition: condition,
                                  precipitationProbability: condition == .cloudy ? 5 : 80,
                                  precipitationMm: condition == .cloudy ? 0 : 1)
        }
    }

    func testSnowAfterRainIsNotAnsweredNoSnow() {
        for question in ["Bu akşam kar var mı?", "Bugün kar yağacak mı?", "Kar ne zaman yağacak?"] {
            for snapshot in [rainThenSnow(rain: 18...19, snow: 21...22),   // a dry hour in between
                             rainThenSnow(rain: 17...19, snow: 20...21)] { // one wet period, mostly rain
                let answer = text(question, snapshot)
                XCTAssertFalse(answer.contains("kar beklenmiyor"), question + ": " + answer)
                XCTAssertTrue(answer.contains("kar bekleniyor"), question + ": " + answer)
            }
        }
    }

    func testRainTurningToSnowSaysWhenTheSnowStarts() {
        let turning = rainThenSnow(current: .rain, rain: 9...10, snow: 11...15)
        for question in ["Kar ne zaman yağacak?", "Bugün kar yağacak mı?"] {
            let answer = text(question, turning)
            XCTAssertTrue(answer.contains("saat 11.00 civarında kar bekleniyor"), question + ": " + answer)
        }
    }

    func testSnowThatAlreadyFellIsNotStillExpected() {
        var days = dryDays
        days[0] = (.snow, 80)
        let answer = text("Bugün kar yağacak mı?", snapshot(days: days))
        XCTAssertTrue(answer.contains("kar beklenmiyor"), answer)
    }

    func testSunThatComesOutLaterTodayIsSaid() {
        var days = dryDays
        days[1] = (.rain, 80)
        let clearing = snapshot(current: .rain, days: days) { i, time in
            let condition: WeatherCondition = i < 12 ? .rain : .clear
            return HourlyForecast(time: time, temperature: 10, condition: condition,
                                  precipitationProbability: i < 12 ? 80 : 5, precipitationMm: i < 12 ? 1 : 0)
        }
        let answer = text("Güneş ne zaman açacak?", clearing)
        XCTAssertTrue(answer.contains("Bugün saat 12.00 civarında hava açılacak gibi görünüyor."), answer)
    }

    func testDryButCloudyDaysComeBeforeTheLongRange() {
        let longRange = (1...15).map { longRangeDay($0, rain: 10) }
        let answer = text("Ne zaman güneşli günler olacak?", snapshot(days: dryDays), longRange: longRange)
        XCTAssertTrue(answer.contains("yağışsız ama"), answer)
        XCTAssertFalse(answer.contains("Yağış ihtimalinin düşük olduğu ilk gün"), answer)
    }

    func testSnowTheReportShowsInTheFirstDaysIsNotLeftOut() {
        let longRange = (1...15).map { longRangeDay($0, rain: 30, snow: $0 == 5 ? 60 : 0) }
        let answer = text("Kar ne zaman yağacak?", snapshot(days: dryDays), longRange: longRange)
        XCTAssertTrue(answer.contains("yüzde 60 kar ihtimali var; günlük tahmin henüz kar göstermiyor."), answer)
        XCTAssertFalse(answer.contains("kar görünmüyor"), answer)
    }

    func testDaysWithoutSnowInformationAreNotCalledSnowless() {
        let longRange = (1...15).map { longRangeDay($0, rain: 30, snow: $0 <= 11 ? 0 : nil) }
        let answer = text("Kar ne zaman yağacak?", snapshot(days: dryDays), longRange: longRange)
        XCTAssertTrue(answer.contains("Önümüzdeki 11 günde kar görünmüyor."), answer)
        XCTAssertTrue(answer.contains("Daha uzak günler için kar bilgisi yok."), answer)
    }

    func testAskingWhenIsNotAskingAboutTheDayBefore() {
        var conversation = ConversationManager()
        _ = conversation.interpret("Yarın hava nasıl?", now: now)
        let query = conversation.interpret("Kar ne zaman yağacak?", now: now)
        XCTAssertEqual(query.date, .today)
        XCTAssertTrue(query.looksAhead)
    }

    func testOtherTopicsAreNotTakenForSunOrCloth() {
        let expected: [(String, WeatherTopic)] = [
            ("Açık hava konserine gideceğim, yağmur yağacak mı?", .rain),
            ("Açık havada yürüyüş yapabilir miyim?", .goingOut),
            ("Hava güzelse dışarı çıkabilir miyim?", .goingOut),
            ("Güneş ne zaman çıkacak?", .sunny), ("Güneş ne zaman çıkar", .sunny),
            ("Güzel günler ne zaman gelecek", .sunny),
            ("Karlar ne zaman yağacak?", .snow), ("Karlar yağacak mı?", .snow),
            ("Teşekkürler, güzel günler", .thanks),
        ]
        for (question, topic) in expected {
            XCTAssertEqual(parser.parse(question).topic, topic, question)
        }
    }

    // MARK: - Which questions fetch the long-range report

    func testOnlyTheOutlookQuestionsNeedTheLongRangeReport() {
        let engine = WeatherAnswerEngine()
        let dry = snapshot(days: dryDays)
        func needs(_ question: String) -> Bool {
            var conversation = ConversationManager()
            let query = conversation.interpret(question, now: now)
            return engine.needsLongRange(for: query, snapshot: dry, now: now)
        }
        XCTAssertTrue(needs("Kar ne zaman yağacak?"))
        XCTAssertTrue(needs("Ne zaman güneşli günler olacak?"))
        XCTAssertTrue(needs("Yağmur ne zaman yağacak?"))   // dry today, so it looks ahead
        XCTAssertFalse(needs("Yarın kar yağacak mı?"))
        XCTAssertFalse(needs("Yarın hava güneşli mi?"))
        XCTAssertFalse(needs("Hava nasıl?"))
        XCTAssertFalse(needs("Yağmur var mı?"))
    }

    func testTheDemoLongRangeReportFeedsTheOutlook() async throws {
        let now = self.now
        let analysis = try await LongRangeForecastService.demo(now: { now }, snowy: true)
            .analysis(for: MockWeatherData.istanbul)
        let days = analysis.outlookDays
        XCTAssertEqual(days.count, analysis.days.count)
        XCTAssertEqual(days.map(\.date), analysis.days.map(\.date))

        let answer = briefing("Kar ne zaman yağacak?", MockWeatherData.snapshot(.sunny, now: now), longRange: days)
        XCTAssertEqual(answer.action, .openLongRange(nil))
        XCTAssertEqual(answer.sentences.last, WeatherOutlookEngine.detailSentence)
    }
}
