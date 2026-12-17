import XCTest
@testable import PofudukCore

final class UmbrellaAdvisorTests: XCTestCase {
    /// A day with the given wet hours (probability by hour); every other hour is dry.
    private func snapshot(_ wet: [Int: Int], now hour: Int, minute: Int = 20, current: WeatherCondition = .partlyCloudy,
                          condition: WeatherCondition = .rain, count: Int = 24) -> (WeatherSnapshot, Date) {
        let now = TestClock.date(hour: hour, minute: minute)
        let hourly = TestClock.hours(count) { i, time in
            let probability = wet[i] ?? 0
            return HourlyForecast(time: time, temperature: 15, feelsLike: 15,
                                  condition: wet[i] != nil && probability >= 60 ? condition : .partlyCloudy,
                                  precipitationProbability: probability, precipitationMm: wet[i] != nil ? 1 : 0,
                                  windSpeedKmh: 5, windGustKmh: 8, uvIndex: 1)
        }
        let weather = CurrentWeather(time: now, temperature: 15, feelsLike: 15, condition: current, humidity: 70,
                                     windSpeedKmh: 5)
        return (TestClock.snapshot(hourly: hourly, current: weather, now: now), now)
    }

    private func words(_ wet: [Int: Int], now hour: Int, current: WeatherCondition = .partlyCloudy,
                       condition: WeatherCondition = .rain, count: Int = 24,
                       phrasing: UmbrellaAdvice.Phrasing = .standalone) -> [String] {
        let (s, now) = snapshot(wet, now: hour, current: current, condition: condition, count: count)
        return WeatherSummaryEngine().analyze(s, now: now).umbrella
            .sentences(timeZone: TestClock.istanbul, phrasing: phrasing)
    }

    func testNoRainMeansNoWordAboutAnUmbrella() {
        XCTAssertEqual(words([:], now: 8), [])
        // Below the "possible" threshold.
        XCTAssertEqual(words([15: 25], now: 8), [])
    }

    func testRainThatHasPassedIsNotMentioned() {
        XCTAssertEqual(words([8: 80], now: 10), [])
    }

    func testOneLikelyWindowNamesItsHoursAndTheDryRest() {
        XCTAssertEqual(words([8: 80], now: 7),
                       ["Saat 08.00 ile 09.00 arasında şemsiye lazım olacak gibi görünüyor.",
                        "Diğer saatlerde yağış beklenmiyor."])
    }

    func testLowChanceIsSaidAsDoubtful() {
        XCTAssertEqual(words([14: 30], now: 8),
                       ["Saat 14.00 ile 15.00 arasında şemsiye lazım olabilir; ihtimal yüzde 30, kesin değil.",
                        "Diğer saatlerde yağış beklenmiyor."])
        XCTAssertTrue(words([14: 30, 15: 50], now: 8)[0].contains("en fazla yüzde 50"))
    }

    func testTwoWindows() {
        XCTAssertEqual(words([8: 80, 17: 70, 18: 70], now: 7).first,
                       "Saat 08.00 ile 09.00 ve saat 17.00 ile 19.00 arasında şemsiye lazım olacak gibi görünüyor.")
    }

    func testManyWindowsAreCalledOnAndOff() {
        // Only the first one is named, so the other hours are not called dry.
        XCTAssertEqual(words([8: 80, 12: 80, 17: 80], now: 7),
                       ["Şemsiyen yanında olsun: aralıklı yağış var, ilki saat 08.00 ile 09.00 arasında."])
        XCTAssertEqual(words([8: 40, 12: 40, 17: 40], now: 7),
                       ["Zaman zaman şemsiye gerekebilir; ihtimal en fazla yüzde 40, kesin değil."])
    }

    func testAnotherDayIsNamedOnceAndNotItsPart() {
        let (s, now) = snapshot([41: 80], now: 8, count: 48)   // tomorrow 17.00
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .tomorrow, dayPart: .hour(17), province: nil), snapshot: s, now: now)
        XCTAssertTrue(answer.fullText.contains("Yarın saat 17.00 ile 18.00 arasında"), answer.fullText)
    }

    func testDoubtfulAnswerStartsWithAMaybe() {
        let (s, now) = snapshot([14: 30], now: 8)
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .today, dayPart: nil, province: nil), snapshot: s, now: now)
        XCTAssertEqual(answer.sentences.first, "Belki lazım olur.")
    }

    func testALowChanceElsewhereIsNotCalledDry() {
        let said = words([8: 80, 20: 40], now: 7)
        XCTAssertEqual(said, ["Saat 08.00 ile 09.00 arasında şemsiye lazım olacak gibi görünüyor.",
                              "Saat 20.00 ile 21.00 arasında da düşük bir ihtimal var."])
    }

    func testRainToTheEndOfTheDay() {
        XCTAssertEqual(words([22: 80, 23: 80], now: 9).first,
                       "Saat 22.00 sonrasında şemsiye lazım olacak gibi görünüyor.")
    }

    func testMostOfTheDayWetDoesNotListHours() {
        let wet = Dictionary(uniqueKeysWithValues: (9...21).map { ($0, 80) })
        XCTAssertEqual(words(wet, now: 8), ["Önümüzdeki saatlerde hava çoğunlukla yağışlı görünüyor; şemsiyeni al."])
    }

    func testFallingNowWithADryRest() {
        XCTAssertEqual(words([8: 80, 9: 80], now: 8, current: .rain),
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.", "Saat 10.00 sonrasında yağış beklenmiyor."])
        // The forecast missed the shower: nothing to say about when it stops.
        XCTAssertEqual(words([:], now: 8, current: .rain),
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.", "Sonraki saatlerde yağış beklenmiyor."])
    }

    func testFallingNowAndAgainLater() {
        XCTAssertEqual(words([8: 80, 17: 80], now: 8, current: .rain),
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.", "Yağışın saat 09.00 civarında dinmesi bekleniyor.",
                        "Saat 17.00 ile 18.00 arasında şemsiye lazım olacak gibi görünüyor.",
                        "Diğer saatlerde yağış beklenmiyor."])
    }

    func testSnowAsksForNoUmbrella() {
        XCTAssertEqual(words([9: 90, 10: 90], now: 8, current: .snow, condition: .snow), [])
    }

    func testMissingHoursAreNeverCalledDry() {
        // The hourly data stops at 14.00.
        XCTAssertEqual(words([9: 80], now: 8, count: 14),
                       ["Saat 09.00 ile 10.00 arasında şemsiye lazım olacak gibi görünüyor."])
    }

    func testThunderIsWarnedAbout() {
        XCTAssertTrue(words([15: 90], now: 8, condition: .thunderstorm).contains {
            $0.hasPrefix("Gök gürültülü sağanak olabilir")
        })
    }

    func testHailIsWarnedAboutBecauseAnUmbrellaIsNotEnough() {
        XCTAssertTrue(words([15: 90], now: 8, condition: .hail).contains { $0.hasPrefix("Dolu olabilir") })
        XCTAssertFalse(words([15: 90], now: 8, condition: .rain).contains { $0.hasPrefix("Dolu olabilir") })
    }

    /// The owner's morning (2026-12-11): a passing shower now, a 30 % day, dry afterwards. The old closing line
    /// said "take an umbrella" without a word about when.
    func testPassingMorningShower() {
        let (s, now) = snapshot([8: 80], now: 8, current: .rain)
        let analysis = WeatherSummaryEngine().analyze(s, now: now)
        for style in [PersonalityStyle.friendly, .playful, .calm] {
            let said = CharacterPersonalityEngine(style: style).briefing(for: analysis).fullText
            XCTAssertTrue(said.contains("Şimdi çıkacaksan şemsiye al."), said)
            XCTAssertTrue(said.contains("Saat 09.00 sonrasında yağış beklenmiyor."), said)
            XCTAssertFalse(said.contains("Şemsiyeni unutma"), said)
            XCTAssertFalse(said.contains("almanı öneririm"), said)
        }
    }

    func testEveryPlaceGivesTheSameHours() {
        let (s, now) = snapshot([14: 80], now: 8)
        let analysis = WeatherSummaryEngine().analyze(s, now: now)
        let clothing = ClothingRecommendationEngine().recommend(for: s, now: now)
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .today, dayPart: nil, province: nil), snapshot: s, now: now)
        let morning = MorningBriefingEngine().briefing(snapshot: s, analysis: analysis, clothing: clothing, now: now)
        let briefing = CharacterPersonalityEngine().briefing(for: analysis, clothing: clothing)
        let expected = "Saat 14.00 ile 15.00 arasında şemsiye lazım olacak gibi görünüyor."
        for said in [briefing.fullText, answer.fullText, morning.fullText, clothing?.summary ?? ""] {
            XCTAssertTrue(said.contains(expected), said)
        }
        XCTAssertEqual(answer.sentences.first, "Evet, şemsiye almanı öneririm.")
        XCTAssertEqual(briefing.advice.first, "Şemsiye al: 14.00–15.00")
        XCTAssertTrue(clothing?.items.contains { $0.id == "umbrella" } ?? false)
    }

    func testAPartOfTheDaySaysNothingAboutTheRest() {
        let (s, now) = snapshot([19: 80], now: 8)
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .today, dayPart: .evening, province: nil), snapshot: s, now: now)
        XCTAssertTrue(answer.fullText.contains("19.00 ile 20.00 arasında"), answer.fullText)
        XCTAssertFalse(answer.fullText.contains("Diğer saatlerde"), answer.fullText)
    }
}
