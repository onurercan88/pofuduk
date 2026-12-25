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

    /// The morning talk from the rain on, without what to wear and the good wishes.
    private func morning(_ wet: [Int: Int], now hour: Int = 11, current: WeatherCondition = .rain,
                         condition: WeatherCondition = .rain) -> [String] {
        let (s, now) = snapshot(wet, now: hour, current: current, condition: condition)
        let said = MorningBriefingEngine().briefing(snapshot: s, analysis: WeatherSummaryEngine().analyze(s, now: now),
                                                    clothing: nil, now: now).sentences
        return Array(said.dropFirst(3).dropLast())
    }

    /// The rain and the umbrella in the main talk.
    private func main(_ s: WeatherSnapshot, _ now: Date) -> [String] {
        let analysis = WeatherSummaryEngine().analyze(s, now: now)
        return CharacterPersonalityEngine().precipitationSentences(analysis) + analysis.umbrellaSentences
    }

    /// It is 11.20; likely hours of the given kinds.
    private func kinds(_ hours: [Int: WeatherCondition], current: WeatherCondition) -> (WeatherSnapshot, Date) {
        var (s, now) = snapshot(hours.mapValues { _ in 80 }, now: 11, current: current)
        for (hour, condition) in hours { s.hourly[hour].condition = condition }
        return (s, now)
    }

    private func number(_ pattern: String, in text: String) -> Int? {
        text.range(of: pattern, options: .regularExpression).flatMap { Int(text[$0]) }
    }

    private func morning(_ s: WeatherSnapshot, _ now: Date) -> String {
        MorningBriefingEngine().briefing(snapshot: s, analysis: WeatherSummaryEngine().analyze(s, now: now),
                                         clothing: nil, now: now).fullText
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
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.",
                        "Yağış saat 09.00 sonrasında ara verebilir, ama saat 17.00 ile 18.00 arasında şemsiye yine lazım olacak gibi görünüyor.",
                        "Diğer saatlerde yağış beklenmiyor."])
    }

    /// The owner's morning (2026-12-25): "take an umbrella" and "you may need one at seven" stood side by side
    /// as if one did not know of the other, and nothing said when the drizzle would stop.
    func testTheLaterRainIsTiedToTheRainNow() {
        XCTAssertEqual(morning([11: 45, 12: 70, 13: 70, 19: 40], current: .drizzle),
                       ["Şu sıralar çisenti var ve bir süre daha sürmesi bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
                        "Yağış saat 14.00 sonrasında ara verebilir, ama saat 19.00 ile 20.00 arasında şemsiye yine lazım olabilir.",
                        "Diğer saatlerde yağış beklenmiyor."])
    }

    func testABreakTheForecastHasToldIsNotToldAgain() {
        XCTAssertEqual(morning([11: 40, 19: 80, 20: 80]),
                       ["Şu anki yağmur ara verebilir; akşam yeniden başlaması bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
                        "Saat 19.00 ile 21.00 arasında da lazım olacak gibi görünüyor.", "Diğer saatlerde yağış beklenmiyor."])
    }

    /// The forecast has this hour dry while it rains: "it goes on" and "the other hours are dry" cannot both be said.
    func testRainToldAsGoingOnLeavesNoDryHoursBeforeIt() {
        XCTAssertEqual(morning([13: 80, 14: 80]),
                       ["Şu sıralar yağmur var ve bir süre daha sürmesi bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
                        "Saat 13.00 ile 15.00 arasında da lazım olacak gibi görünüyor.", "Sonrasında yağış beklenmiyor."])
        XCTAssertEqual(morning([19: 40], current: .drizzle),
                       ["Şu sıralar çisenti var; akşam da yağmur olabilir, ama kesin değil.", "Şimdi çıkacaksan şemsiye al.",
                        "Saat 19.00 ile 20.00 arasında da lazım olabilir.", "Diğer saatlerde yağış beklenmiyor."])
    }

    func testManyWindowsWhileItIsFalling() {
        XCTAssertEqual(words([11: 80, 13: 80, 16: 80, 19: 80], now: 11, current: .rain),
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.",
                        "Yağış aralıklı olarak sürecek gibi görünüyor, şemsiyen yanında kalsın.",
                        "Sonraki yağış saat 13.00 ile 14.00 arasında bekleniyor."])
        XCTAssertEqual(words([11: 80, 13: 40, 16: 40, 19: 40], now: 11, current: .rain, phrasing: .afterForecast),
                       ["Şimdi çıkacaksan şemsiye al.",
                        "Yağış saat 12.00 sonrasında ara verebilir, ama zaman zaman şemsiye yine gerekebilir."])
        XCTAssertEqual(words([13: 40, 16: 40, 19: 40], now: 11, current: .rain, phrasing: .afterForecast),
                       ["Şimdi çıkacaksan şemsiye al.", "Sonra da zaman zaman gerekebilir."])
        let wet = Dictionary(uniqueKeysWithValues: (11...23).filter { $0 != 14 }.map { ($0, 80) })
        XCTAssertEqual(words(wet, now: 11, current: .rain),
                       ["Şu an yağış var, şimdi çıkacaksan şemsiye al.",
                        "Önümüzdeki saatlerde de hava çoğunlukla yağışlı görünüyor."])
    }

    /// "Ancak öğle saatlerinde yağmur bekleniyor" was said while it was raining already.
    func testMorningTalkDuringTheRainToldByTheForecast() {
        XCTAssertEqual(morning([11: 80]), ["Şu sıralar yağmur var.", "Şimdi çıkacaksan şemsiye al.",
                                           "Saat 12.00 sonrasında yağış beklenmiyor."])
        XCTAssertEqual(morning([11: 80, 12: 80]).first, "Şu sıralar yağmur var ve bir süre daha sürmesi bekleniyor.")
        XCTAssertEqual(morning([11: 40], current: .drizzle).first, "Şu sıralar çisenti var; sürüp sürmeyeceği kesin değil.")
        XCTAssertEqual(morning(Dictionary(uniqueKeysWithValues: (11...23).map { ($0, 80) })),
                       ["Şu sıralar yağmur var ve gün sonuna kadar sürebilir.", "Şimdi çıkacaksan şemsiye al."])
        XCTAssertTrue(morning([11: 80, 12: 80], condition: .thunderstorm)
            .contains("Şu sıralar yağmur var; gök gürültülü sağanak da bekleniyor."))
    }

    /// Another kind in the running period is worth its name, also when it is only possible.
    func testAPossibleThunderstormIsNamedWhileItIsRaining() {
        var (s, now) = snapshot([11: 40, 12: 40], now: 11, current: .rain)
        s.hourly[12].condition = .thunderstorm
        let analysis = WeatherSummaryEngine().analyze(s, now: now)
        let morning = MorningBriefingEngine().briefing(snapshot: s, analysis: analysis, clothing: nil, now: now).fullText
        XCTAssertTrue(morning.contains("Şu sıralar yağmur var; gök gürültülü sağanak da olabilir, ama kesin değil."), morning)
        let main = CharacterPersonalityEngine().briefing(for: analysis).fullText
        XCTAssertTrue(main.contains("Şu sıralar yağmur var. Önümüzdeki saatlerde gök gürültülü sağanak ihtimali yüzde 40 civarında."), main)
    }

    /// Snow asks for no umbrella, but the hours with it are not dry.
    func testHoursWithSnowAreNotCalledDry() {
        var (s, now) = snapshot([8: 80, 9: 80, 14: 90, 15: 90], now: 8, current: .rain)
        for i in s.hourly.indices where [14, 15].contains(i) { s.hourly[i].condition = .snow }
        let umbrella = WeatherSummaryEngine().analyze(s, now: now).umbrella
        XCTAssertEqual(umbrella.sentences(timeZone: TestClock.istanbul), ["Şu an yağış var, şimdi çıkacaksan şemsiye al."])
        s.current.condition = .cloudy
        XCTAssertEqual(WeatherSummaryEngine().analyze(s, now: now).umbrella.sentences(timeZone: TestClock.istanbul),
                       ["Saat 08.00 ile 10.00 arasında şemsiye lazım olacak gibi görünüyor."])
    }

    /// Every mix of dry, possible and likely hours while it is falling, in both briefings.
    func testNoMixOfHoursContradictsTheRainNow() {
        let hours = [11, 12, 14, 18, 22], chances = [0, 40, 80]
        for mix in 0..<243 {
            var rest = mix, wet: [Int: Int] = [:]
            for hour in hours {
                if chances[rest % 3] > 0 { wet[hour] = chances[rest % 3] }
                rest /= 3
            }
            let (s, now) = snapshot(wet, now: 11, current: .rain)
            let analysis = WeatherSummaryEngine().analyze(s, now: now)
            for said in [MorningBriefingEngine().briefing(snapshot: s, analysis: analysis, clothing: nil, now: now).fullText,
                         CharacterPersonalityEngine().briefing(for: analysis).fullText] {
                XCTAssertTrue(said.contains("Şimdi çıkacaksan şemsiye al."), said)
                for untied in ["arasında şemsiye lazım", "sonrasında şemsiye lazım", "Zaman zaman şemsiye", "Ancak "] {
                    XCTAssertFalse(said.contains(untied), "\(wet): \(said)")
                }
                XCTAssertLessThanOrEqual(said.components(separatedBy: "ara verebilir").count, 2, "\(wet): \(said)")
                // Told as going on until a period still ahead: no break and no dry hours before it.
                let runningUntil = analysis.umbrella.runningUntil ?? now
                if analysis.laterPrecipitation == .continues, analysis.precipitation!.isLikely,
                   analysis.precipitation!.start >= runningUntil {
                    XCTAssertFalse(said.contains("ara verebilir") || said.contains("Diğer saatlerde"), "\(wet): \(said)")
                }
                // One end for the same rain: "yaklaşık 2 saat" does not go with a break four hours later.
                if let hours = number(#"(?<=var ve yaklaşık )\d+(?= saat)"#, in: said),
                   let clock = number(#"(?<=aat )\d+(?=\.00 sonrasında (ara|yağış))"#, in: said) {
                    XCTAssertLessThanOrEqual(abs(clock - 11 - hours), 1, "\(wet): \(said)")
                }
                // Two dry hours or more come first: not "mostly wet".
                if (wet[12] ?? 0) == 0, (wet[14] ?? 0) == 0 {
                    XCTAssertFalse(said.contains("çoğunlukla yağışlı"), "\(wet): \(said)")
                }
            }
        }
    }

    /// "It goes on" was followed by "it may stop at twelve" when this hour was only possibly wet and the next one dry.
    func testNoBreakAfterRainToldAsGoingOn() {
        XCTAssertEqual(morning([11: 40, 13: 80, 14: 80], now: 11), [
            "Şu sıralar yağmur var ve bir süre daha sürmesi bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
            "Saat 13.00 ile 15.00 arasında da lazım olacak gibi görünüyor.", "Sonrasında yağış beklenmiyor.",
        ])
        XCTAssertEqual(morning([20: 40, 22: 80, 23: 80], now: 20), [
            "Şu sıralar yağmur var ve bir süre daha sürmesi bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
            "Saat 22.00 sonrasında da lazım olacak gibi görünüyor.",
        ])
        // The rain just told is not "the next rain" either.
        XCTAssertEqual(morning([12: 80, 14: 80, 16: 80], now: 11), [
            "Şu sıralar yağmur var ve bir süre daha sürmesi bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
            "Yağış aralıklı olarak sürecek gibi görünüyor, şemsiyen yanında kalsın.",
        ])
    }

    func testDryHoursFirstAreNotMostlyWet() {
        let evening = Dictionary(uniqueKeysWithValues: (14...23).map { ($0, 80) })
        XCTAssertEqual(morning(evening, now: 9), [
            "Şu anki yağmur ara verebilir; öğleden sonra yeniden başlaması bekleniyor.", "Şimdi çıkacaksan şemsiye al.",
            "Saat 14.00 sonrasında da lazım olacak gibi görünüyor.",
        ])
        XCTAssertEqual(morning(evening.merging([9: 80]) { $1 }, now: 9), [
            "Şu sıralar yağmur var.", "Şimdi çıkacaksan şemsiye al.",
            "Yağış saat 10.00 sonrasında ara verebilir, ama saat 14.00 sonrasında şemsiye yine lazım olacak gibi görünüyor.",
        ])
    }

    /// Two likely hours, three possible ones: "about two hours" and "a break after four" were two ends of one rain.
    func testOneEndIsToldForTheSameRain() {
        let (s, now) = snapshot([11: 80, 12: 80, 13: 40, 14: 40, 15: 40, 19: 80], now: 11, current: .rain)
        let said = main(s, now)
        XCTAssertEqual(said.first, "Şu sıralar yağmur var.")
        XCTAssertTrue(said.contains { $0.hasPrefix("Yağış saat 16.00 sonrasında ara verebilir, ama saat 19.00") }, "\(said)")
        let (short, _) = snapshot([11: 80, 12: 80, 19: 80], now: 11, current: .rain)
        XCTAssertEqual(main(short, now).first, "Şu sıralar yağmur var ve yaklaşık 2 saat sürebilir.")
    }

    func testThePartOfTheDayWeAreInIsNotStillToCome() {
        XCTAssertEqual(morning([9: 40], now: 8, current: .drizzle), [
            "Şu sıralar çisenti var; sürüp sürmeyeceği kesin değil.", "Şimdi çıkacaksan şemsiye al.",
            "Saat 09.00 ile 10.00 arasında da lazım olabilir.", "Diğer saatlerde yağış beklenmiyor.",
        ])
    }

    /// Drizzle now and stronger rain in the evening sounded like one long rain.
    func testDryHoursBeforeStrongerRainAreTold() {
        var (s, now) = snapshot(Dictionary(uniqueKeysWithValues: (18...22).map { ($0, 80) }), now: 10, current: .drizzle)
        for i in 18...22 { s.hourly[i].precipitationMm = 3 }
        let said = main(s, now)
        XCTAssertTrue(said[0].hasPrefix("Şu sıralar çisenti var; saat 18.00 civarında kuvvetlenmesi bekleniyor"), "\(said)")
        XCTAssertEqual(said.last, "Diğer saatlerde yağış beklenmiyor.")
    }

    /// Rain that is only possible later is told without a break, so the dry hours before it are told here.
    func testDryHoursBeforePossibleRainAreTold() {
        let (s, now) = snapshot([21: 40, 22: 40, 23: 40], now: 15, current: .rain)
        XCTAssertEqual(main(s, now).suffix(2), ["Saat 21.00 sonrasında da lazım olabilir.", "Diğer saatlerde yağış beklenmiyor."])
        XCTAssertEqual(morning([21: 40, 22: 40, 23: 40], now: 15).last, "Diğer saatlerde yağış beklenmiyor.")
    }

    /// The forecast has this hour dry, but it is raining: with every later hour wet no other hours are left.
    func testTheHourOfTheRainNowIsNotADryOne() {
        XCTAssertEqual(words([22: 80, 23: 80], now: 21, current: .rain), [
            "Şu an yağış var, şimdi çıkacaksan şemsiye al.", "Saat 22.00 sonrasında da lazım olacak gibi görünüyor.",
        ])
    }

    /// "About two hours" hid the likely rain at eleven in the evening.
    func testRainThatGoesOnToMidnightIsToldAsThat() {
        let (s, now) = snapshot([20: 80, 21: 80, 22: 40, 23: 80], now: 20, current: .rain)
        let said = main(s, now)
        XCTAssertEqual(said.first, "Şu sıralar yağmur var.")
        XCTAssertEqual(said.last, "Yağış gün sonuna kadar sürebilir.")
    }

    func testLightRainIsNotToldBesideTheStormNow() {
        for now in [WeatherCondition.thunderstorm, .heavyRain, .hail] {
            let (s, date) = kinds([11: .rain, 12: .rain, 13: .rain], current: now)
            let said = main(s, date).joined(separator: " ")
            XCTAssertTrue(said.contains("; yağış yaklaşık 3 saat sürebilir."), said)
            XCTAssertFalse(said.contains("Hafif bir yağış"), said)
        }
        // After a break it is another rain.
        let (s, now) = kinds([15: .rain, 16: .rain], current: .heavyRain)
        XCTAssertTrue(main(s, now).contains("Hafif bir yağış bekleniyor."))
    }

    /// The forecast names one period: hail or a thunderstorm in another one was only "take an umbrella again".
    func testHailAfterTheToldPeriodIsWarnedAbout() {
        let hail = "Saat 18.00 ile 20.00 arasında dolu olabilir; şemsiye yetmez, o sırada kapalı bir yerde kal."
        let (s, now) = kinds([11: .rain, 12: .rain, 18: .hail, 19: .hail], current: .rain)
        for said in [main(s, now).joined(separator: " "), morning(s, now)] {
            XCTAssertTrue(said.contains("şemsiye yine lazım olacak gibi görünüyor. \(hail) Diğer saatlerde"), said)
        }
        let (dry, _) = kinds([11: .rain, 18: .thunderstorm], current: .partlyCloudy)
        XCTAssertTrue(main(dry, now)
            .contains("Saat 18.00 ile 19.00 arasında gök gürültülü sağanak olabilir; o sırada açık alanda kalma."))
        // Told by the forecast, or falling now: not once more.
        let (told, _) = kinds([14: .hail, 15: .hail], current: .rain)
        XCTAssertFalse(main(told, now).contains { $0.contains("yetmez") })
        let (falling, _) = kinds([11: .hail, 15: .rain, 16: .rain], current: .hail)
        XCTAssertFalse(main(falling, now).contains { $0.contains("yetmez") })
    }

    /// "O sırada" pointed to the last hours named, not to the storm's own.
    func testTheStormIsToldWithItsOwnHours() {
        // It may hail now; the rain at six in the evening is only rain.
        var (s, now) = kinds([11: .hail, 18: .rain, 19: .rain], current: .rain)
        s.hourly[11].precipitationProbability = 40
        for said in [main(s, now).joined(separator: " "), morning(s, now)] {
            XCTAssertTrue(said.contains("Şimdi çıkacaksan şemsiye al. Şu sıralar dolu da olabilir; şemsiye yetmez, kapalı bir yerde kal. "
                + "Saat 18.00 ile 20.00 arasında da lazım olacak gibi görünüyor. Diğer saatlerde"), said)
        }
        // The low chance at five is told last, the storm is at nine.
        (s, now) = kinds([14: .rain, 15: .rain, 17: .rain, 21: .thunderstorm], current: .partlyCloudy)
        s.hourly[17].precipitationProbability = 40
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .today, dayPart: nil, province: nil), snapshot: s, now: now).fullText
        for said in [main(s, now).joined(separator: " "), morning(s, now), answer] {
            XCTAssertTrue(said.contains("Saat 17.00 ile 18.00 arasında da düşük bir ihtimal var. "
                + "Saat 21.00 ile 22.00 arasında gök gürültülü sağanak olabilir; o sırada açık alanda kalma."), said)
        }
        // Twice, and to the end of the day.
        (s, now) = kinds([12: .rain, 15: .thunderstorm, 16: .rain, 23: .thunderstorm], current: .partlyCloudy)
        XCTAssertTrue(main(s, now)
            .contains("Saat 15.00 sonrasında zaman zaman gök gürültülü sağanak olabilir; o sırada açık alanda kalma."))
    }

    /// "It may stop" has no time: the possible hours until then are not dry.
    func testTheHoursBeforeTheBreakAreNotCalledDry() {
        let (s, now) = snapshot([15: 40, 16: 40, 17: 40, 20: 80], now: 15, current: .rain)
        XCTAssertEqual(main(s, now).last, "Saat 20.00 ile 21.00 arasında da lazım olacak gibi görünüyor.")
        let (short, _) = snapshot([15: 40, 20: 80], now: 15, current: .rain)
        XCTAssertEqual(main(short, now).last, "Diğer saatlerde yağış beklenmiyor.")
    }

    /// The snow at noon is the next precipitation, not the rain after it.
    func testTheNextPrecipitationMayBeSnow() {
        let (s, now) = kinds([12: .snow, 13: .snow, 15: .rain, 17: .rain, 19: .rain], current: .rain)
        let answer = WeatherAnswerEngine().answer(
            ResolvedQuery(topic: .umbrella, date: .today, dayPart: nil, province: nil), snapshot: s, now: now).fullText
        for said in [main(s, now).joined(separator: " "), answer] {
            XCTAssertTrue(said.contains("Yağış aralıklı olarak sürecek"), said)
            XCTAssertFalse(said.contains("Sonraki yağış"), said)
        }
    }

    /// The answer to "Will it rain?" names what is only possible as the talks do, and speaks for the asked hours only.
    func testTheRainAnswerWhileItIsRaining() {
        func rain(_ hours: [Int: WeatherCondition], chance: Int = 40, part: DayPart? = nil) -> String {
            var (s, now) = kinds(hours, current: .rain)
            for i in hours.keys { s.hourly[i].precipitationProbability = chance }
            return WeatherAnswerEngine().answer(
                ResolvedQuery(topic: .rain, date: .today, dayPart: part, province: nil), snapshot: s, now: now).fullText
        }
        XCTAssertTrue(rain([20: .sleet, 21: .sleet])
            .contains("Şu an yağmur var. Saat 20.00 sonrasında karla karışık yağmur ihtimali yüzde 40 civarında."))
        XCTAssertTrue(rain([20: .rain, 21: .rain]).contains("Şu an yağmur var. Saat 20.00 sonrasında da yağmur ihtimali yüzde 40"))
        XCTAssertTrue(rain([11: .hail, 12: .hail])
            .contains("Şu an yağmur var. Önümüzdeki saatlerde dolu ihtimali yüzde 40 civarında."))
        XCTAssertTrue(rain([11: .hail]).contains("Şu an yağmur var; dolu ihtimali de yüzde 40 civarında."))
        let noon = rain([16: .rain, 17: .rain], chance: 80, part: .noon)
        XCTAssertTrue(noon.contains("Şu an yağış var ama bugün öğle saatlerinde başka yağış beklenmiyor."), noon)
        XCTAssertFalse(rain([16: .rain], chance: 80, part: .hour(11)).contains("beklenmiyor"))
    }

    func testWarningsComeBeforeTheDryHours() {
        XCTAssertEqual(words([11: 90], now: 11, current: .thunderstorm, condition: .thunderstorm), [
            "Şu an yağış var, şimdi çıkacaksan şemsiye al.",
            "Şu sıralar gök gürültülü sağanak var; açık alanda kalma.", "Saat 12.00 sonrasında yağış beklenmiyor.",
        ])
    }

    /// Snow after the rain was "the rain starting again", and hail now went on "until the end of the day".
    func testWhatIsComingIsToldByItsName() {
        var (s, now) = kinds([14: .snow, 15: .snow], current: .rain)
        XCTAssertTrue(morning(s, now).contains("Şu anki yağmur ara verebilir; öğleden sonra kar yağışı bekleniyor."), morning(s, now))
        XCTAssertEqual(main(s, now).first,
                       "Şu anki yağmur ara verebilir; saat 14.00 civarında kar yağışı bekleniyor ve yaklaşık 2 saat sürebilir.")
        (s, now) = kinds([15: .rain, 16: .rain], current: .snow)
        XCTAssertTrue(morning(s, now).contains("Şu anki kar ara verebilir; öğleden sonra yağmur bekleniyor."), morning(s, now))
        (s, now) = kinds([12: .snow, 13: .snow, 14: .snow], current: .rain)
        XCTAssertTrue(morning(s, now).contains("Şu sıralar yağmur var; öğle saatlerinde kar yağışına dönmesi bekleniyor."), morning(s, now))
        XCTAssertEqual(main(s, now).first,
                       "Şu sıralar yağmur var; saat 12.00 civarında kar yağışına dönmesi bekleniyor ve yaklaşık 3 saat sürebilir.")
        (s, now) = kinds([11: .rain, 12: .thunderstorm, 13: .rain], current: .rain)
        XCTAssertTrue(morning(s, now).contains("Şu sıralar yağmur var; gök gürültülü sağanak da bekleniyor."), morning(s, now))
        XCTAssertEqual(Array(main(s, now).prefix(2)),
                       ["Şu sıralar yağmur var; gök gürültülü sağanak da bekleniyor.", "Yağış yaklaşık 3 saat sürebilir."])
        (s, now) = kinds(Dictionary(uniqueKeysWithValues: (11...23).map { ($0, .rain) }), current: .hail)
        XCTAssertTrue(morning(s, now).contains("Şu sıralar dolu var; yağış gün sonuna kadar sürebilir."), morning(s, now))
        XCTAssertEqual(main(s, now).first, "Şu sıralar dolu var; yağış gün sonuna kadar sürebilir.")
    }

    /// The voice reads a bare "kar" as "kâr" (profit).
    func testSnowAddedToTheRainIsNotReadAsProfit() {
        let (s, now) = kinds([11: .rain, 12: .snow, 13: .snow, 14: .snow], current: .rain)
        let said = morning(s, now)
        XCTAssertTrue(said.contains("Şu sıralar yağmur var; kar yağışı da bekleniyor."), said)
        XCTAssertNil(SpeechTextNormalizer.spoken(said).text.range(of: #"\b[Kk]ar\b(?! yağışı)"#, options: .regularExpression))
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
