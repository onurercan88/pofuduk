import XCTest
@testable import PofudukCore

/// A part of today that is over: "Öğlen yağmur var mı?" at three was answered with the whole day's chance, as noon's.
final class PastDayPartTests: XCTestCase {
    private func snapshot(_ hour: Int, _ scenario: MockWeatherData.Scenario) -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(scenario, now: TestClock.date(hour: hour))
        s.source = .openMeteo
        return s
    }

    private func ask(_ text: String, _ hour: Int, _ snapshot: WeatherSnapshot) -> [String] {
        let now = TestClock.date(hour: hour)
        var conversation = ConversationManager()
        let query = conversation.interpret(text, now: now)
        return WeatherAnswerEngine().answer(query, snapshot: snapshot, now: now).sentences
    }

    private func check(_ hour: Int, _ scenario: MockWeatherData.Scenario, _ text: String, _ expected: [String],
                       line: UInt = #line) {
        XCTAssertEqual(ask(text, hour, snapshot(hour, scenario)), expected, "\(hour) \(scenario) \(text)", line: line)
    }

    func testThePartIsSaidToBeOverAndTheRestOfTheDayIsTold() {
        check(15, .cloudy, "Öğlen yağmur var mı?", ["Öğle saatleri geride kaldı, günün kalanına bakıyorum.",
              "Bugün yağış beklenmiyor."])
        check(15, .rainyAfternoon, "Öğlen yağmur var mı?", ["Öğle saatleri geride kaldı, günün kalanına bakıyorum.",
              "Şu an yağmur var ve yaklaşık 3 saat daha sürebilir.",
              "Orta şiddette bir yağış görünüyor.",
              "Gün sonuna kadar toplam yaklaşık 10 milimetre yağış bekleniyor."])
        check(18, .cloudy, "Bugün öğleden sonra kar var mı?", ["Öğleden sonrası geride kaldı, günün kalanına bakıyorum.",
              "Bugün kar beklenmiyor."])
        check(12, .cloudy, "Sabah şemsiye lazım mı?", ["Sabah saatleri geride kaldı, günün kalanına bakıyorum.",
              "Şemsiyeye gerek yok gibi görünüyor.",
              "Bugün yağış beklenmiyor."])
        check(23, .cloudy, "Akşam sis var mı?", ["Akşam saatleri geride kaldı, günün kalanına bakıyorum.",
              "Bugün sis beklenmiyor."])
        check(15, .cloudy, "Saat 09.00'da yağmur var mı?", ["Saat 09.00 geride kaldı, günün kalanına bakıyorum.",
              "Bugün yağış beklenmiyor."])
        check(15, .stormy, "Öğlen dolu yağar mı?", ["Öğle saatleri geride kaldı, günün kalanına bakıyorum.",
              "Tahminde dolu görünmüyor; dolu genelde gök gürültülü sağanakla geldiği için ona bakıyorum.",
              "Şu an gök gürültülü sağanak var.",
              "Dolunun ne zaman ve nerede düşeceğini önceden söyleyemem."])
    }

    /// Answers that use the whole day's values, or what is measured now, do not claim to be about the hours left.
    func testTheDaysValuesAreNotCalledTheRestOfTheDay() {
        check(15, .cloudy, "Öğlen hava nasıl?", ["Öğle saatleri geride kaldı.",
              "İstanbul'da şu an 17 derece; gün içinde en düşük 11 derece, en yüksek 17 derece.",
              "Yağış beklenmiyor."])
        check(15, .cloudy, "Öğlen rüzgar nasıl?", ["Öğle saatleri geride kaldı.",
              "Bugün rüzgâr saatte 12 kilometreye kadar çıkabilir, ani esintiler 20 kilometreyi bulabilir."])
        check(15, .cloudy, "Öğlen nem kaç?", ["Öğle saatleri geride kaldı.",
              "İstanbul'da şu an nem yüzde 78."])
        check(15, .cloudy, "Sabah gün doğumu kaçta?", ["Bugün İstanbul'da gün doğumu saat 07.00, gün batımı saat 17.30."])
    }

    /// The last hour of the part is still part of it, and another day's part is not over.
    func testAPartThatIsNotOverIsAnsweredAsBefore() {
        check(14, .cloudy, "Öğlen yağmur var mı?", ["Bugün öğle saatlerinde yağış beklenmiyor."])
        check(15, .cloudy, "Saat 15.00'te yağmur var mı?", ["Bugün saat 15.00 civarında yağış beklenmiyor."])
        check(15, .cloudy, "Yarın öğlen yağmur var mı?", ["Yarın öğle saatlerinde yağış beklenmiyor."])
        check(15, .cloudy, "Hafta sonu öğlen yağmur var mı?", ["Bugün öğle saatleri geride kaldı.",
              "Yarın öğle saatlerinde yağış beklenmiyor."])
    }

    /// "Akşam saat 8'de" was read as eight in the morning, "geçer" and "geçecek" as "gece".
    func testTheHourAndThePartThatWereMeant() {
        let parts: [(String, DayPart?)] = [
            ("Akşam saat 8'de yağmur var mı?", .hour(20)),
            ("Akşam 7.30 gibi yağmur var mı?", .hour(19)),
            ("Akşam saat 5'te hava nasıl?", .hour(17)),
            ("Gece saat 11'de yağmur var mı?", .hour(23)),
            ("Gece saat 12'de hava nasıl?", .nightHour(0)),
            ("Gece saat 2'de hava nasıl?", .nightHour(2)),
            ("Sabah saat 8'de hava nasıl?", .hour(8)),
            ("Saat 20.00'de hava nasıl?", .hour(20)),
            ("Saat 5'te yağmur geçer mi?", .hour(17)),
            ("Yağmur ne zaman geçecek?", nil),
            ("Gök gürültüsü ne zaman geçer?", nil),
            ("Sabahtan beri yağmur yağıyor, ne zaman duracak?", nil),
            ("Öğleden beri yağıyor, akşam yağmur var mı?", .evening),
            ("Bu gece yağmur var mı?", .night),
            ("Geceleyin yağmur var mı?", .night),
            ("26 Aralık gecesi hava nasıl?", .night),
        ]
        for (text, part) in parts { XCTAssertEqual(WeatherQueryParser().parse(text).dayPart, part, text) }
    }

    /// A part word moves the hour it belongs to and no other one; greetings name no part, and from when, until when are hours of their own.
    func testThePartBelongsToTheHourItIsSaidWith() {
        let parts: [(String, DayPart?)] = [
            ("İyi geceler, yarın saat 7'de hava nasıl?", .hour(7)),
            ("İyi geceler, yarın yağmur var mı?", nil),
            ("Hayırlı akşamlar, hava nasıl?", nil),
            ("Bu akşam yola çıkıyorum, yarın saat 9'da hava nasıl?", .hour(9)),
            ("Sabah yağmur yağdı, saat 5'te yine yağar mı?", .hour(17)),
            ("Sabah yağmur yağdı, akşam da yağar mı?", .evening),
            ("Öğlen 12.00 ile akşam 18.00 arası yağmur var mı?", .span(12, 18)),
            ("Saat 12'den akşama kadar yağmur var mı?", .span(12, 18)),
            ("Akşama kadar yağmur yağacak mı?", .span(0, 18)),
            ("Akşam 8'e kadar yağmur var mı?", .span(0, 20)),
            ("Akşam 8'den 11'e kadar yağmur var mı?", .span(20, 23)),
            ("Akşam 8'den sonra yağmur var mı?", .span(20, 24)),
            ("Sabah 9'dan sonra yağmur var mı?", .span(9, 24)),
            ("Akşam saat 8'den sabaha kadar yağmur var mı?", .span(20, 30)),
            ("Bu gece sabaha kadar yağmur yağar mı?", .night),
            ("Sabaha karşı don olur mu, hava nasıl?", .night),
            ("Sabaha karşı saat 5'te hava nasıl?", .nightHour(5)),
            ("Bu sabah saat 5'te hava nasıldı?", .hour(5)),
            ("Sabah 8'den beri yağmur yağıyor, ne zaman duracak?", nil),
            ("Sabahtan bu yana yağmur yağıyor, ne zaman duracak?", nil),
            ("Saat 8'i 10 geçe yağmur var mı?", .hour(8)),
            ("8'i çeyrek geçe yağmur var mı?", .hour(8)),
            ("Gece 2'de yağmur var mı?", .nightHour(2)),
            ("Gece 02.00'de yağmur var mı?", .nightHour(2)),
            ("Saat 02.00'de yağmur var mı?", .nightHour(2)),
            ("Yarın saat 02.00'de yağmur var mı?", .hour(2)),
            ("Saat 24.00'te hava nasıl?", .nightHour(0)),
            ("Akşam 8'de yağmur var mı?", .hour(20)),
            ("Akşam 7 buçukta hava nasıl?", .hour(19)),
            ("Öğleden sonra 3'te yağmur var mı?", .hour(15)),
            ("19:00'da hava nasıl?", .hour(19)),
            ("Akşam 10 derece olur mu?", .evening),
            ("Gece yarısından sonra yağmur var mı?", .span(24, 30)),
            ("Geceyarısından sonra kar yağar mı?", .span(24, 30)),
            ("Bu gecemi yağmur yağacak?", .night),
            ("Öğleden önce yağmur var mı?", .morning),
        ]
        for (text, part) in parts { XCTAssertEqual(WeatherQueryParser().parse(text).dayPart, part, text) }
        XCTAssertEqual(WeatherQueryParser().parse("Yarın sabaha kadar yağmur var mı?").date, .today)
    }

    /// What is said after the hour, and in another part of the sentence.
    func testTheHourInALongerSentence() {
        let parts: [(String, DayPart?)] = [
            ("Yarın saat 6'da sabah koşusuna çıkacağım, hava nasıl?", .hour(6)),
            ("Yarın saat 5'te sabah namazına kalkacağım, yağmur var mı?", .hour(5)),
            ("Saat 8'de akşam yemeği var, yağmur var mı?", .hour(20)),
            ("Saat 2'de gece yağmur var mı?", .nightHour(2)),
            ("Yarın sabah feribotu saat 6'da, rüzgâr nasıl?", .hour(6)),
            ("Gece vakti saat 2'de yağmur var mı?", .nightHour(2)),
            ("Gece nöbeti saat 2'de, yağmur var mı?", .nightHour(2)),
            ("Akşam maçı saat 8'de, yağmur var mı?", .hour(20)),
            ("Akşam maç var saat 8'de, yağmur yağar mı?", .hour(20)),
            ("Akşam yağmur var mı saat 8'de?", .hour(20)),
            ("Bu akşam maç var, saat 3'te yola çıkacağız, yağmur var mı?", .hour(15)),
            ("Akşama misafir var, saat 10'da çarşıya çıkacağım, yağmur var mı?", .hour(10)),
            ("Bu akşam yola çıkıyorum, hafta sonu saat 9'da hava nasıl?", .hour(9)),
            ("Sabah işe gidiyorum, saat 5'te dönüyorum, yağmur var mı?", .hour(17)),
            ("Sabah 8'de yağmur yağdı, akşam da yağar mı?", .evening),
            ("Saat 5'te yağmur yağdı, saat 8'de yine yağar mı?", .hour(8)),
            ("Sabah 9'da çıktım, akşam 8'de döneceğim, yağmur var mı?", .hour(20)),
            ("Ayın 3'ü gece yağmur var mı?", .night),
            ("Aralığın 31'i gece kar yağar mı?", .night),
            ("Gece yarısına kadar yağmur var mı?", .span(0, 24)),
            ("Gece yarısından önce yağmur var mı?", .span(0, 24)),
            ("Akşam saat 8'den gece yarısına kadar yağmur var mı?", .span(20, 24)),
            ("Gece 2'ye kadar yağmur yağar mı?", .span(0, 26)),
            ("Gece 12'ye kadar yağmur yağar mı?", .span(0, 24)),
            ("Akşam 8'den gece 2'ye kadar yağmur var mı?", .span(20, 26)),
            ("Akşam 10 ile gece 2 arası yağmur var mı?", .span(22, 26)),
            ("Gece 12 ile sabah 6 arası yağmur var mı?", .span(24, 30)),
            ("Sabah 9'dan akşam 6'ya kadar yağmur var mı?", .span(9, 18)),
            ("Saat 2 ile 4 saatleri arasında yağmur var mı?", .span(14, 16)),
            ("Ankara İstanbul arası yola çıkıyorum, saat 8'de yağmur var mı?", .hour(8)),
            ("Sıcaklık gece 5'e kadar düşer mi?", .night),
            ("Hava bu akşam 10'a kadar düşer mi?", .evening),
        ]
        for (text, part) in parts { XCTAssertEqual(WeatherQueryParser().parse(text).dayPart, part, text) }
        // The night of the named day, or the one before its morning.
        let nights: [(String, DateReference, DayPart)] = [
            ("Yarın gece sabaha kadar yağmur yağar mı?", .tomorrow, .night),
            ("Yarın akşam 8'den sabaha kadar yağmur var mı?", .tomorrow, .span(20, 30)),
            ("Yarın gece sabaha karşı yağmur var mı?", .tomorrow, .night),
            ("Cumartesi gecesi sabaha kadar yağmur var mı?", .weekday(7), .night),
            ("Bu akşam yola çıkıyorum, yarın sabaha kadar yağmur var mı?", .today, .span(18, 30)),
            ("Yarın sabaha karşı yağmur var mı?", .today, .night),
        ]
        for (text, date, part) in nights {
            let intent = WeatherQueryParser().parse(text)
            XCTAssertEqual(intent.date, date, text)
            XCTAssertEqual(intent.dayPart, part, text)
        }
    }

    /// "Akşama kadar" after a question about noon does not mean noon.
    func testASpanDoesNotKeepThePartAskedBefore() {
        let now = TestClock.date(hour: 10)
        let spans: [(String, DayPart)] = [("Akşama kadar yağmur yağar mı?", .span(0, 18)), ("Peki saat 5'ten sonra?", .span(17, 24)),
                                          ("Saat 14 ile 16 arası yağmur var mı?", .span(14, 16)), ("Sabah ve akşam yağmur var mı?", .span(6, 23))]
        for (text, span) in spans {
            var talk = ConversationManager()
            _ = talk.interpret("Öğlen yağmur var mı?", now: now)
            XCTAssertEqual(talk.interpret(text, now: now).dayPart, span, text)
        }
        var talk = ConversationManager()
        _ = talk.interpret("Yarın öğlen yağmur var mı?", now: now)
        let next = talk.interpret("Akşama kadar yağmur yağar mı?", now: now)
        XCTAssertEqual(next.date, .tomorrow)
        XCTAssertEqual(next.dayPart, .span(0, 18))
        // Since when is no such span, nor is a temperature.
        _ = talk.interpret("Akşam yağmur var mı?", now: now)
        XCTAssertEqual(talk.interpret("Sıcaklık 5'e kadar düşer mi?", now: now).dayPart, .evening)
    }

    /// Rain during these hours of one day of the forecast only; 24 and more is the day after.
    private func rainy(_ now: Int, day: Int, _ rain: ClosedRange<Int>) -> WeatherSnapshot {
        var s = snapshot(now, .cloudy)
        let start = TestClock.date(hour: 0).addingTimeInterval(Double(day) * 86_400)
        for i in s.hourly.indices where rain.contains(Int((s.hourly[i].time.timeIntervalSince(start) / 3600).rounded(.down))) {
            s.hourly[i].condition = .rain
            s.hourly[i].precipitationProbability = 80
            s.hourly[i].precipitationMm = 1
        }
        return s
    }

    /// Half an hour into a Saturday, "Cumartesi gecesi" is the night to come; "bu gece" the one going on.
    func testANightNamedByItsDayHasNotBegunAfterMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        let today = TurkishFormatting.weekdayNames[calendar.component(.weekday, from: TestClock.date(hour: 1)) - 1]
        let s = rainy(1, day: 0, 22...26)
        XCTAssertEqual(ask("Bu gece yağmur var mı?", 1, s).first, "Bu gece yağış beklenmiyor.")
        XCTAssertEqual(ask("\(today) gecesi yağmur var mı?", 1, s).first, "\(today) gecesi yağmur bekleniyor, yaklaşık 5 saat sürebilir.")
        XCTAssertEqual(ask("\(today) gece 2'de yağmur var mı?", 1, s).first, "\(today) gecesi saat 02.00 civarında yağmur bekleniyor.")
    }

    /// "Mostly rainy" is said of the hours asked about, not of the ones before them.
    func testTheUmbrellaIsForTheAskedHours() {
        XCTAssertEqual(ask("Gece şemsiye lazım mı?", 14, rainy(14, day: 0, 21...29)).dropFirst().first,
                       "Bu gece hava çoğunlukla yağışlı görünüyor; şemsiyeni al.")
        XCTAssertEqual(ask("Yarın akşam şemsiye lazım mı?", 14, rainy(14, day: 1, 18...22)).dropFirst().first,
                       "Yarın akşam hava çoğunlukla yağışlı görünüyor; şemsiyeni al.")
        XCTAssertEqual(ask("Şemsiye lazım mı?", 14, rainy(14, day: 0, 15...23)).dropFirst().first,
                       "Önümüzdeki saatlerde hava çoğunlukla yağışlı görünüyor; şemsiyeni al.")
    }

    /// Rain that goes on after the last asked hour is not said to end there.
    func testTheRainIsFollowedPastTheAskedHours() {
        var falling = rainy(22, day: 0, 20...29)
        falling.current.condition = .rain
        XCTAssertEqual(ask("Yağmur ne zaman duracak?", 22, falling).first, "Şu an yağmur var ve yaklaşık 8 saat daha sürebilir.")
        XCTAssertEqual(ask("Akşam yağmur var mı?", 15, rainy(15, day: 0, 20...29)).first,
                       "Bu akşam yağmur bekleniyor, yaklaşık 10 saat sürebilir.")
    }

    /// "Güneşli mi?" about today or a part of a day is answered with the sky.
    func testTheSkyIsToldWhenItIsAskedAbout() {
        check(10, .sunny, "Bugün hava güneşli mi?", ["Bugün hava güneşli görünüyor.", "Yağış beklenmiyor."])
        check(10, .sunny, "Bu gece hava açık mı?", ["Bu gece hava açık görünüyor.", "Yağış beklenmiyor."])
        check(10, .cloudy, "Yarın öğlen hava güneşli mi?", ["Yarın öğle saatlerinde hava bulutlu görünüyor.", "Yağış beklenmiyor."])
    }

    /// The hour after midnight of the last forecast day has no forecast: the day's values are not that hour's.
    func testAnHourPastTheForecastHasNoData() {
        var s = snapshot(15, .cloudy)
        s.daily = Array(s.daily.prefix(2))
        s.hourly = s.hourly.filter { $0.time < TestClock.date(hour: 0).addingTimeInterval(2 * 86_400) }
        for text in ["Yarın gece saat 2'de hava nasıl?", "Yarın gece saat 2'de yağmur var mı?", "Yarın gece saat 2'de rüzgâr nasıl?"] {
            XCTAssertEqual(ask(text, 15, s), ["Yarın gece saat 02.00 için bu bilgiye ait tahmin verisi yok."], text)
        }
    }

    /// A night runs into the next day: its small hours are that night's, whichever day was named.
    func testTheNightGoesOnAfterMidnight() {
        func first(_ text: String, _ hour: Int, _ s: WeatherSnapshot) -> String? { ask(text, hour, s).first }
        XCTAssertEqual(first("Bu gece yağmur var mı?", 20, rainy(20, day: 1, 2...4)), "Bu gece yağmur bekleniyor, yaklaşık 3 saat sürebilir.")
        XCTAssertEqual(first("Yarın sabaha kadar yağmur var mı?", 20, rainy(20, day: 1, 2...4)),
                       "Bu gece saat 02.00 civarında yağmur bekleniyor, yaklaşık 3 saat sürebilir.")
        XCTAssertEqual(first("Yarın gece saat 2'de yağmur var mı?", 20, rainy(20, day: 2, 2...2)),
                       "Yarın gece saat 02.00 civarında yağmur bekleniyor.")
        XCTAssertEqual(first("Yarın gece saat 2'de yağmur var mı?", 20, rainy(20, day: 1, 2...2)),
                       "Yarın gece saat 02.00 civarında yağış beklenmiyor.")
        XCTAssertEqual(first("Yarın sabah saat 5'te yağmur var mı?", 20, rainy(20, day: 1, 5...5)),
                       "Yarın saat 05.00 civarında yağmur bekleniyor.")
        // At three in the morning "bu gece" is the night still going on; two o'clock is the next one's.
        XCTAssertEqual(first("Bu gece yağmur var mı?", 3, rainy(3, day: 0, 21...23)), "Bu gece yağış beklenmiyor.")
        XCTAssertEqual(first("Gece saat 2'de yağmur var mı?", 3, rainy(3, day: 1, 2...2)), "Pazar saat 02.00 civarında yağmur bekleniyor.")
        // The rain before the evening is told.
        XCTAssertEqual(first("Akşama kadar yağmur yağacak mı?", 10, rainy(10, day: 0, 14...16)),
                       "Bugün saat 14.00 civarında yağmur bekleniyor, yaklaşık 3 saat sürebilir.")
        // The morning named is this one, not the coming night.
        check(9, .cloudy, "Bu sabah saat 5'te yağmur var mı?",
              ["Saat 05.00 geride kaldı, günün kalanına bakıyorum.", "Bugün yağış beklenmiyor."])
    }

    /// Sun, sunscreen and wind do not take over the hour asked before.
    func testAnswersThatAreNotAboutTheHour() {
        func follow(_ hour: Int, _ s: WeatherSnapshot, _ texts: String...) -> [String] {
            var talk = ConversationManager()
            let now = TestClock.date(hour: hour)
            return texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: s, now: now).sentences }.last ?? []
        }
        let sunny = snapshot(12, .sunny)
        XCTAssertEqual(follow(12, sunny, "Akşam yağmur var mı?", "Güneş kremi gerekir mi?").first,
                       "Bugün UV indeksi 7 seviyesine çıkıyor; güneş kremi kullanmanı öneririm.")
        XCTAssertEqual(follow(12, sunny, "Gece saat 2'de yağmur var mı?", "Gün batımı saat kaçta?").first,
                       "Bugün İstanbul'da gün doğumu saat 07.00, gün batımı saat 17.30.")
        // Gusts alone make it windy.
        var gusty = snapshot(15, .cloudy)
        var foggy = gusty
        for i in gusty.hourly.indices {
            gusty.hourly[i].windSpeedKmh = 35
            gusty.hourly[i].windGustKmh = 65
            foggy.hourly[i].condition = .fog
        }
        XCTAssertEqual(ask("Akşam dışarı çıkabilir miyim?", 15, gusty).last,
                       "Bu akşam rüzgâr saatte 35 kilometreye kadar çıkabilir, ani esintiler 65 kilometreyi bulabilir. Açık alanlarda dikkatli ol.")
        XCTAssertEqual(ask("Akşam saat 8'de sis var mı?", 15, foggy), ["Bugün saat 20.00 civarında sis bekleniyor."])
        check(15, .cloudy, "Akşam saat 8'de nem kaç?", ["Bugün saat 20.00 için bu bilgiye ait tahmin verisi yok."])
        check(15, .cloudy, "Yarın öğlen nem kaç?", ["Yarın öğle saatleri için bu bilgiye ait tahmin verisi yok."])
    }

    func testAnHourStillAheadIsNotOver() {
        check(15, .cloudy, "Akşam saat 8'de yağmur var mı?", ["Bugün saat 20.00 civarında yağış beklenmiyor."])
        check(20, .cloudy, "Gece saat 11'de yağmur var mı?", ["Bugün saat 23.00 civarında yağış beklenmiyor."])
        check(20, .cloudy, "Gece saat 2'de yağmur var mı?", ["Bu gece saat 02.00 civarında yağış beklenmiyor."])
        check(20, .cloudy, "Gece saat 12'de hava kaç derece?",
              ["Bu gece saat 00.00 civarında İstanbul'da sıcaklık 12 derece, hava bulutlu olacak."])
        check(1, .cloudy, "Gece saat 2'de yağmur var mı?", ["Bu gece saat 02.00 civarında yağış beklenmiyor."])
        check(15, .rainyAfternoon, "Yağmur ne zaman geçecek?",
              ["Şu an yağmur var ve yaklaşık 3 saat daha sürebilir.", "Orta şiddette bir yağış görünüyor.",
               "Gün sonuna kadar toplam yaklaşık 10 milimetre yağış bekleniyor."])
    }

    /// A part only carried over from the question before is dropped once it is over; one still ahead is kept.
    func testAFollowUpDoesNotRepeatThatThePartIsOver() {
        let now = TestClock.date(hour: 20)
        let s = snapshot(20, .rainyAfternoon)
        var talk = ConversationManager()
        let answers = WeatherAnswerEngine()
        func say(_ text: String) -> [String] { answers.answer(talk.interpret(text, now: now), snapshot: s, now: now).sentences }
        XCTAssertEqual(say("Sabah yağmur yağdı mı?").first, "Sabah saatleri geride kaldı, günün kalanına bakıyorum.")
        let next = talk.interpret("Yağmur ne zaman yağacak?", now: now)
        XCTAssertTrue(next.dayPartInherited)
        XCTAssertTrue(answers.needsLongRange(for: next, snapshot: s, now: now))
        XCTAssertEqual(answers.answer(next, snapshot: s, now: now).sentences,
                       ["Bugün yağış beklenmiyor.", "Bir sonraki yağmur ihtimali yarın görünüyor; yağış ihtimali yüzde 80."])
        XCTAssertEqual(say("Şemsiye gerekir mi?").first, "Şemsiyeye gerek yok gibi görünüyor.")
        _ = say("Gece saat 11'de yağmur var mı?")
        XCTAssertEqual(say("Peki sıcaklık?").first,
                       "Bugün saat 23.00 civarında İstanbul'da sıcaklık 18 derece, hava parçalı bulutlu olacak.")
        _ = say("Gece saat 2'de yağmur var mı?")
        XCTAssertEqual(say("Peki sıcaklık?").first,
                       "Bu gece saat 02.00 civarında İstanbul'da sıcaklık 16 derece, hava açık olacak.")
    }

    /// The rain the day's summary names has fallen already, or falls at another hour.
    func testRainAtAnotherHourIsNotPutOnTheAskedOnes() {
        check(19, .rainyAfternoon, "Bugün yağmur var mı?", ["Bugün yağış beklenmiyor."])
        check(19, .rainyAfternoon, "Bugün öğlen yağmur var mı?",
              ["Öğle saatleri geride kaldı, günün kalanına bakıyorum.", "Bugün yağış beklenmiyor."])
        check(9, .rainyAfternoon, "Akşam yağmur var mı?", ["Bu akşam yağış beklenmiyor."])
        check(9, .rainyAfternoon, "Yarın sabah yağmur var mı?", ["Yarın sabah yağış beklenmiyor."])
    }

    /// The day's strongest sun and wind are not the evening's, nor those of what is left of the day.
    func testTheDaysMaximumIsNotThatOfItsParts() {
        check(15, .sunny, "Akşam UV kaç?", ["Bu akşam UV indeksi 1, düşük seviyede."])
        check(20, .sunny, "Bugün öğlen UV kaç?", ["Öğle saatleri geride kaldı.", "Bugünün kalanında UV indeksi 1, düşük seviyede."])
        check(9, .sunny, "Bugün UV kaç?", ["Bugün UV indeksi 7 seviyesine çıkıyor; güneş kremi kullanmanı öneririm."])
        check(9, .sunny, "Yarın UV kaç?", ["Yarın UV indeksi 7 seviyesine çıkıyor; güneş kremi kullanmanı öneririm."])
        check(15, .stormy, "Gece rüzgâr nasıl?",
              ["Bu gece rüzgâr saatte 25 kilometreye kadar çıkabilir, ani esintiler 35 kilometreyi bulabilir."])
        var withoutUV = snapshot(15, .sunny)
        for i in withoutUV.hourly.indices { withoutUV.hourly[i].uvIndex = nil }
        XCTAssertEqual(ask("Bugün UV kaç?", 15, withoutUV),
                       ["Bugün UV indeksi 7 seviyesine çıkıyor; güneş kremi kullanmanı öneririm."])
    }

    /// In the afternoon the difference ahead is the evening's, not the one between morning and midday.
    func testClothesForACoolingEvening() {
        func advice(_ now: Int, _ felt: (Int) -> Double) -> String? {
            var s = snapshot(now, .sunny)
            for i in s.hourly.indices {
                s.hourly[i].temperature = felt(i % 24)
                s.hourly[i].feelsLike = felt(i % 24)
            }
            return ClothingRecommendationEngine().recommend(for: s, now: TestClock.date(hour: now))?.sentences.first
        }
        XCTAssertEqual(advice(15) { $0 <= 14 ? 8 + Double($0) : 22 - Double($0 - 14) * 1.2 },
                       "Bugün akşama doğru hava belirgin şekilde serinleyecek.")
        XCTAssertEqual(advice(5) { $0 <= 14 ? Double($0) * 1.5 : 21 },
                       "Bugün sabahla gün ortası arasında belirgin bir sıcaklık farkı var.")
        // A cold front in the morning, and a summer evening that has begun.
        XCTAssertEqual(advice(6) { $0 <= 8 ? 22 : 12 }, "Bugün gün içinde hava belirgin şekilde serinleyecek.")
        XCTAssertEqual(advice(19) { $0 <= 19 ? 30 : 21 }, "Bugün ilerleyen saatlerde hava belirgin şekilde serinleyecek.")
    }

    /// With no hours at all the day's chance is told as the day's, never as noon's.
    func testWithoutHoursTheChanceIsTheDays() {
        var bare = snapshot(15, .rainyAfternoon)
        bare.hourly = []
        for i in bare.daily.indices { bare.daily[i].precipitationProbability = 60 }
        XCTAssertEqual(ask("Öğlen yağmur var mı?", 15, bare),
                       ["Öğle saatleri geride kaldı.", "Bugün yağış ihtimali yüzde 60. Saatlik ayrıntı henüz yok."])
    }

    /// The hours are the place's own: at 14.00 in Istanbul it is 20.00 in Tokyo.
    func testTheClockOfThePlaceCounts() {
        let now = TestClock.date(hour: 14)
        var tokyo = MockWeatherData.istanbul
        tokyo.name = "Tokyo"
        tokyo.timeZoneIdentifier = "Asia/Tokyo"
        let there = MockWeatherData.snapshot(.cloudy, now: now, place: tokyo)
        XCTAssertEqual(ask("Bugün öğlen yağmur var mı?", 14, there).first, "Öğle saatleri geride kaldı, günün kalanına bakıyorum.")
    }

    /// Of several clauses the one that asks counts: what somebody does at another time is not asked about.
    func testTheTimeOfTheClauseThatAsks() {
        let parts: [(String, DayPart?)] = [
            ("Yarın akşam 7'den gece 12'ye kadar yağmur var mı?", .span(19, 24)),
            ("Akşam 7 ile gece 12 arası yağmur var mı?", .span(19, 24)),
            ("Akşam 8 ile gece 11 arasında yağmur var mı?", .span(20, 23)),
            ("Akşam 10'dan sabah 7'ye kadar yağmur var mı?", .span(22, 31)),
            ("Sabah 9'da çıkıyorum, akşama kadar yağmur yağar mı?", .span(9, 18)),
            ("Saat 2'de pikniğe gideceğiz, akşama kadar yağmur yağar mı?", .span(14, 18)),
            ("Bu gece 11'de yola çıkacağız, sabaha kadar kar yağar mı?", .span(23, 30)),
            ("Akşam 10'da yola çıkıyoruz, sabaha kadar yağmur var mı?", .span(22, 30)),
            ("Yarın saat 6'da yola çıkıyoruz, sabah yağmur var mı?", .morning),
            ("Yarın saat 8'de maç var, akşam yağmur yağar mı?", .evening),
            ("Saat 3'te toplantım var, akşam yağmur yağacak mı?", .evening),
            ("Akşam maç var, gece yağmur yağar mı?", .night),
            ("Sabah şemsiye almadım, akşam yağmur var mı?", .evening),
            ("Sabah hava çok soğuktu, akşam nasıl olacak?", .evening),
            ("Dün gece yağmur yağdı, bugün de yağar mı?", nil),
            ("Bu akşam yola çıkacağız, yarın Ankara'da hava nasıl?", nil),
            ("Akşam yağmur var mı yarın?", .evening),
            ("Sabah çıkıp akşam döneceğim, yağmur var mı?", .span(6, 23)),
            ("Sabah ve akşam yağmur var mı?", .span(6, 23)),
            ("Yarın öğlen mi akşam mı yağmur yağacak?", .span(11, 23)),
            ("Bu akşam ve gece yağmur var mı?", .span(18, 30)),
            ("Gece yağmur yağmış, bugün hava nasıl?", nil),
            ("Dün gece kar yağmış, bugün de yağar mı?", nil),
            ("Yağmur sabah mı yağacak akşam mı?", .span(6, 23)),
            ("Akşam hava nasıl olacak yarın?", .evening),
            ("Sabah 8'de çıkacağım, akşam 6'da döneceğim, şemsiye lazım mı?", .span(8, 19)),
            ("Saat 10'da çıkıp akşam döneceğim, yağmur var mı?", .span(10, 23)),
            ("Sabah 8'de çıkıyorum, akşam yağmur var mı?", .evening),
            ("Saat 8'de hava nasıl olacak akşam?", .hour(20)),
            ("Yarın akşam düğüne gidiyoruz, saat 7'de çıkacağız, yağmur var mı?", .hour(19)),
            ("Bu akşam maç var, saat 8'de evden çıkacağız, hava nasıl?", .hour(20)),
            ("Oğlum sabah okula gidiyor, saat 3'te çıkıyor, yağmur var mı?", .hour(15)),
            ("Sabah işe gidiyorum, saat 5'te yağmur var mı?", .hour(17)),
            ("Saat 8'de yağmur var mı akşam?", .hour(20)),
        ]
        for (text, part) in parts { XCTAssertEqual(WeatherQueryParser().parse(text).dayPart, part, text) }
        XCTAssertEqual(WeatherQueryParser().parse("Dün gece yağmur yağdı, bugün de yağar mı?").date, .today)
        XCTAssertEqual(WeatherQueryParser().parse("Bu akşam yola çıkacağız, yarın Ankara'da hava nasıl?").date, .tomorrow)
    }

    /// "Saat 8'de" in the afternoon is the evening's eight, and in the evening "sabah" is tomorrow's.
    func testTheNextHourOrMorningThatIsMeant() {
        check(15, .cloudy, "Saat 8'de yağmur var mı?", ["Bugün saat 20.00 civarında yağış beklenmiyor."])
        check(20, .cloudy, "Saat 8'de yağmur var mı?", ["Bugün saat 20.00 civarında yağış beklenmiyor."])
        check(21, .cloudy, "Saat 8'de yağmur var mı?", ["Yarın saat 08.00 civarında yağış beklenmiyor."])
        check(7, .cloudy, "Saat 8'de yağmur var mı?", ["Bugün saat 08.00 civarında yağış beklenmiyor."])
        check(20, .cloudy, "Sabah yağmur var mı?", ["Yarın sabah yağış beklenmiyor."])
        check(20, .cloudy, "Sabah 8'de yağmur var mı?", ["Yarın saat 08.00 civarında yağış beklenmiyor."])
        for text in ["Bu sabah yağmur var mı?", "Sabah yağmur yağdı mı?"] {
            XCTAssertEqual(ask(text, 20, snapshot(20, .cloudy)).first, "Sabah saatleri geride kaldı, günün kalanına bakıyorum.", text)
        }
        check(17, .cloudy, "Sabah yağmur var mı?", ["Sabah saatleri geride kaldı, günün kalanına bakıyorum.", "Bugün yağış beklenmiyor."])
        // What has been is asked about: not the next morning.
        for text in ["Sabah kaç dereceydi?", "Sabah yağmur yağmış mı?", "Yağmur yağdı mı sabah?"] {
            XCTAssertTrue(ask(text, 20, snapshot(20, .cloudy))[0].hasPrefix("Sabah saatleri geride kaldı"), text)
        }
        XCTAssertTrue(ask("Saat 9'da kaç dereceydi?", 15, snapshot(15, .cloudy))[0].hasPrefix("Saat 09.00 geride kaldı"))
        check(20, .cloudy, "Dün yağmur yağdı, sabah da yağar mı?", ["Yarın sabah yağış beklenmiyor."])
    }

    /// Asked in the evening, a span or a plan that begins in the morning is tomorrow's too.
    func testAPlanThatBeginsInTheMorning() {
        let evening = rainy(21, day: 1, 10...16)
        for text in ["Sabah çıkıp akşam döneceğim, yağmur var mı?", "Sabah 9'dan sonra yağmur var mı?", "Sabah 9'dan akşam 6'ya kadar yağmur var mı?",
                     "Sabah 8'de çıkacağım, akşam 6'da döneceğim, yağmur var mı?"] {
            XCTAssertEqual(ask(text, 21, evening).first, "Yarın saat 10.00 civarında yağmur bekleniyor, yaklaşık 7 saat sürebilir.", text)
        }
        XCTAssertEqual(ask("Sabah 6'ya kadar yağmur yağar mı?", 21, rainy(21, day: 1, 2...3)).first, "Bu gece saat 02.00 civarında yağmur bekleniyor, yaklaşık 2 saat sürebilir.")
        XCTAssertEqual(ask("Bu sabahtan beri yağıyor, akşama kadar yağmur var mı?", 21, evening).first, "Yarın saat 10.00 civarında yağmur bekleniyor, yaklaşık 7 saat sürebilir.")
        XCTAssertEqual(ask("Sabah 8'de çıkacağım, akşam 6'da döneceğim, şemsiye lazım mı?", 7, rainy(7, day: 0, 17...19)).first,
                       "Evet, şemsiye almanı öneririm.")
        var talk = ConversationManager()
        let now = TestClock.date(hour: 21)
        _ = talk.interpret("Sabah 9'dan sonra yağmur var mı?", now: now)
        XCTAssertEqual(WeatherAnswerEngine().answer(talk.interpret("Peki şemsiye lazım mı?", now: now), snapshot: evening, now: now).sentences.first,
                       "Evet, şemsiye almanı öneririm.")
    }

    /// A day that is mostly wet is not called sunny, a cloudy one that clears up is told, and a night has no sun.
    func testTheSkyOfAChangingDay() {
        func sky(_ text: String, _ hour: Int, _ s: WeatherSnapshot) -> [String] { ask(text, hour, s) }
        var wet = snapshot(9, .sunny)
        for i in wet.hourly.indices where (10...17).contains(i % 24) {
            wet.hourly[i].condition = .rain
            wet.hourly[i].precipitationProbability = 80
            wet.hourly[i].precipitationMm = 1
        }
        XCTAssertEqual(sky("Bugün hava güneşli mi?", 9, wet).first, "Bugün hava çoğunlukla yağışlı görünüyor.")
        var clearing = snapshot(9, .cloudy)
        for i in clearing.hourly.indices where (15...17).contains(i % 24) { clearing.hourly[i].condition = .clear }
        XCTAssertEqual(sky("Bugün hava açılacak mı?", 9, clearing),
                       ["Bugün hava bulutlu görünüyor.", "Saat 15.00 civarında hava açılacak gibi görünüyor.", "Yağış beklenmiyor."])
        var sunnyNow = snapshot(10, .cloudy)
        for i in sunnyNow.hourly.indices where (15...17).contains(i % 24) { sunnyNow.hourly[i].condition = .clear }
        sunnyNow.current.condition = .clear
        XCTAssertEqual(sky("Bugün hava güneşli mi?", 10, sunnyNow), ["Bugün hava bulutlu görünüyor.", "Yağış beklenmiyor."])
        var summer = snapshot(20, .sunny)
        for i in summer.daily.indices { summer.daily[i].sunrise = summer.daily[i].date.addingTimeInterval(4.75 * 3600) }
        XCTAssertEqual(sky("Bu gece hava açık mı?", 20, summer).first, "Bu gece hava açık görünüyor.")
    }

    /// "Ne zaman duracak?" and "Ne zaman başlayacak?" look past the part asked before when it has no answer to them.
    func testTheTimeOfTheRainIsNotLimitedToThePartAskedBefore() {
        func follow(_ hour: Int, _ s: WeatherSnapshot, _ texts: String...) -> String? {
            var talk = ConversationManager()
            let now = TestClock.date(hour: hour)
            return texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: s, now: now).sentences }.last?.first
        }
        var falling = rainy(14, day: 0, 13...16)
        falling.current.condition = .rain
        XCTAssertEqual(follow(14, falling, "Akşam yağmur var mı?", "Yağmur ne zaman duracak?"),
                       "Şu an yağmur var ve yaklaşık 3 saat daha sürebilir.")
        XCTAssertEqual(follow(10, rainy(10, day: 0, 14...16), "Akşam yağmur var mı?", "Yağmur ne zaman başlayacak?"),
                       "Bugün saat 14.00 civarında yağmur bekleniyor, yaklaşık 3 saat sürebilir.")
        XCTAssertEqual(follow(10, rainy(10, day: 0, 19...20), "Akşam yağmur var mı?", "Yağmur ne zaman başlayacak?"),
                       "Bu akşam saat 19.00 civarında yağmur bekleniyor, yaklaşık 2 saat sürebilir.")
    }
}
