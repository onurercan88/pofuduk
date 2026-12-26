import XCTest
@testable import PofudukCore

/// The hours and the days a question asks about, however they are said, and how they are answered.
final class QuestionTimeTests: XCTestCase {
    private func parsed(_ text: String) -> WeatherIntent { WeatherQueryParser().parse(text) }

    private func snapshot(_ hour: Int, _ scenario: MockWeatherData.Scenario = .cloudy) -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(scenario, now: TestClock.date(hour: hour))
        s.source = .openMeteo
        return s
    }

    /// Sets the condition of the hours counted from today's midnight; rain and snow are likely, 1 mm an hour.
    private func with(_ condition: WeatherCondition, _ hours: ClosedRange<Int>..., in snapshot: WeatherSnapshot) -> WeatherSnapshot {
        var s = snapshot
        let start = TestClock.date(hour: 0)
        for i in s.hourly.indices {
            let hour = Int((s.hourly[i].time.timeIntervalSince(start) / 3600).rounded(.down))
            guard hours.contains(where: { $0.contains(hour) }) else { continue }
            s.hourly[i].condition = condition
            guard condition.isPrecipitation else { continue }
            s.hourly[i].precipitationProbability = 80
            s.hourly[i].precipitationMm = 1
        }
        return s
    }

    /// The answer to the last of the questions.
    private func ask(_ texts: String..., at hour: Int, minute: Int = 0, _ snapshot: WeatherSnapshot) -> [String] {
        let now = TestClock.date(hour: hour, minute: minute)
        var talk = ConversationManager()
        return texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: snapshot, now: now).sentences }.last ?? []
    }

    // MARK: - What is asked

    func testTheHoursHoweverTheyAreSaid() {
        let parts: [(String, DayPart?)] = [
            ("saat 4 ten 8 e kadar dışarıdayız şemsiye lazım mı", .span(16, 20)),
            ("8'den 11'e kadar yağmur yağar mı?", .span(8, 11)),
            ("Yarın 9-18 arası yağmur var mı?", .span(9, 18)),
            ("22.00 ile 06.00 arası yolda olacağım, yağmur var mı?", .span(22, 30)),
            ("5'te işten çıkacağım, yağmur var mı?", .hour(17)),
            ("Yarın 7'de yağmur var mı?", .hour(7)),
            ("Akşam 7 veya 8 gibi yağmur var mı?", .span(19, 21)),
            ("Akşam 7-8 gibi yağmur var mı?", .span(19, 21)),
            ("Akşam 7 ya da 8'de yağmur var mı?", .span(19, 21)),
            ("Akşam üstü 4'te yağmur var mı?", .hour(16)),
            ("Yarın ikindi yağmur var mı?", .afternoon),
            ("Sabah olmadan yağar mı?", .span(0, 6)),
            ("Öğleden sonraya kadar yağmur yağar mı?", .span(0, 12)),
            ("10-15 dakikaya çıkıyorum, şemsiye alayım mı?", nil),
            ("Yarın 10 veya 15 derece olur mu?", nil),
            ("Yarın sıcaklık 10-15 derece arasında mı olacak?", nil),
            ("Yarın 9'dan 5'e çalışıyorum, yağmur var mı?", .span(9, 17)),
            ("Akşamüstü yağmur var mı?", .span(16, 19)),
            ("Akşam üzeri 5'te yağmur var mı?", .hour(17)),
            ("İkindiden sonra yağmur var mı?", .span(16, 24)),
            ("Akşamüstüne kadar yağmur var mı?", .span(0, 17)),
            ("Gece yarısı yağmur var mı?", .span(23, 26)),
            ("Yarın sabahın 3'ünde yola çıkacağım, yağmur var mı?", .hour(3)),
            ("Yarın hava 10'a kadar çıkar mı?", nil),
            ("Yarın hava 5'ten 10'a çıkar mı?", nil),
            ("Sabah 8.20'de evden çıkacağım, yağmur var mı?", .hour(8)),
            ("Yarın 14.20'de uçağım var, hava nasıl?", .hour(14)),
            ("Sıcaklık 12.50 derece mi?", nil),
        ]
        for (text, part) in parts { XCTAssertEqual(parsed(text).dayPart, part, text) }
    }

    /// What people do or did at another time is not asked about; what begins and ends is asked about as a whole.
    func testTheClauseThatAsks() {
        let parts: [(String, DayPart?)] = [
            ("sabah 8de çıkıcam akşam 6da dönücem şemsiye lazım mı", .span(8, 19)),
            ("Akşam 6'da maç var, saat 8'de biter, yağmur yağar mı?", .span(18, 21)),
            ("Akşam 7'de maç başlıyor, saat 9'da yağmur yağar mı?", .hour(21)),
            ("Akşam ne giyeyim, sabah çok üşüdüm", .evening),
            ("Sabah hava soğukmuş, akşam nasıl olacak?", .evening),
            ("Sabah yağmur yağar mı, dün çok ıslandım", .morning),
            ("Yağmur ne zaman biter?", nil),
            ("Sabah ne giyeyim, bugün çok üşüdüm", .morning),
            // One sets out now, or for what comes at the first hour.
            ("Şimdi çıkıyorum, 13'te dönerim, şemsiye alayım mı?", .span(0, 14)),
            ("Akşam 8'de maç var, 6'da çıkacağım, yağmur var mı?", .span(18, 21)),
            ("Akşam 7'de düğün var, 5'te hazır olmamız lazım, yağmur var mı?", .span(17, 20)),
            ("Yarın 8'de okula bırakıp 15'te alacağım, şemsiye lazım mı?", .span(8, 16)),
            ("Akşam dışarı çıkıp gece yarısı eve döneceğim, yağmur var mı?", .span(18, 24)),
        ]
        for (text, part) in parts { XCTAssertEqual(parsed(text).dayPart, part, text) }
    }

    func testTheDayOfTheClauseThatAsks() {
        let times: [(String, DateReference?, DayPart?)] = [
            ("Akşam 7'de maçım var yarın, yağmur yağar mı?", .tomorrow, .hour(19)),
            ("Yarın uçağım var, bu akşam yağar mı?", .today, .evening),
            ("Cuma pikniğe gideceğiz, yarın hava nasıl?", .tomorrow, nil),
            ("Bugün hava güzeldi, Cuma nasıl olacak?", .weekday(6), nil),
            ("Bu akşam yola çıkıyorum, yarın sabah hava nasıl?", .tomorrow, .morning),
            // Through one night: counted from today.
            ("Bu akşam 8'de çıkıyorum, yarın sabah 6'da döneceğim, yağmur var mı?", .today, .span(20, 31)),
            ("Bu akşam ya da yarın sabah yağar mı?", .today, .span(18, 33)),
            ("Yarına kadar yağar mı?", .today, .span(0, 30)),
            ("Yarın akşam yola çıkıyorum, sabaha kadar yağmur yağar mı?", .tomorrow, .span(18, 30)),
            ("Yarın gece kar yağar mı, sabaha kadar sürer mi?", .tomorrow, .night),
            ("Yarın akşama kadar yağar mı?", .today, .span(0, 42)),
            ("Yarın akşama kadar tarladayım, yağar mı?", .tomorrow, .span(0, 18)),
            ("Bu akşam ve yarın öğlen yağar mı?", .today, .span(18, 39)),
            ("Yarın akşam ve cuma sabah yağar mı?", .tomorrow, .span(18, 33)),
            ("Cuma sabah 9'dan cumartesi akşam 6'ya kadar yağar mı?", .weekday(6), .span(9, 42)),
            // What it is compared with is not the day asked about.
            ("Bugün gibi mi olacak yarın hava?", .tomorrow, nil),
            ("Yarın bugünden sıcak mı olacak?", .tomorrow, nil),
        ]
        for (text, date, part) in times {
            XCTAssertEqual(parsed(text).date, date, text)
            XCTAssertEqual(parsed(text).dayPart, part, text)
        }
    }

    func testSeveralDays() {
        let friday = DayBound(.weekday(6)), sunday = DayBound(.weekday(1))
        let dates: [(String, DateReference?)] = [
            ("Cumaya kadar yağmur var mı?", .days(from: nil, to: friday)),
            ("Cuma akşamına kadar yağar mı?", .days(from: nil, to: friday)),
            ("Cumadan önce yağar mı?", .days(from: nil, to: DayBound(.weekday(6), isIncluded: false))),
            ("Hafta sonuna kadar yağmur var mı?", .days(from: nil, to: DayBound(.weekend, isIncluded: false))),
            ("Perşembeden sonra kar var mı?", .days(from: DayBound(.weekday(5), isIncluded: false), to: nil)),
            ("Yarından itibaren yağmur var mı?", .days(from: DayBound(.tomorrow), to: nil)),
            ("Cumadan pazara kadar yağar mı?", .days(from: friday, to: sunday)),
            ("Cuma ile pazar arası hava nasıl?", .days(from: friday, to: sunday)),
            ("Cuma gidiyorum, pazar dönüyorum, hava nasıl?", .days(from: friday, to: sunday)),
            ("Cuma gidip pazar döneceğim, hava nasıl?", .days(from: friday, to: sunday)),
            ("Pazartesiden beri yağıyor, yarın da yağar mı?", .tomorrow),
            ("Haftaya cuma hava nasıl?", .weekdayNextWeek(6)),
            ("Gelecek hafta cuma hava nasıl?", .weekdayNextWeek(6)),
            ("Haftaya bugün hava nasıl?", .inDays(7)),
            ("Haftaya cumaya kadar yağmur var mı?", .days(from: nil, to: DayBound(.weekdayNextWeek(6)))),
            ("Cuma akşam 10'dan pazar sabah 10'a kadar yağar mı?", .days(from: friday, to: sunday)),
            ("Cumadan pazara hava nasıl?", .days(from: friday, to: sunday)),
            ("Bu öğleden sonra yağar mı?", .today),
            ("İki gün sonra hava nasıl?", .inDays(2)),
            ("Bir hafta sonra hava nasıl?", .inDays(7)),
            ("On beş gün sonra hava nasıl?", .inDays(15)),
        ]
        for (text, date) in dates { XCTAssertEqual(parsed(text).date, date, text) }
    }

    /// Two days are told one after the other, more of them together.
    func testDaysToChooseFrom() {
        let friday = DateReference.weekday(6), saturday = DateReference.weekday(7), sunday = DateReference.weekday(1)
        let dates: [(String, DateReference?, DayPart?)] = [
            ("Bugün ve yarın yağmur var mı?", .both(.today, .tomorrow), nil),
            ("Cumartesi pazar yağmur var mı?", .both(saturday, sunday), nil),
            ("Cuma mı pazar mı yağacak?", .both(friday, sunday), nil),
            ("Yarın mı hafta sonu mu yağacak?", .both(.tomorrow, .weekend), nil),
            ("Cuma mı cumartesi mi pazar mı yağacak?", .days(from: DayBound(friday), to: DayBound(sunday)), nil),
            ("Yarın, cuma ve cumartesi yağmur var mı?", .days(from: DayBound(.tomorrow), to: DayBound(saturday)), nil),
            ("Haftaya cuma ve cumartesi yağmur var mı?", .both(.weekdayNextWeek(6), .weekdayNextWeek(7)), nil),
            // The time is that of both days, or of neither.
            ("Cuma ve cumartesi akşamı yağmur var mı?", .both(friday, saturday), .evening),
            ("Bu akşam mı yarın akşam mı yağar?", .both(.today, .tomorrow), .evening),
            ("Akşam cuma mı cumartesi mi yağar?", .both(friday, saturday), .evening),
            ("Bu akşam ve yarın yağmur var mı?", .both(.today, .tomorrow), nil),
            ("Cuma sabah mı cumartesi akşam mı yağar?", .both(friday, saturday), nil),
        ]
        for (text, date, part) in dates {
            XCTAssertEqual(parsed(text).date, date, text)
            XCTAssertEqual(parsed(text).dayPart, part, text)
        }
    }

    /// Days by their numbers; "18.10'da" is ten past six in the evening.
    func testWrittenDates() {
        func day(_ day: Int, _ month: Int? = 11) -> DateReference { .calendarDay(month: month, day: day) }
        func days(_ from: Int, _ to: Int, _ month: Int? = 11) -> DateReference { .days(from: DayBound(day(from, month)), to: DayBound(day(to, month))) }
        let dates: [(String, DateReference?)] = [
            ("13-15 Kasım arasında yağmur var mı?", days(13, 15)),
            ("13 Kasım - 15 Kasım hava nasıl?", days(13, 15)),
            ("15 Kasım'dan 18 Kasım'a kadar yağmur var mı?", days(15, 18)),
            ("Ayın 13'ünden 15'ine kadar yağmur var mı?", days(13, 15, nil)),
            ("13'ü ile 15'i arası yağmur var mı?", days(13, 15, nil)),
            ("Ayın 15'ine kadar yağmur var mı?", .days(from: nil, to: DayBound(day(15, nil)))),
            ("13 ve 15 Kasım yağmur var mı?", .both(day(13), day(15))),
            ("13.11'de yağmur var mı?", day(13)),
            ("14/11 yağmur var mı?", day(14)),
            ("5.11.2026'da hava nasıldı?", day(5)),
            ("18.10'da trenim var, yağmur var mı?", nil),
            ("Saat 13.11'de yağmur var mı?", nil),
        ]
        for (text, date) in dates { XCTAssertEqual(parsed(text).date, date, text) }
        XCTAssertEqual(parsed("18.10'da trenim var, yağmur var mı?").dayPart, .hour(18))
        XCTAssertEqual(parsed("Bu ayın 14'ünde düğün var, yağmur var mı?").dayPart, nil)
    }

    /// The weather of a week is the long-range report's; a question about its rain is about its days.
    func testTheWeek() {
        let nextWeek = DateReference.days(from: DayBound(.weekdayNextWeek(2)), to: DayBound(.weekdayNextWeek(1)))
        let questions: [(String, WeatherTopic, DateReference?)] = [
            ("Bu hafta yağmur var mı?", .rain, .days(from: nil, to: DayBound(.weekday(1)))),
            ("Hafta içi yağmur var mı?", .rain, .days(from: nil, to: DayBound(.weekday(6)))),
            ("Gelecek hafta yağmur var mı?", .rain, nextWeek),
            ("Haftaya şemsiye lazım mı?", .umbrella, nextWeek),
            ("Haftaya kadar yağmur var mı?", .rain, .days(from: nil, to: DayBound(.inDays(7)))),
            ("Önümüzdeki 3 gün yağmur var mı?", .rain, .days(from: nil, to: DayBound(.inDays(3)))),
            ("Bu hafta hangi gün yağmur yağacak?", .rainTiming, .days(from: nil, to: DayBound(.weekday(1)))),
            ("Bu hafta kar var mı?", .snow, nil),
            ("Bu hafta hava nasıl?", .longRange, nil),
            ("10 günlük hava durumu", .longRange, nil),
        ]
        for (text, topic, date) in questions {
            XCTAssertEqual(parsed(text).topic, topic, text)
            XCTAssertEqual(parsed(text).date, date, text)
        }
    }

    func testTheDaysOnTheCalendar() {
        let istanbul = MockWeatherData.istanbul.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = istanbul
        func days(_ date: DateReference, on day: Int) -> [Int] {
            let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 15))!
            return ForecastDateResolver().days(for: date, now: now, timeZone: istanbul).map { calendar.component(.day, from: $0) }
        }
        let friday = DayBound(.weekday(6))
        // The 11th is a Wednesday, the 13th a Friday, the 15th a Sunday.
        XCTAssertEqual(days(.weekdayNextWeek(6), on: 11), [20])
        XCTAssertEqual(days(.weekdayNextWeek(6), on: 15), [20])
        XCTAssertEqual(days(.weekdayNextWeek(1), on: 11), [22])
        XCTAssertEqual(days(.days(from: nil, to: friday), on: 11), [11, 12, 13])
        XCTAssertEqual(days(.days(from: nil, to: friday), on: 13), Array(13...20))
        XCTAssertEqual(days(.days(from: nil, to: DayBound(.weekday(6), isIncluded: false)), on: 11), [11, 12])
        XCTAssertEqual(days(.days(from: friday, to: DayBound(.weekday(3))), on: 11), Array(13...17))
        XCTAssertEqual(days(.days(from: DayBound(.weekday(5), isIncluded: false), to: nil), on: 11).first, 13)
        // "Perşembeden önce" said on a Wednesday leaves only that day.
        XCTAssertEqual(days(.days(from: nil, to: DayBound(.weekday(5), isIncluded: false)), on: 11), [11])
        XCTAssertEqual(days(.both(.weekday(6), .weekday(1)), on: 11), [13, 15])
        XCTAssertEqual(days(.both(.weekday(7), .weekday(1)), on: 15), [21, 22])
        XCTAssertEqual(days(.both(.tomorrow, .weekend), on: 13), [14, 15])
        func dates(_ from: Int, _ to: Int) -> DateReference {
            .days(from: DayBound(.calendarDay(month: 11, day: from)), to: DayBound(.calendarDay(month: 11, day: to)))
        }
        XCTAssertEqual(days(dates(13, 15), on: 14), [14, 15])
        XCTAssertEqual(days(dates(1, 5), on: 11), [])
    }

    func testPlacesAndThingsThatLookLikeThePast() {
        for word in ["altin", "kalamis", "artemis", "almus", "oltu", "nobeti"] { XCTAssertFalse(QuestionWords(word).isPast(0), word) }
        for word in ["yagdi", "yagmis", "islandik", "usudum", "soguktu", "yagiyordu"] { XCTAssertTrue(QuestionWords(word).isPast(0), word) }
    }

    // MARK: - How it is answered

    /// The clock shows the hour twice a day, and a part of the day that is over comes again tomorrow.
    func testTheNextTimeIsMeant() {
        let answers: [(Int, String, String)] = [
            (20, "Saat 5'te çıkacağım, yağmur yağar mı?", "Yarın saat 17.00 civarında yağış beklenmiyor."),
            (22, "Saat 2'de yola çıkacağım, yağmur var mı?", "Bu gece saat 02.00 civarında yağış beklenmiyor."),
            (22, "Saat 6'da yağmur var mı?", "Yarın saat 06.00 civarında yağış beklenmiyor."),
            (11, "Saat 8'e kadar yağmur var mı?", "Bugün saat 20.00'ye kadar yağış beklenmiyor."),
            (21, "Saat 2'ye kadar yağmur var mı?", "Bu gece saat 02.00'ye kadar yağış beklenmiyor."),
            (15, "Sabah uçağım var, yağmur yağacak mı?", "Yarın sabah yağış beklenmiyor."),
            (20, "Öğlen yağmur var mı?", "Yarın öğle saatlerinde yağış beklenmiyor."),
            (20, "Sabaha kadar yağmur yağar mı?", "Sabaha kadar yağış beklenmiyor."),
            (12, "Sabah 8'de çıkacağım, akşam 6'da döneceğim, yağmur var mı?", "Yarın saat 08.00 ile 19.00 arasında yağış beklenmiyor."),
            (20, "Gece yarısından sonra yağmur var mı?", "Bu gece yarısından sonra yağış beklenmiyor."),
            (20, "Gece yarısı çıkacağım, sabah 8'de döneceğim, yağmur var mı?", "Bu gece saat 00.00 ile yarın saat 09.00 arasında yağış beklenmiyor."),
            (22, "Saat 2'de yola çıkacağız, akşama kadar yağmur yağar mı?", "Yarın saat 14.00 ile 18.00 arasında yağış beklenmiyor."),
            (20, "Saat 10'da çıkıyorum, sabaha kadar yağmur yağar mı?", "Bu gece saat 22.00 ile 06.00 arasında yağış beklenmiyor."),
        ]
        for (hour, text, answer) in answers { XCTAssertEqual(ask(text, at: hour, snapshot(hour)).first, answer, "\(hour) \(text)") }
    }

    /// The clock at ten past: what was meant is still to come, goes on, or is over.
    func testWhatIsStillToCome() {
        let answers: [(Int, String, String)] = [
            (8, "8 buçukta okula gidiyoruz, yağmur var mı?", "Bugün saat 08.00 civarında yağış beklenmiyor."),
            (18, "Akşama kadar yağmur yağar mı?", "Bu akşam yağış beklenmiyor."),
            (21, "Akşama kadar yağmur yağar mı?", "Yarın akşama kadar yağış beklenmiyor."),
            (20, "9'dan 5'e kadar çalışıyorum, yağmur var mı?", "Yarın saat 09.00 ile 17.00 arasında yağış beklenmiyor."),
            (14, "3 saat sonra yağmur var mı?", "Bugün saat 17.00 civarında yağış beklenmiyor."),
            (14, "Bir buçuk saat sonra yağmur var mı?", "Bugün saat 15.00 civarında yağış beklenmiyor."),
            (23, "3 saat sonra yağmur var mı?", "Bu gece saat 02.00 civarında yağış beklenmiyor."),
            (22, "10 saat sonra yağmur var mı?", "Yarın saat 08.00 civarında yağış beklenmiyor."),
            // Past midnight "yarın" may be either day.
            (0, "Yarın 7'de okul var, yağmur var mı?", "Pazar saat 07.00 civarında yağış beklenmiyor."),
        ]
        for (hour, text, answer) in answers { XCTAssertEqual(ask(text, at: hour, minute: 10, snapshot(hour)).first, answer, "\(hour) \(text)") }
    }

    /// The clothes and the "ne zaman" answers call the next day what the others do.
    func testPastMidnightEveryAnswerNamesTheNextDay() {
        for (hour, day, inside) in [(0, "Pazar", "Pazar günü"), (5, "Pazar", "Pazar günü"), (6, "Yarın", "yarın"), (15, "Yarın", "yarın")] {
            let s = with(.thunderstorm, 38...40, in: snapshot(hour))
            let clothes = ask("Yarın ne giysem?", at: hour, minute: 10, s).joined(separator: " ")
            XCTAssertTrue(clothes.hasPrefix(day + " "), "\(hour) \(clothes)")
            XCTAssertEqual(clothes.lowercased().contains("yarın"), day == "Yarın", "\(hour) \(clothes)")
            let showers = with(.rain, 33...33, 36...36, 39...39, 42...42, in: snapshot(hour))
            let umbrella = ask("Yarın ne giysem?", at: hour, minute: 10, showers).joined(separator: " ")
            XCTAssertTrue(umbrella.contains("ilki \(day == "Yarın" ? "yarın" : day) saat 09.00"), "\(hour) \(umbrella)")
            XCTAssertEqual(ask("Ne zaman gök gürler?", at: hour, minute: 10, s).first,
                           "İlk gök gürültülü sağanak ihtimali \(inside) görünüyor; yağış ihtimali yüzde 80.", "\(hour)")
        }
    }

    /// An hour the night going on has passed is the next day's, and so is the same hour a day later.
    func testPastMidnightTheHoursOfTheNextNight() {
        let answers: [(Int, String, String)] = [
            (1, "Gece 12'de yağmur var mı?", "Pazar saat 00.00 civarında yağış beklenmiyor."),
            (3, "Bu gece saat 2'de yağmur var mı?", "Pazar saat 02.00 civarında yağış beklenmiyor."),
            (1, "Gece 2'de yağmur var mı?", "Bu gece saat 02.00 civarında yağış beklenmiyor."),
            (3, "24 saat sonra yağmur var mı?", "Pazar saat 03.00 civarında yağmur bekleniyor."),
            (5, "20 saat sonra yağmur var mı?", "Pazar saat 01.00 civarında yağış beklenmiyor."),
            (3, "20 saat sonra yağmur var mı?", "Bugün saat 23.00 civarında yağış beklenmiyor."),
            (22, "4 saat sonra yağmur var mı?", "Bu gece saat 02.00 civarında yağış beklenmiyor."),
            (15, "24 saat sonra yağmur var mı?", "Yarın saat 15.00 civarında yağış beklenmiyor."),
        ]
        for (hour, text, answer) in answers {
            XCTAssertEqual(ask(text, at: hour, minute: 10, with(.rain, 27...27, in: snapshot(hour))).first, answer, "\(hour) \(text)")
        }
    }

    /// Snow falls on Monday from midnight to six, 48 to 53 hours after Saturday began.
    func testMoreThanADayFromNow() {
        let answers: [(Int, String, String)] = [
            (3, "48 saat sonra kar var mı?", "Pazartesi saat 03.00 civarında kar bekleniyor."),
            (15, "36 saat sonra kar var mı?", "Pazartesi saat 03.00 civarında kar bekleniyor."),
            (15, "30 saat sonra yağmur var mı?", "Yarın saat 21.00 civarında yağış beklenmiyor."),
        ]
        for (hour, text, answer) in answers {
            XCTAssertEqual(ask(text, at: hour, minute: 10, with(.snow, 48...53, in: snapshot(hour))).first, answer, "\(hour) \(text)")
        }
        XCTAssertEqual(ask("24 saat sonra yağmur var mı?", "Peki 30 saat sonra?", at: 2, minute: 10, with(.rain, 26...26, in: snapshot(2))).first,
                       "Pazar saat 08.00 civarında yağış beklenmiyor.")
    }

    /// "Önümüzdeki 12 saat" goes on past midnight, and no answer is given for hours after it.
    func testTheHoursToCome() {
        let answers: [(Int, String, String)] = [
            (22, "Önümüzdeki 12 saatte yağmur var mı?", "Bu gece saat 03.00 civarında yağmur bekleniyor."),
            (22, "12 saat içinde yağmur yağar mı?", "Bu gece saat 03.00 civarında yağmur bekleniyor."),
            (22, "3 saat içinde yağmur yağar mı?", "Önümüzdeki 3 saatte yağış beklenmiyor."),
            (1, "Önümüzdeki 24 saatte yağmur var mı?", "Önümüzdeki 24 saatte yağış beklenmiyor."),
            (4, "24 saat içinde yağmur yağar mı?", "Pazar saat 03.00 civarında yağmur bekleniyor."),
            (15, "Yarım saat içinde yağmur başlar mı?", "Bugün saat 16.00'ya kadar yağış beklenmiyor."),
        ]
        for (hour, text, answer) in answers {
            XCTAssertEqual(ask(text, at: hour, minute: 10, with(.rain, 27...27, in: snapshot(hour))).first, answer, "\(hour) \(text)")
        }
        for text in ["Peki yarım saat sonra?", "Peki bir buçuk saat sonra?", "Peki 20 dakika sonra?", "Peki 3 saat içinde?", "Peki önümüzdeki 3 saatte?"] {
            XCTAssertTrue(ask("Yağmur var mı?", text, at: 10, snapshot(10))[0].hasSuffix("yağış beklenmiyor."), text)
        }
        let clothes = ask("Önümüzdeki 12 saat ne giysem?", at: 10, minute: 10, snapshot(10))[0]
        XCTAssertTrue(clothes.hasPrefix("Önümüzdeki 12 saat için "), clothes)
        let parser = WeatherQueryParser()
        XCTAssertEqual(parser.parse("Önümüzdeki 48 saat yağmur var mı?").date, .days(from: nil, to: DayBound(.inDays(2))))
        XCTAssertEqual(parser.parse("Önümüzdeki 24 saatte yağmur var mı?").dayPart, .span(0, 24))
        // What is over, and what one does within the hour, is not asked about.
        for text in ["Son 24 saat içinde yağmur yağdı mı?", "1 saat içinde çıkacağım, yağmur var mı?"] {
            XCTAssertNil(parser.parse(text).dayPart, text)
        }
    }

    /// Whose hours they are, and how many, in the many ways people say it.
    func testTheHoursFromNowHoweverTheyAreSaid() {
        for text in [
            "2 saat içinde çıkmam lazım, şemsiye alayım mı?",
            "2 saat içinde çıkmalıyım, şemsiye alayım mı?",
            "1 saat içinde çıkmak zorundayım, şemsiye lazım mı?",
            "Kızım 1 saat içinde okula gidecek, şemsiye alsın mı?",
            "Önümüzdeki 1 saat içinde çıkacağım, yağmur var mı?",
            "9999 saat 15 dakika içinde yağmur yağar mı?",
            "999999999999999999 saat 15 dakika içinde yağmur yağar mı?",
        ] { XCTAssertNil(parsed(text).dayPart, text) }
        for text in [
            "3 saat içinde yağmur gelecek mi?",
            "Gelecek 3 saat içinde yağmur var mı?",
            "3 saat boyunca yürüyeceğim, yağmur yağar mı?",
            "Önümüzdeki 24 saatte yağmur saat kaçta başlar?",
            "Peki 12 saat?",
        ] { XCTAssertEqual(parsed(text).dayPart, .span(0, 24), text) }
        let minutes = [
            ("Misafir gelecek 2 saat sonra, yağmur yağar mı?", 120),
            ("3 saat sonra maç var, 2 saat boyunca yağmur yağar mı?", 180),
            ("Bir saat on beş dakika sonra yağmur yağar mı?", 75),
            ("Önümüzdeki 1 saat 15 dakika içinde yağmur yağar mı?", 75),
            ("Yetmiş iki saat sonra hava nasıl?", 4320),
            ("Yüz yirmi saat sonra hava nasıl?", 7200),
            ("İki yüz saat sonra hava nasıl?", 12000),
            ("Elli beş dakika içinde yağmur yağar mı?", 55),
            ("300 saat sonra hava nasıl?", 18000),
        ]
        for (text, count) in minutes { XCTAssertEqual(parsed(text).later, .fromNow(minutes: count), text) }
        // The days are asked about, not the three hours.
        XCTAssertEqual(parsed("Önümüzdeki hafta 3 saatlik bir yürüyüş var, hava nasıl olur?").date, .days(from: DayBound(.weekdayNextWeek(2)), to: DayBound(.weekdayNextWeek(1))))
        XCTAssertEqual(parsed("Yetmiş iki saat içinde yağmur yağar mı?").date, .days(from: nil, to: DayBound(.inDays(3))))
        XCTAssertNil(parsed("30 saat boyunca yağmur yağdı, ne zaman diner?").date)
        // No forecast has the humidity of the hours to come.
        XCTAssertTrue(ask("Önümüzdeki 12 saatte nem kaç?", at: 10, snapshot(10))[0].contains("şu an nem"))
    }

    /// The day of the question before is kept, but "3 saat sonra" always counts from now.
    func testAFollowUpAfterTheHoursFromNow() {
        let answers: [(Int, [String], String)] = [
            (22, ["36 saat sonra yağmur var mı?", "Peki öğlen?"], "Pazartesi öğle saatlerinde yağış beklenmiyor."),
            (15, ["36 saat sonra yağmur var mı?", "Peki sabah?"], "Pazartesi sabah yağış beklenmiyor."),
            (10, ["48 saat sonra yağmur var mı?", "Peki 3 saat sonra?"], "Bugün saat 13.00 civarında yağış beklenmiyor."),
            (10, ["48 saat sonra yağmur var mı?", "Peki 3 saat içinde?"], "Önümüzdeki 3 saatte yağış beklenmiyor."),
            (3, ["Önümüzdeki 24 saatte yağmur var mı?", "Peki gece?"], "Cumartesi gecesi yağmur bekleniyor."),
            (3, ["23 saat sonra yağmur var mı?", "Peki gece?"], "Cumartesi gecesi yağmur bekleniyor."),
            (15, ["Önümüzdeki 24 saatte yağmur var mı?", "Peki sabah?"], "Yarın sabah yağış beklenmiyor."),
            (15, ["Önümüzdeki 24 saatte yağmur var mı?", "Peki akşam?"], "Bu akşam yağış beklenmiyor."),
            (22, ["Önümüzdeki 24 saatte yağmur var mı?", "Peki akşam?"], "Yarın akşam yağış beklenmiyor."),
            (10, ["Önümüzdeki 3 saatte yağmur var mı?", "Peki 24 saat?"], "Bu gece saat 03.00 civarında yağmur bekleniyor."),
            (10, ["Önümüzdeki 3 saatte yağmur var mı?", "Ya on iki saatte?"], "Önümüzdeki 12 saatte yağış beklenmiyor."),
        ]
        for (hour, texts, answer) in answers {
            let s = with(.rain, 27...27, in: snapshot(hour)), now = TestClock.date(hour: hour, minute: 10)
            var talk = ConversationManager()
            let last = texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: s, now: now).sentences }.last
            XCTAssertEqual(last?.first, answer, "\(hour) \(texts)")
        }
    }

    /// "48 saat sonra Ankara'ya gidiyorum" is a trip on that day.
    func testTheDayOfATripSomeHoursFromNow() {
        let now = TestClock.date(hour: 15, minute: 10)
        for (text, day) in [("48 saat sonra Ankara'ya gidiyorum, hava nasıl olur?", DateReference.inDays(2)), ("3 saat sonra Ankara'ya gidiyorum, hava nasıl olur?", .today),
                            ("Yarın Ankara'ya gidiyorum, hava nasıl olur?", .tomorrow)] {
            var talk = ConversationManager()
            let query = talk.interpret(text, now: now)
            XCTAssertEqual(query.topic, .travel, text)
            XCTAssertEqual(query.tripDate(now: now, timeZone: TestClock.istanbul), day, text)
            // "Peki akşam?" is still about that day.
            XCTAssertEqual(talk.interpret("Peki akşam?", now: now).tripDate(now: now, timeZone: TestClock.istanbul), day, text)
        }
    }

    /// Hours counted from now name no day: the place and the question of the conversation stay.
    func testTheHoursToComeAreAskedAboutTheSamePlace() {
        let now = TestClock.date(hour: 14, minute: 10)
        for text in [
            "Önümüzdeki 3 saatte yağar mı?",
            "3 saat içinde yağmur yağar mı?",
            "12 saat boyunca yağar mı?",
            "24 saat içinde kar yağar mı?",
            "Önümüzdeki 48 saatte yağar mı?",
            "48 saat sonra yağar mı?",
            "24 saat?",
            "5 saat boyunca yolda olacağım, yağmur yağar mı?",
        ] {
            var talk = ConversationManager()
            _ = talk.interpret("Ankara'da yağmur var mı?", now: now)
            let query = talk.interpret(text, now: now)
            XCTAssertEqual(query.province?.name, "Ankara", text)
            XCTAssertEqual(query.topic, text.contains(" kar ") ? .snow : .rain, text)
        }
        var talk = ConversationManager()
        _ = talk.interpret("Yağmur ne zaman duracak?", now: now)
        XCTAssertEqual(talk.interpret("2 saat içinde mi?", now: now).topic, .rainTiming)
        // A day that is named begins anew.
        _ = talk.interpret("Ankara'da yağmur var mı?", now: now)
        XCTAssertNil(talk.interpret("Yarın yağmur var mı?", now: now).province)
    }

    /// How long something takes does not say when it is.
    func testHowLongItTakesIsNotWhen() {
        for text in [
            "Saat beşte iki saat boyunca maçımız var, yağmur yağar mı?",
            "Saat yedide 90 dakika boyunca maç var, yağmur yağar mı?",
            "Altıda çıkıp 2 saat boyunca yürüyeceğiz, yağmur yağar mı?",
            "Haftaya 2 saat boyunca maçımız var, yağmur yağar mı?",
            "Önümüzdeki hafta 2 saat boyunca yürüyeceğiz, yağmur yağar mı?",
            "Bu hafta her gün 2 saat boyunca yürüyeceğim, yağmur yağar mı?",
            "Önümüzdeki günlerde 1 saat boyunca koşmayı düşünüyorum, yağmur var mı?",
            "Her gün 1 saat boyunca yürüyorum, bugün yağmur var mı?",
            "Önümüzdeki 1 saatte çıkacağım, şemsiye alayım mı?",
            "2 saat içinde yola çıksam yolda yağmur olur mu?",
            "2 saat içinde maçım var, yağmur yağar mı?",
            "1 saat içinde maç başlıyor, yağmur yağar mı?",
            "İşten çıkınca 2 saat boyunca halı sahadayız, yağmur yağar mı?",
            "Okuldan sonra 2 saat boyunca parkta olacağız, yağmur yağar mı?",
            "2 saat boyunca dersim var, çıkışta yağmur yağar mı?",
            "Misafir gelecek, 2 saat balkonda oturacağız, üşür müyüz?",
        ] { XCTAssertNil(parsed(text).later, text) }
        for (text, hour) in [("Saat 5'te 2 saat boyunca maçımız var, yağmur yağar mı?", 17), ("18'de 1 saat boyunca koşacağım, yağmur var mı?", 18)] {
            XCTAssertEqual(parsed(text).dayPart, .hour(hour), text)
        }
        for text in [
            "Önümüzdeki 2 saatte koşacağım, yağmur yağar mı?",
            "Önümüzdeki 3 saat dışarıdayım, yağmur yağar mı?",
            "2 saat içinde yağmur başlar, değil mi?",
            "3 saat boyunca yürüyeceğim, yağmur yağar mı?",
            "Misafir geldiğinde gelecek 3 saatte yağmur var mı?",
        ] { XCTAssertEqual(parsed(text).dayPart, .span(0, 24), text) }
        let talks: [(Int, [String], DateReference, DayPart?)] = [
            (22, ["Yarın pikniğe gideceğiz, hava nasıl?", "3 saat boyunca dışarıda olacağız, yağmur yağar mı?"], .tomorrow, nil),
            (14, ["Akşam 7'de maç var, yağmur yağar mı?", "Peki 2 saat boyunca yağar mı?"], .today, .hour(19)),
            (14, ["Yarın yürüyüşe çıkacağım, yağmur var mı?", "Peki 2 saat yürüsem ıslanır mıyım?"], .tomorrow, nil),
            (14, ["Yarın sabah 8'de çıkacağım, yağmur var mı?", "Peki 1 saat erken çıksam ıslanır mıyım?"], .tomorrow, .hour(8)),
            (14, ["48 saat sonra yola çıkacağım, yağmur var mı?", "Peki 3 saat boyunca yağar mı?"], .today, .hour(0)),
        ]
        for (hour, texts, date, part) in talks {
            var talk = ConversationManager()
            let query = texts.map { talk.interpret($0, now: TestClock.date(hour: hour, minute: 10), timeZone: TestClock.istanbul) }.last
            XCTAssertEqual(query?.date, date, "\(texts)")
            XCTAssertEqual(query?.dayPart, part, "\(texts)")
        }
    }

    /// The hours, the night and the sun after "36 saat sonra" are those of the day it named.
    func testAfterAnHourOfAnotherDay() {
        let answers: [(Int, [String], String)] = [
            (23, ["36 saat sonra yağmur var mı?", "Peki 2'de?"], "Pazartesi saat 14.00 civarında yağış beklenmiyor."),
            (15, ["40 saat sonra yağmur var mı?", "Peki 8'de?"], "Pazartesi saat 08.00 civarında yağış beklenmiyor."),
            (15, ["28 saat sonra yağmur var mı?", "Peki 9'da?"], "Yarın saat 21.00 civarında yağış beklenmiyor."),
            (15, ["48 saat sonra yağmur var mı?", "Peki sabah?", "Peki 8'de?"], "Pazartesi saat 08.00 civarında yağış beklenmiyor."),
            (15, ["40 saat sonra yağmur var mı?", "Peki öğlene kadar?"], "Pazartesi öğlene kadar yağış beklenmiyor."),
            (10, ["36 saat sonra yağmur var mı?", "Peki gece?"], "Yarın gece yağış beklenmiyor."),
            (10, ["40 saat sonra yağmur var mı?", "Peki gece?"], "Yarın gece yağış beklenmiyor."),
            (10, ["3 saat sonra yağmur var mı?", "Peki gece?"], "Bu gece yağmur bekleniyor."),
            (22, ["Sabah yağmur var mı?", "Peki gece?"], "Bu gece yağmur bekleniyor."),
        ]
        for (hour, texts, answer) in answers {
            let s = with(.rain, 27...27, in: snapshot(hour)), now = TestClock.date(hour: hour, minute: 10)
            var talk = ConversationManager()
            let last = texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: s, now: now).sentences }.last
            XCTAssertEqual(last?.first, answer, "\(hour) \(texts)")
        }
        // "Ne zaman yağacak?" goes on with the next rain, whatever hours were asked about.
        for text in ["Önümüzdeki 3 saatte yağmur var mı?", "48 saat sonra yağmur var mı?"] {
            let next = ask(text, "Peki ne zaman yağacak?", at: 18, minute: 10, with(.rain, 34...36, in: snapshot(18)))
            XCTAssertEqual(next, ask("Yağmur ne zaman yağacak?", at: 18, minute: 10, with(.rain, 34...36, in: snapshot(18))), text)
        }
        XCTAssertTrue(ask("48 saat sonra hava nasıl?", "Güneş kremi lazım mı?", at: 15, minute: 10, snapshot(15))[0].hasPrefix("Pazartesi "))
    }

    /// 36 hours from ten in the morning end on the next day, from three in the afternoon on the one after it.
    func testTheDayTheHoursToComeEndOn() {
        for (hour, count, days) in [(10, 36, 1), (15, 36, 2), (1, 30, 1), (0, 48, 2), (23, 25, 2)] {
            XCTAssertEqual(WeatherQueryParser(weekday: 7, hour: hour).parse("Önümüzdeki \(count) saatte kar yağar mı?").date,
                           .days(from: nil, to: DayBound(.inDays(days))), "\(hour) \(count)")
        }
    }

    /// Past midnight an hour that was asked about first does not take the next question to another day or night.
    func testPastMidnightAFollowUpAfterAnHourFromNow() {
        let answers: [(Int, [String], String)] = [
            (5, ["20 saat sonra yağmur var mı?", "Sabah yağmur var mı?"], "Bu sabah yağış beklenmiyor."),
            (3, ["24 saat sonra yağmur var mı?", "Peki akşam?"], "Bu akşam yağış beklenmiyor."),
            (0, ["Yarım saat sonra yağmur var mı?", "Peki gece?"], "Bu gece yağış beklenmiyor."),
            (0, ["2 saat sonra yağmur var mı?", "Gece 3'te yağmur var mı?"], "Bu gece saat 03.00 civarında yağış beklenmiyor."),
            (1, ["Saat 2'de yağmur var mı?", "Peki gece?"], "Bu gece yağış beklenmiyor."),
            (4, ["16 saat sonra yağmur var mı?", "Peki gece?"], "Cumartesi gecesi yağmur bekleniyor."),
            (5, ["30 saat sonra yağmur var mı?", "Peki akşam?"], "Pazar akşam yağış beklenmiyor."),
            (15, ["48 saat sonra yağmur var mı?", "Peki akşam?"], "Pazartesi akşam yağış beklenmiyor."),
        ]
        for (hour, texts, answer) in answers {
            let s = with(.rain, 27...27, in: snapshot(hour)), now = TestClock.date(hour: hour, minute: 10)
            var talk = ConversationManager()
            let last = texts.map { WeatherAnswerEngine().answer(talk.interpret($0, now: now), snapshot: s, now: now).sentences }.last
            XCTAssertEqual(last?.first, answer, "\(hour) \(texts)")
        }
    }

    /// Past midnight the night to come is not "bu gece", and the rain in it is the next day's.
    func testPastMidnightTheNightToComeIsNamed() {
        let s = with(.rain, 26...27, in: snapshot(1))
        func answer(_ text: String, _ hour: Int = 1) -> String { ask(text, at: hour, minute: 10, s).joined(separator: " ") }
        XCTAssertTrue(answer("22 ile 06 arası şemsiye lazım mı?").contains("Pazar saat 02.00 ile 04.00 arasında şemsiye"))
        XCTAssertTrue(answer("22 ile 06 arası şemsiye lazım mı?", 15).contains(" Saat 02.00 ile 04.00 arasında şemsiye"))
        let weather = answer("22 ile 06 arası hava nasıl?")
        XCTAssertTrue(weather.hasPrefix("Cumartesi gecesi saat 22.00 ile 06.00 arasında "), weather)
        XCTAssertTrue(weather.contains("Pazar saat 02.00 civarında yağmur bekleniyor"), weather)
        XCTAssertTrue(answer("22 ile 06 arası hava nasıl?", 15).hasPrefix("Bu gece saat 22.00 ile 06.00 arasında "))
        let late = ask("Akşam hava nasıl?", "Peki gece yarısından sonra hava nasıl?", at: 1, minute: 10, s)[0]
        XCTAssertTrue(late.hasPrefix("Cumartesi gece yarısından sonra "), late)
    }

    /// Rain of the next day says so, also after rain in the small hours that was called "gece" only.
    func testRainOfTheNextDayIsNotTakenForTodays() {
        for (hour, days) in [(1, "Pazar saat 02.00 ile 04.00 arasında ve saat"), (8, "Gece saat 02.00 ile 04.00 arasında ve yarın saat")] {
            let s = with(.rain, 19...20, 26...27, 37...40, in: snapshot(hour))
            let text = ask("Bu akşam 6'dan yarın akşam 6'ya kadar yağmur var mı?", at: hour, minute: 10, s).joined(separator: " ")
            XCTAssertTrue(text.contains("\(days) 13.00 ile 17.00 arasında yine yağmur bekleniyor."), text)
        }
    }

    /// Clothes for two days: each is called by its name, not "o gün".
    func testTheClothesOfTwoDaysNameBoth() {
        for (hour, first) in [(1, "Pazar "), (15, "Yarın ")] {
            let text = ask("Yarın ve pazartesi ne giysem?", at: hour, minute: 10, snapshot(hour)).joined(separator: " ")
            XCTAssertTrue(text.hasPrefix(first) && text.contains(". Pazartesi "), "\(hour) \(text)")
            XCTAssertFalse(text.contains("O gün"), "\(hour) \(text)")
        }
    }

    /// "Peki öğlen?" after a question about tomorrow morning is about the same day.
    func testAFollowUpStaysOnTheDay() {
        let s = snapshot(20)
        XCTAssertEqual(ask("Sabah yağmur var mı?", "Peki öğlen?", at: 20, s), ["Yarın öğle saatlerinde yağış beklenmiyor."])
        XCTAssertEqual(ask("Sabah yağmur var mı?", "Peki akşam?", at: 20, s), ["Yarın akşam yağış beklenmiyor."])
        XCTAssertEqual(ask("Akşam yağmur var mı?", "Peki gece?", at: 20, s), ["Bu gece yağış beklenmiyor."])
        XCTAssertEqual(ask("Sabah 9'dan akşam 6'ya kadar yağmur var mı?", "Peki kar?", at: 20, s).first, "Yarın saat 09.00 ile 18.00 arasında kar beklenmiyor.")
        // An hour after an evening is the evening's, after a night the night's.
        XCTAssertEqual(ask("Yarın akşam yağmur var mı?", "Peki 9'da?", at: 12, s), ["Yarın saat 21.00 civarında yağış beklenmiyor."])
        XCTAssertEqual(ask("Yarın akşam yağmur var mı?", "9'a kadar?", at: 12, s), ["Yarın saat 21.00'e kadar yağış beklenmiyor."])
        XCTAssertEqual(ask("Bu gece yağmur var mı?", "Peki 2'de?", at: 20, s), ["Bu gece saat 02.00 civarında yağış beklenmiyor."])
        XCTAssertEqual(ask("Cumaya kadar yağmur var mı?", "Peki akşam?", at: 10, s), ["Bu akşam yağış beklenmiyor."])
        XCTAssertEqual(ask("Akşama kadar yağmur var mı?", "Peki akşam?", at: 21, snapshot(21)), ["Yarın akşam yağış beklenmiyor."])
    }

    /// "Kaçta?" asks about the rain just told, "Ankara'da?" what was asked about the other place.
    func testAFollowUpKeepsItsQuestion() {
        let now = TestClock.date(hour: 12)
        func topic(_ texts: String...) -> WeatherTopic {
            var talk = ConversationManager()
            return texts.map { talk.interpret($0, now: now).topic }.last!
        }
        XCTAssertEqual(topic("Yağmur var mı?", "Kaçta?"), .rainTiming)
        XCTAssertEqual(topic("Şemsiye lazım mı?", "Ne zaman başlar?"), .rainTiming)
        XCTAssertEqual(topic("Yarın kar var mı?", "Ne zaman?"), .snow)
        XCTAssertEqual(topic("Kaçta?"), .unknown)
        var talk = ConversationManager()
        _ = talk.interpret("Yarın yağmur var mı?", now: now)
        let other = talk.interpret("Ankara'da?", now: now)
        XCTAssertEqual(other.topic, .rain)
        XCTAssertEqual(other.date, .tomorrow)
        XCTAssertEqual(other.province?.name, "Ankara")
    }

    /// The rain after the first one is told too, with its day once that is another one.
    func testTheRainThatComesLater() {
        XCTAssertEqual(ask("Bugün yağmur var mı?", at: 6, with(.rain, 8...9, 19...21, in: snapshot(6))).prefix(3),
                       ["Bugün saat 08.00 civarında yağmur bekleniyor, yaklaşık 2 saat sürebilir.", "Hafif bir yağış görünüyor.",
                        "Saat 19.00 ile 22.00 arasında yine yağmur bekleniyor."])
        XCTAssertEqual(ask("Bugün yağmur var mı?", at: 6, with(.rain, 8...9, 12...12, 15...15, 19...21, in: snapshot(6)))[2],
                       "Sonrasında da aralıklı yağış bekleniyor.")
        XCTAssertEqual(ask("Yarın akşama kadar yağmur var mı?", at: 20, with(.rain, 26...27, 37...38, in: snapshot(20))),
                       ["Bu gece saat 02.00 civarında yağmur bekleniyor, yaklaşık 2 saat sürebilir.", "Hafif bir yağış görünüyor.",
                        "Yarın saat 13.00 ile 15.00 arasında yine yağmur bekleniyor."])
        XCTAssertEqual(ask("Bu akşam 8'de çıkıyorum, yarın akşam 8'de döneceğim, yağmur var mı?", at: 15, with(.rain, 21...22, 37...38, in: snapshot(15))).last,
                       "Yarın saat 13.00 ile 15.00 arasında yine yağmur bekleniyor.")
        XCTAssertEqual(ask("Sabaha kadar yağmur var mı?", at: 15, with(.rain, 17...19, 26...27, in: snapshot(15))).last,
                       "Gece saat 02.00 ile 04.00 arasında yine yağmur bekleniyor.")
    }

    /// Rain that began before the asked hours, and rain in its last hour.
    func testWhenTheRainBeginsAndEnds() {
        XCTAssertEqual(ask("Akşam yağmur kaçta başlar?", at: 12, with(.rain, 17...19, in: snapshot(12))).first,
                       "Bugün saat 17.00 civarında yağmur bekleniyor, yaklaşık 3 saat sürebilir.")
        var falling = with(.rain, 14...16, in: snapshot(14))
        falling.current.condition = .rain
        XCTAssertEqual(ask("Saat 4'ten sonra yağmur var mı?", at: 14, falling), ["Şu an yağmur var ve saat 17.00 civarına kadar sürebilir."])
        var ending = with(.rain, 14...14, in: snapshot(14))
        ending.current.condition = .rain
        XCTAssertEqual(ask("Yağmur ne zaman duracak?", at: 14, ending).first,
                       "Şu an yağmur var. Yağışın saat 15.00 civarında dinmesi bekleniyor.")
    }

    /// The hours of the day after are named with it.
    func testTheUmbrellaOfTomorrow() {
        XCTAssertEqual(ask("Akşama kadar şemsiye lazım mı?", at: 21, with(.rain, 26...27, 37...40, in: snapshot(21))),
                       ["Evet, şemsiye almanı öneririm.",
                        "Saat 02.00 ile 04.00 ve yarın saat 13.00 ile 17.00 arasında şemsiye lazım olacak gibi görünüyor."])
        var wet = with(.rain, 17...19, 37...40, in: snapshot(12))
        wet.daily[1].condition = .rain
        wet.daily[1].precipitationProbability = 80
        XCTAssertEqual(ask("Bugün ve yarın şemsiye lazım mı?", at: 12, wet),
                       ["Evet, şemsiye almanı öneririm.", "Bugün ve yarın yağış bekleniyor."])
        XCTAssertEqual(ask("Bu akşam ve yarın akşam şemsiye lazım mı?", at: 12, with(.rain, 19...20, 43...44, in: snapshot(12))),
                       ["Evet, şemsiye almanı öneririm.", "Bu akşam ve yarın akşam yağış bekleniyor."])
    }

    /// The hours of the forecast end with the last day it has them for.
    func testHoursThatAreNotKnownYet() {
        var s = snapshot(12)
        let start = TestClock.date(hour: 0)
        s.hourly = s.hourly.filter { $0.time < start.addingTimeInterval(48 * 3600) }
        XCTAssertEqual(ask("Yarın gece yağmur var mı?", at: 12, s),
                       ["Yarın gece yağış beklenmiyor.", "Gece yarısından sonrası için saatlik tahmin henüz yok."])
        XCTAssertEqual(ask("Bu gece yağmur var mı?", at: 12, s), ["Bu gece yağış beklenmiyor."])
    }

    func testDaysThatAreOver() {
        XCTAssertEqual(ask("1 Kasım'dan 5 Kasım'a kadar yağmur yağdı mı?", at: 12, snapshot(12)),
                       ["Bu günler geride kaldı.", "Bugünü ve sonrasını sorabilirsin."])
    }

    func testTheSkyBetweenTheRain() {
        XCTAssertEqual(ask("Bugün hava güneşli mi?", at: 9, with(.rain, 17...18, in: snapshot(9, .sunny))).prefix(2),
                       ["Bugün yağışlı saatler dışında hava güneşli görünüyor.",
                        "Saat 17.00 civarında yağmur bekleniyor, yaklaşık 2 saat sürebilir."])
    }

    /// Clothes are for the hours asked about, not for the whole day.
    func testClothesForTheAskedHours() {
        var s = snapshot(14, .sunny)
        for i in s.hourly.indices {
            let isEvening = i % 24 >= 18
            s.hourly[i].temperature = isEvening ? 6 : 24
            s.hourly[i].feelsLike = s.hourly[i].temperature
        }
        XCTAssertTrue(ask("Akşam ne giyeyim?", at: 14, s)[0].hasPrefix("Bu akşam bir mont"), ask("Akşam ne giyeyim?", at: 14, s)[0])
        XCTAssertTrue(ask("Saat 8'de ne giyeyim?", at: 14, s)[0].hasPrefix("Bugün saat 20.00 için bir mont"), ask("Saat 8'de ne giyeyim?", at: 14, s)[0])
        XCTAssertFalse(ask("Yarın öğlen ne giyeyim?", at: 14, s)[0].contains("mont"), ask("Yarın öğlen ne giyeyim?", at: 14, s)[0])
    }

    func testFogBelongsToTheWeather() {
        let foggy = with(.fog, 30...32, in: snapshot(20))
        XCTAssertEqual(ask("Yarın sabah hava nasıl?", at: 20, foggy).last, "Saat 06.00 ile 09.00 arasında sis bekleniyor.")
        XCTAssertEqual(ask("Yarın sis olur mu?", at: 20, foggy), ["Yarın saat 06.00 ile 09.00 arasında sis bekleniyor."])
        XCTAssertEqual(ask("Yarın sabah 9'da toplantım var, 7'de çıkacağım, sis var mı?", at: 20, foggy), ["Yarın saat 07.00 ile 09.00 arasında sis bekleniyor."])
    }

    /// Several days are told together: which of them are wet, and the range of the temperature.
    func testSeveralDaysAreAnsweredTogether() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        let now = TestClock.date(hour: 10)
        func name(_ offset: Int) -> String { TurkishFormatting.weekdayNames[(calendar.component(.weekday, from: now) - 1 + offset) % 7] }
        func dative(_ offset: Int) -> String {
            ["Pazar": "Pazara", "Pazartesi": "Pazartesiye", "Salı": "Salıya", "Çarşamba": "Çarşambaya", "Perşembe": "Perşembeye",
             "Cuma": "Cumaya", "Cumartesi": "Cumartesiye"][name(offset)]!
        }
        var s = snapshot(10)
        for i in s.daily.indices {
            s.daily[i].condition = i == 1 || i == 2 ? .rain : .cloudy
            s.daily[i].precipitationProbability = i == 1 || i == 2 ? 80 : 5
            s.daily[i].minTemperature = Double(3 + i)
            s.daily[i].maxTemperature = Double(12 + i)
        }
        XCTAssertEqual(ask("\(dative(3)) kadar yağmur var mı?", at: 10, s), ["Yarın ve \(name(2)) günü yağış bekleniyor."])
        XCTAssertEqual(ask("\(dative(3)) kadar şemsiye lazım mı?", at: 10, s),
                       ["Evet, şemsiye almanı öneririm.", "Yarın ve \(name(2)) günü yağış bekleniyor."])
        XCTAssertEqual(ask("\(dative(3)) kadar hava nasıl?", at: 10, s).first, "Bu günlerde İstanbul'da sıcaklık 3 ile 15 derece arasında olacak.")
        XCTAssertEqual(ask("\(dative(3)) kadar kar yağar mı?", at: 10, s), ["Bu günlerde kar beklenmiyor."])
    }

    /// Asked on a Wednesday.
    func testWhatPeopleSayBesidesTheQuestion() {
        let parser = WeatherQueryParser(weekday: 4)
        let parts: [(String, DayPart?)] = [
            ("Saat 2'den 4'e arasında yağmur yağacak mı?", .span(14, 16)),
            ("9'dan 5'e arası yağmur var mı?", .span(9, 17)),
            ("Saat 9'dan 5'e olana kadar yağmur var mı?", .span(9, 17)),
            ("Bu akşam geceyarısı yağmur yağar mı?", .span(23, 26)),
            ("Bu gece geceyarısından sonra yağmur var mı?", .span(24, 30)),
            ("Cumartesi gecesi geceyarısı kar yağar mı?", .span(23, 26)),
            ("Akşam 8'de maç var, 5'te çıkacağım, yağmur var mı?", .span(17, 21)),
            ("Sabah 6'da uçağım var, gece 3'te evden çıkacağım, yağmur var mı?", .span(3, 7)),
            ("Akşam 7'de düğün var, 3'te kuafördeyim, yağmur var mı?", .span(15, 20)),
            ("Sabah 9'da işe başlıyorum, 5'te çıkıyorum, yağmur var mı?", .span(9, 18)),
            ("Yarın sabah 8'de çıkıyorum, akşam 6'da evdeyim, şemsiye alayım mı?", .span(8, 19)),
            ("yarın dersim 9da başlıyo 3te bitiyo şemsiye alıyım mı", .span(9, 16)),
            ("Yarın 09.00-18.00 çalışıyorum, şemsiye alayım mı?", .span(9, 19)),
            ("Bu gece 00.00-08.00 arası yağmur var mı?", .span(24, 32)),
            ("2 buçuk saat sonra yağmur yağar mı?", .hour(0)),
            ("2,5 saat sonra yağmur yağar mı?", .hour(0)),
            ("Bir saat sonra çıkıp üç saat sonra döneceğim, şemsiye alayım mı?", nil),
            ("3 buçuk yaşındaki kızıma yarın ne giydireyim?", nil),
            ("Yarın 7 buçuk kilometre koşacağım, hava nasıl?", nil),
            ("Yarın hava 5 ile 10 arasında mı?", nil),
            ("Yarın hava 15 civarında mı?", nil),
            ("Yarın hava 10 15 arası mı?", nil),
            ("Yarın sabah yağmur yağar mı, 3'te döneceğim", .hour(15)),
            ("Yarın 15.08'de trenim var, yağmur var mı?", .hour(15)),
            ("Yarın saat 00.00'a kadar yağmur var mı?", .span(0, 24)),
            ("Yarın akşam değil, sabah yağmur var mı?", .morning),
            ("Cuma akşam yağmur var mı, cumartesi sabah uçağım var", .evening),
            ("Bu akşam yağmur var mı, yarın sabah nasıl olacak?", .span(18, 33)),
            ("Bu gece çok soğuk, yarın sabah ne giyeyim?", .morning),
            ("Bu akşam evdeyiz, yarın sabah yağmur var mı?", .morning),
            ("Yarın akşam ve öbür gün sabah yağmur var mı?", .span(18, 33)),
            ("Yarın akşam 8'den öbür gün sabah 8'e kadar yağmur var mı?", .span(20, 32)),
            ("Cuma gecesi cumartesi sabahı yağmur var mı?", .span(21, 33)),
            ("Yarın akşam yola çıkacağız, cuma yağmur var mı?", nil),
            ("Akşam 10'da vardiyam var, 6'da çıkıyorum, yağmur var mı?", .span(22, 31)),
            ("1,5 saate çıkıyorum, şemsiye alayım mı?", nil), ("Cuma geceyarısından sonra yağmur var mı?", .span(24, 30)),
        ]
        for (text, part) in parts { XCTAssertEqual(parser.parse(text).dayPart, part, text) }
        for text in ["2 buçuk saat sonra yağmur yağar mı?", "2,5 saat sonra yağmur yağar mı?"] {
            XCTAssertEqual(parser.parse(text).later, .fromNow(minutes: 150), text)
        }
        let dates: [(String, DateReference)] = [
            ("Cuma, cumartesi ve pazar hava nasıl?", .days(from: DayBound(.weekday(6)), to: DayBound(.weekday(1)))),
            ("Haftaya cuma cumartesi hava nasıl?", .both(.weekdayNextWeek(6), .weekdayNextWeek(7))),
            ("13, 14 ve 15 Kasım'da hava nasıl?", .days(from: DayBound(.calendarDay(month: 11, day: 13)), to: DayBound(.calendarDay(month: 11, day: 15)))),
            ("Yarın mı öbür gün mü yağmur yağacak?", .both(.tomorrow, .inDays(2))),
            ("Yarın 3'te mi cuma 3'te mi buluşalım, yağmur var mı?", .both(.tomorrow, .weekday(6))),
            ("Annemler cuma gelip pazar gidecek, yağmur var mı?", .days(from: DayBound(.weekday(6)), to: DayBound(.weekday(1)))),
            ("Cuma çıkıyoruz, pazar evdeyiz, yağmur var mı?", .days(from: DayBound(.weekday(6)), to: DayBound(.weekday(1)))),
            ("Cuma akşam arkadaşlar geliyor, cumartesi pikniğe gideceğiz, yağmur var mı?", .weekday(7)),
            ("Yarın akşam yola çıkacağız, cuma yağmur var mı?", .weekday(6)),
            ("Önümüzdeki çarşamba yağmur var mı?", .weekdayNextWeek(4)),
            ("Önümüzdeki cuma yağmur var mı?", .weekday(6)),
            ("Öbürgün yağmur yağar mı?", .inDays(2)),
            ("Öbürsü gün hava nasıl?", .inDays(2)),
            ("Yarın akşam ve pazar sabah hava nasıl?", .both(.tomorrow, .weekday(1))),
            ("Yarın akşam ve cuma sabah yağmur var mı?", .tomorrow),
            ("Yarın sabah 9'dan pazar akşam 6'ya kadar yağmur var mı?", .days(from: DayBound(.tomorrow), to: DayBound(.weekday(1)))),
            ("Cumartesiyi pazara bağlayan gece kar var mı?", .weekday(7)),
            ("13 Kasım'ı 14 Kasım'a bağlayan gece kar var mı?", .calendarDay(month: 11, day: 13)),
            ("Yarın 15.08'de trenim var, yağmur var mı?", .tomorrow),
            ("Cuma 14.12'de otobüsüm var, yağmur var mı?", .weekday(6)),
            ("Cuma gecesi cumartesi sabahı yağmur var mı?", .weekday(6)),
        ]
        for (text, date) in dates { XCTAssertEqual(parser.parse(text).date, date, text) }
        let topics: [(String, WeatherTopic)] = [
            ("Güneş var ama kaç derece?", .temperature),
            ("Güneş var ama rüzgâr var mı?", .wind),
            ("Güneş var ama soğuk mu?", .temperature),
            ("Yarın güneş var mı?", .sunny),
            ("Kar ne kadar sürecek?", .snow),
            ("Kar ne zaman duracak?", .rainTiming),
            ("Güneşli hava ne kadar sürecek?", .sunny),
            ("Yağmur ne kadar sürecek?", .rainTiming),
        ]
        for (text, topic) in topics { XCTAssertEqual(parser.parse(text).topic, topic, text) }
    }

    func testTheHoursStillToComeAreMeant() {
        // "6'ya kadar" in the evening is the morning's six, "akşam 10'dan sonra" past midnight the coming evening.
        XCTAssertTrue(ask("6'ya kadar yağmur yağar mı?", at: 20, with(.rain, 26...27, in: snapshot(20)))[0].hasPrefix("Bu gece saat 02.00 civarında"))
        XCTAssertTrue(ask("Akşam 10'dan sonra yağmur var mı?", at: 0, minute: 10, with(.rain, 2...3, in: snapshot(0)))[0].contains("beklenmiyor"))
        XCTAssertTrue(ask("Akşam 10'dan sonra yağmur var mı?", at: 0, minute: 10, with(.rain, 25...27, in: snapshot(0)))[0].contains("saat 01.00 civarında"))
        XCTAssertTrue(ask("Gece ve sabah yağmur var mı?", at: 0, minute: 10, with(.rain, 7...8, in: snapshot(0)))[0].contains("saat 07.00 civarında"))
        // The snow that falls is told with its end.
        var falling = with(.snow, 10...13, in: snapshot(10))
        falling.current.condition = .snow
        for text in ["Kar ne kadar sürecek?", "Kar ne zaman diner?"] {
            XCTAssertTrue(ask(text, at: 10, falling)[0].contains("4 saat daha sürebilir"), ask(text, at: 10, falling)[0])
        }
        XCTAssertEqual(ask("Akşama kadar nem kaç?", at: 10, snapshot(10)), ["Bugün akşama kadar bu bilgiye ait tahmin verisi yok."])
        XCTAssertEqual(ask("Önümüzdeki 5 gün nem nasıl?", at: 10, snapshot(10)), ["Bu günler için bu bilgiye ait tahmin verisi yok."])
        XCTAssertTrue(ask("Bugün ve yarın ve öbür gün hissedilen sıcaklık kaç?", at: 10, snapshot(10))[0].contains("İstanbul'da hissedilen sıcaklık"))
    }

    func testTheEndingOfAnHour() {
        let endings = ["00.00'a", "01.00'e", "02.00'ye", "06.00'ya", "08.00'e", "09.00'a", "12.00'ye", "16.00'ya", "19.00'a", "20.00'ye", "23.00'e"]
        for ending in endings { XCTAssertEqual(TurkishGrammar.dative(ofHour: Int(ending.prefix(2))!), ending) }
    }
}
