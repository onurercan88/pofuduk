import XCTest
@testable import PofudukCore

final class QueryRecognitionTests: XCTestCase {
    let parser = WeatherQueryParser()

    func testQuestionsAboutOtherThingsAreNotUnderstoodNotAnsweredWithTheWeather() {
        for text in ["Futbol maçı kaç kaç bitti?", "Bugün borsa nasıl?", "Yarın ne yapsam?", "Bana bir fıkra anlat",
                     "asdf", "Yarın futbol maçı var mı?", "Sistem nasıl çalışıyor?", "Havale yaptım mı?"] {
            XCTAssertEqual(parser.parse(text).topic, .unknown, text)
        }
        XCTAssertEqual(parser.parse("").topic, .unknown)
    }

    func testWeatherQuestionsAndBareFollowUpsAreStillUnderstood() {
        for text in ["Hava nasıl?", "Yarın hava nasıl?", "Yarın?", "Peki akşam?", "Ankara?", "Cumartesi?", "Bu akşam ne olacak?",
                     "Saat 17.00'de?", "Yarın Bursa'da?", "Havalar ne zaman düzelecek?"] {
            XCTAssertNotEqual(parser.parse(text).topic, .unknown, text)
        }
        XCTAssertEqual(parser.parse("Yarın hava nasıl?"), WeatherIntent(topic: .overview, date: .tomorrow))
    }

    func testBareQuestionHasNoTopicOfItsOwn() {
        XCTAssertFalse(parser.parse("Peki akşam?").hasTopic)
        XCTAssertFalse(parser.parse("Peki Ankara?").hasTopic)
        XCTAssertTrue(parser.parse("Peki yağmur var mı?").hasTopic)
        XCTAssertTrue(parser.parse("Peki hava nasıl?").hasTopic, "asking for the weather in general is a topic")
    }

    func testGreetingAndThanks() {
        XCTAssertEqual(parser.parse("Merhaba").topic, .greeting)
        XCTAssertEqual(parser.parse("Günaydın!").topic, .greeting)
        XCTAssertEqual(parser.parse("Teşekkürler").topic, .thanks)
        XCTAssertEqual(parser.parse("Çok sağ ol").topic, .thanks)
        // A greeting in front of a real question does not turn it into small talk.
        let both = parser.parse("Merhaba, yarın hava nasıl?")
        XCTAssertEqual(both.topic, .overview)
        XCTAssertEqual(both.date, .tomorrow)
    }

    func testNewTopics() {
        XCTAssertEqual(parser.parse("Hava kaç gibi hissettirecek?").topic, .feelsLike)
        XCTAssertEqual(parser.parse("Hissedilen sıcaklık kaç?").topic, .feelsLike)
        XCTAssertEqual(parser.parse("Nem kaç?").topic, .humidity)
        XCTAssertEqual(parser.parse("Bugün nemli mi?").topic, .humidity)
        XCTAssertEqual(parser.parse("Gün batımı kaçta?").topic, .sun)
        XCTAssertEqual(parser.parse("Güneş ne zaman doğacak?").topic, .sun)
        XCTAssertEqual(parser.parse("Hava kaçta kararır?").topic, .sun)
        XCTAssertEqual(parser.parse("Güneş kremi sürmeli miyim?").topic, .uv, "sunscreen is not the sun")
        XCTAssertEqual(parser.parse("Sis var mı?").topic, .fog)
        XCTAssertEqual(parser.parse("Yarın sabah sisli mi olacak?").topic, .fog)
        XCTAssertEqual(parser.parse("Yarın sabah sisli mi olacak?").dayPart, .morning)
    }

    func testMorePhrasingsForTheExistingTopics() {
        XCTAssertEqual(parser.parse("Yağmur ne zaman duracak?").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Yağmur ne zaman dinecek?").topic, .rainTiming)
        XCTAssertEqual(parser.parse("Gök gürültüsü olacak mı?").topic, .thunder)
        XCTAssertEqual(parser.parse("Dolu yağacak mı?").topic, .hail)
        XCTAssertEqual(parser.parse("Çamaşır asılır mı?").topic, .rain)
        XCTAssertEqual(parser.parse("Arabamı yıkatsam mı?").topic, .rain)
        XCTAssertEqual(parser.parse("Koşuya çıkabilir miyim?").topic, .goingOut)
        XCTAssertEqual(parser.parse("Yarın bisiklete binebilir miyim?").topic, .goingOut)
        XCTAssertEqual(parser.parse("Pikniğe gidebilir miyiz?").topic, .goingOut)
        XCTAssertEqual(parser.parse("Mangal yapsak olur mu?").topic, .goingOut)
        XCTAssertEqual(parser.parse("Üşür müyüm?").topic, .clothing)
        XCTAssertEqual(parser.parse("Bu hafta hava nasıl?").topic, .longRange)
        XCTAssertEqual(parser.parse("Basınç nasıl?").topic, .longRange)
        // The week words are the last resort: the topic of the question wins, and the weekend stays the weekend.
        XCTAssertEqual(parser.parse("Bu hafta yağmur var mı?").topic, .rain)
        let weekend = parser.parse("Bu hafta sonu hava nasıl?")
        XCTAssertEqual(weekend.topic, .overview)
        XCTAssertEqual(weekend.date, .weekend)
        // "koşullar" (conditions) is not a run.
        XCTAssertEqual(parser.parse("Hava koşulları nasıl?").topic, .overview)
    }
}

final class ConversationContextTests: XCTestCase {
    let now = TestClock.date(hour: 9)

    func testFollowUpKeepsTheTopicAsWellAsTheDay() {
        var m = ConversationManager()
        _ = m.interpret("Yarın yağmur var mı?", now: now)
        let q = m.interpret("Peki akşam?", now: now)
        XCTAssertEqual(q.topic, .rain)
        XCTAssertEqual(q.date, .tomorrow)
        XCTAssertEqual(q.dayPart, .evening)
    }

    func testBareQuestionWithoutContextIsAnOverview() {
        var m = ConversationManager()
        XCTAssertEqual(m.interpret("Peki akşam?", now: now).topic, .overview)
    }

    func testNewTopicOrNewDayReplacesTheContext() {
        var m = ConversationManager()
        _ = m.interpret("Yarın yağmur var mı?", now: now)
        XCTAssertEqual(m.interpret("Peki rüzgar?", now: now).topic, .wind)
        XCTAssertEqual(m.interpret("Cumartesi hava nasıl?", now: now).topic, .overview)
    }

    func testNotUnderstoodAndSmallTalkKeepTheConversation() {
        var m = ConversationManager()
        _ = m.interpret("Yarın yağmur var mı?", now: now)
        XCTAssertEqual(m.interpret("Futbol maçı kaç kaç bitti?", now: now).topic, .unknown)
        XCTAssertEqual(m.interpret("Teşekkürler", now: now).topic, .thanks)
        let q = m.interpret("Peki akşam?", now: now)
        XCTAssertEqual(q.topic, .rain)
        XCTAssertEqual(q.date, .tomorrow)
    }
}

final class WiderAnswersTests: XCTestCase {
    let now = TestClock.date(hour: 9)
    let answers = WeatherAnswerEngine()

    private func snapshot(_ scenario: MockWeatherData.Scenario = .sunny) -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(scenario, now: now)
        s.source = .openMeteo
        return s
    }

    private func ask(_ text: String, _ snapshot: WeatherSnapshot) -> [String] {
        var m = ConversationManager()
        return answers.answer(m.interpret(text, now: now), snapshot: snapshot, now: now).sentences
    }

    func testNotUnderstoodSaysSoAndNeverGivesAWeatherOverview() {
        let reply = answers.answer(ResolvedQuery(topic: .unknown, date: .today, dayPart: nil, province: nil),
                                   snapshot: snapshot(), now: now)
        XCTAssertTrue(reply.fullText.contains("anlayamadım"), reply.fullText)
        XCTAssertTrue(reply.fullText.contains("hava durumuyla ilgili"), reply.fullText)
        XCTAssertFalse(reply.fullText.contains("derece"), "no guessed overview")
        XCTAssertEqual(reply.restingMood, .thinking)
        let direct = ask("Futbol maçı kaç kaç bitti?", snapshot())
        XCTAssertEqual(direct, reply.sentences)
    }

    func testSmallTalkNeedsNoForecast() {
        let thanks = answers.smallTalk(for: ResolvedQuery(topic: .thanks, date: .today, dayPart: nil, province: nil))
        XCTAssertEqual(thanks?.sentences.first, "Rica ederim!")
        XCTAssertEqual(answers.smallTalk(for: ResolvedQuery(topic: .greeting, date: .today, dayPart: nil, province: nil))?.sentences.first,
                       "Merhaba! Ben Pofuduk.")
        XCTAssertNotNil(answers.smallTalk(for: ResolvedQuery(topic: .unknown, date: .today, dayPart: nil, province: nil)))
        XCTAssertNil(answers.smallTalk(for: ResolvedQuery(topic: .rain, date: .today, dayPart: nil, province: nil)),
                     "a weather question is for the forecast")
    }

    func testFeelsLike() {
        let nowText = ask("Hava kaç gibi hissettirecek?", snapshot(.stormy)).joined(separator: " ")
        XCTAssertTrue(nowText.contains("şu an hava"), nowText)
        XCTAssertTrue(nowText.contains("gibi hissediliyor"), nowText)
        XCTAssertTrue(ask("Hava kaç gibi hissettirecek?", snapshot(.sunny)).joined().contains("buna yakın"))
        let tomorrow = ask("Yarın hissedilen sıcaklık kaç?", snapshot(.stormy)).joined(separator: " ")
        XCTAssertTrue(tomorrow.hasPrefix("Yarın İstanbul'da hissedilen sıcaklık"), tomorrow)
        XCTAssertTrue(tomorrow.contains("arasında"), tomorrow)
    }

    func testHumidityIsOnlyKnownForNow() {
        let nowText = ask("Nem kaç?", snapshot()).joined(separator: " ")
        XCTAssertTrue(nowText.contains("nem yüzde 45"), nowText)
        let tomorrow = ask("Yarın nem kaç olacak?", snapshot()).joined(separator: " ")
        XCTAssertTrue(tomorrow.contains("bilgiye ait tahmin verisi yok"), tomorrow)
        var humid = snapshot()
        humid.current.humidity = 88
        XCTAssertTrue(ask("Nem kaç?", humid).joined().contains("bunaltıcı"))
        humid.current.humidity = 0   // a provider that gave none
        XCTAssertTrue(ask("Nem kaç?", humid).joined().contains("tahmin verisi yok"))
    }

    func testSunriseAndSunset() {
        XCTAssertEqual(ask("Yarın gün batımı kaçta?", snapshot()),
                       ["Yarın İstanbul'da gün doğumu saat 07.00, gün batımı saat 17.30."])
        var onlySunset = snapshot()
        onlySunset.daily[0].sunrise = nil
        XCTAssertEqual(ask("Bugün güneş ne zaman batacak?", onlySunset), ["Bugün İstanbul'da gün batımı saat 17.30."])
        var none = snapshot()
        none.daily[1].sunrise = nil
        none.daily[1].sunset = nil
        XCTAssertTrue(ask("Yarın gün batımı kaçta?", none).joined().contains("tahmin verisi yok"))
    }

    func testFog() {
        var foggy = snapshot()
        for index in 30...32 { foggy.hourly[index].condition = .fog }   // tomorrow 06.00-08.00
        XCTAssertEqual(ask("Yarın sis var mı?", foggy), ["Yarın saat 06.00 ile 08.00 arasında sis bekleniyor."])
        XCTAssertEqual(ask("Yarın sis var mı?", snapshot()), ["Yarın sis beklenmiyor."])
        var single = snapshot()
        single.hourly[30].condition = .fog
        XCTAssertEqual(ask("Yarın sis var mı?", single), ["Yarın saat 06.00 civarında sis bekleniyor."])
        // No hourly data that far ahead: the day's summary decides, and without it nothing is claimed.
        XCTAssertTrue(ask("Sis var mı?", snapshot()).joined().contains("sis beklenmiyor"))
        var far = snapshot()
        far.hourly = Array(far.hourly.prefix(24))
        XCTAssertTrue(ask("Yarın sis var mı?", far).joined().contains("tahmin verisi yok"))
        far.daily[1].condition = .fog
        XCTAssertEqual(ask("Yarın sis var mı?", far), ["Yarın sisli bir hava bekleniyor."])
    }

    func testRainEndQuestionIsAnsweredFromTheSameData() {
        var raining = snapshot()
        raining.current.condition = .rain
        for index in 9...11 {
            raining.hourly[index].condition = .rain
            raining.hourly[index].precipitationProbability = 80
            raining.hourly[index].precipitationMm = 1
        }
        let text = ask("Yağmur ne zaman duracak?", raining).joined(separator: " ")
        XCTAssertTrue(text.contains("Şu an yağmur var ve yaklaşık 3 saat daha sürebilir."), text)
    }
}

final class QuestionSuggestionTests: XCTestCase {
    let engine = QuestionSuggestionEngine()
    let parser = WeatherQueryParser()
    let tz = TestClock.istanbul

    func testWithoutAForecastTheTimeOfDayDecides() {
        let morning = engine.suggestions(now: TestClock.date(hour: 9), timeZone: tz, snapshot: nil)
        XCTAssertEqual(morning.first, "Bugün ne giysem?")
        XCTAssertEqual(morning.last, QuestionSuggestionEngine.longRangeQuestion)
        XCTAssertEqual(morning.count, 5)
        XCTAssertEqual(Set(morning).count, morning.count)
        let night = engine.suggestions(now: TestClock.date(hour: 21), timeZone: tz, snapshot: nil)
        XCTAssertEqual(night.first, "Yarın hava nasıl?")
        XCTAssertFalse(night.contains("Bugün ne giysem?"), "tomorrow's clothes in the evening")
    }

    func testRainRightNowAsksWhenItStops() {
        var s = MockWeatherData.snapshot(.sunny, now: TestClock.date(hour: 10))
        s.current.condition = .rain
        let list = engine.suggestions(now: TestClock.date(hour: 10), timeZone: tz, snapshot: s)
        XCTAssertEqual(list.first, "Yağmur ne zaman duracak?")
    }

    func testRainLaterTodayAsksWhenItStarts() {
        let now = TestClock.date(hour: 9)
        let list = engine.suggestions(now: now, timeZone: tz, snapshot: MockWeatherData.snapshot(.rainyAfternoon, now: now))
        XCTAssertEqual(Array(list.prefix(2)), ["Yağmur saat kaçta başlayacak?", "Şemsiye gerekir mi?"])
    }

    func testStrongWindAndWeekend() {
        let thursday = TestClock.date(hour: 10, day: 12)
        let windy = MockWeatherData.snapshot(.stormy, now: thursday)
        let list = engine.suggestions(now: thursday, timeZone: tz, snapshot: windy, limit: 8)
        XCTAssertTrue(list.contains("Rüzgâr çok mu esecek?"), "\(list)")
        XCTAssertTrue(list.contains("Hafta sonu hava nasıl?"), "\(list)")
        let saturday = engine.suggestions(now: TestClock.date(hour: 10), timeZone: tz, snapshot: nil, limit: 8)
        XCTAssertFalse(saturday.contains("Hafta sonu hava nasıl?"))
    }

    func testTheQuestionJustAskedIsNotSuggestedAgain() {
        let now = TestClock.date(hour: 9)
        XCTAssertTrue(engine.suggestions(now: now, timeZone: tz, snapshot: nil).contains("Şemsiye gerekir mi?"))
        XCTAssertFalse(engine.suggestions(now: now, timeZone: tz, snapshot: nil, lastTopic: .umbrella).contains("Şemsiye gerekir mi?"))
        let afterReport = engine.suggestions(now: now, timeZone: tz, snapshot: nil, lastTopic: .longRange)
        XCTAssertFalse(afterReport.contains(QuestionSuggestionEngine.longRangeQuestion))
        XCTAssertFalse(afterReport.isEmpty)
        XCTAssertEqual(engine.suggestions(now: now, timeZone: tz, snapshot: nil, limit: 3).count, 3)
    }

    /// A chip that the parser does not understand would answer "anlayamadım" to a tap.
    func testEverySuggestionIsUnderstood() {
        for scenario in MockWeatherData.Scenario.allCases {
            for day in [12, 14] {
                for hour in 0..<24 {
                    let now = TestClock.date(hour: hour, day: day)
                    var s = MockWeatherData.snapshot(scenario, now: now)
                    if hour % 5 == 0 { s.current.condition = .fog }
                    if hour % 7 == 0 { s.current.condition = .rain }
                    for text in engine.suggestions(now: now, timeZone: tz, snapshot: s, limit: 12) {
                        XCTAssertNotEqual(parser.parse(text).topic, .unknown, "\(text) (\(scenario), \(hour))")
                    }
                }
            }
        }
    }
}
