import XCTest
@testable import PofudukCore

final class TravelWeatherTests: XCTestCase {
    let engine = TravelWeatherSummaryEngine()
    let now = TestClock.date(hour: 10)

    private func snapshot(_ place: Place, scenario: MockWeatherData.Scenario, shift: Double = 0) -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(scenario, now: now, place: place)
        s.source = .openMeteo
        s.daily = s.daily.map { var d = $0; d.minTemperature += shift; d.maxTemperature += shift; return d }
        s.hourly = s.hourly.map { var h = $0; h.temperature += shift; return h }
        return s
    }

    private var istanbul: Place { TurkishProvinces.search("İstanbul")[0].place }
    private var bursa: Place { TurkishProvinces.search("Bursa")[0].place }

    func testDestinationResolvedFromQuestion() {
        let parser = WeatherQueryParser()
        XCTAssertEqual(parser.parse("Yarın Bursa'ya gideceğim. Hava nasıl?").topic, .travel)
        XCTAssertEqual(parser.province(in: "Yarın Bursa'ya gideceğim")?.name, "Bursa")
        XCTAssertEqual(parser.parse("Hafta sonu Antalya'ya gitmek istiyorum. Hava uygun mu?").date, .weekend)
        XCTAssertEqual(parser.province(in: "İstanbul'dan Ankara'ya yolculuk yapacağım")?.name, "Ankara")
    }

    func testDestinationNotFound() {
        XCTAssertNil(WeatherQueryParser().province(in: "Yarın Atlantis'e gideceğim"))
    }

    func testComparisonWithOrigin() {
        let tomorrow = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 12, day: 15), returnDate: nil,
                                                             timeZone: TestClock.istanbul)
        let summary = engine.summarize(destination: snapshot(bursa, scenario: .rainyAfternoon, shift: -3),
                                       origin: snapshot(istanbul, scenario: .rainyAfternoon), days: tomorrow, now: now)
        let text = summary.briefing.fullText
        XCTAssertTrue(text.hasPrefix("Yarın Bursa'da hava İstanbul'dan biraz daha serin olacak"), text)
        XCTAssertTrue(text.contains("Öğleden sonra yağış bekleniyor."), text)
        XCTAssertTrue(text.contains("Yanına") && text.contains("şemsiye"), text)
        XCTAssertEqual(summary.days.count, 1)
    }

    func testMultipleTravelDates() {
        let days = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 9, day: 15), returnDate: TestClock.date(hour: 9, day: 17),
                                                         timeZone: TestClock.istanbul)
        XCTAssertEqual(days.count, 3)
        let summary = engine.summarize(destination: snapshot(bursa, scenario: .sunny), origin: nil, days: days, now: now)
        XCTAssertEqual(summary.days.count, 3)
        XCTAssertTrue(summary.briefing.sentences.contains { $0.hasPrefix("Pazartesi") }, summary.briefing.fullText)
        XCTAssertTrue(summary.briefing.fullText.contains("daha belirsiz"), "Day +3 is flagged as less certain")
    }

    /// From midnight to six "yarın" may be either day: the answer says "Pazar", as every other answer does.
    func testPastMidnightTomorrowIsCalledByItsName() {
        let days = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 12, day: 15), returnDate: TestClock.date(hour: 12, day: 16),
                                                         timeZone: TestClock.istanbul)
        for (hour, name) in [(0, "Pazar"), (5, "Pazar"), (6, "Yarın"), (23, "Yarın")] {
            let sentences = engine.summarize(destination: snapshot(bursa, scenario: .sunny), origin: nil, days: days,
                                             now: TestClock.date(hour: hour, minute: 10)).briefing.sentences
            XCTAssertTrue(sentences[0].hasPrefix("\(name) Bursa'da hava"), "\(hour) \(sentences[0])")
            XCTAssertTrue(sentences.contains { $0.hasPrefix("Pazartesi ") }, "\(hour) \(sentences)")
        }
    }

    /// A Saturday a week ahead is not today's name.
    func testADayOfNextWeekIsCalledSo() {
        let days = [21, 22].map { DateComponents(year: 2026, month: 11, day: $0) }
        let sentences = engine.summarize(destination: snapshot(bursa, scenario: .sunny), origin: nil, days: days, now: now).briefing.sentences
        XCTAssertTrue(sentences[0].hasPrefix("Haftaya Cumartesi Bursa'da hava"), sentences[0])
        XCTAssertTrue(sentences.contains { $0.hasPrefix("Haftaya Pazar ") }, "\(sentences)")
    }

    /// The week begins on Monday: said on a weekend, "haftaya pazartesi" is the Monday right after it, not the one in nine days.
    func testADayAfterNextWeekIsCalledByItsDate() {
        for (today, day, label) in [(14, 23, "23 Kasım Pazartesi"), (15, 23, "23 Kasım Pazartesi"), (15, 22, "Haftaya Pazar"), (16, 23, "Haftaya Pazartesi")] {
            let now = TestClock.date(hour: 12, day: today)
            let forecast = MockWeatherData.snapshot(.sunny, now: now, place: bursa)
            let text = engine.summarize(destination: forecast, origin: nil, days: [DateComponents(year: 2026, month: 11, day: day)], now: now).briefing.fullText
            XCTAssertTrue(text.hasPrefix("\(label) Bursa'da hava"), "\(today) \(text)")
        }
    }

    /// Midnight may pass while the forecast is fetched: the day before is called by its name too.
    func testADayThatHasJustPassedHasAName() {
        let sunday = TestClock.date(hour: 0, day: 15)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TestClock.istanbul
        XCTAssertEqual(DayPart.nameOfDay(-1, from: sunday, calendar: calendar), "Cumartesi")
    }

    /// Cairo's clocks go from midnight to one (30 April 2027): the 23 hours of that day are still a day.
    func testADayThatBeginsAtOneIsADay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Africa/Cairo"))
        let friday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 4, day: 30, hour: 15)))
        let saturday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 5, day: 1)))
        XCTAssertEqual(calendar.days(from: friday, to: saturday), 1)
        XCTAssertEqual(calendar.days(from: saturday, to: friday), -1)
        XCTAssertEqual(calendar.days(from: friday, to: friday.addingTimeInterval(3600)), 0)
    }

    /// The form's dates are days of the calendar on the phone, wherever the destination is.
    func testThePickedDayIsTheDayThere() {
        let istanbul = TestClock.istanbul
        func days(_ picked: Date, _ back: Date?, now: Date, in zone: String) -> [Int?] {
            TravelWeatherSummaryEngine.travelDays(picked: picked, returnDate: back, pickedIn: istanbul, now: now, timeZone: TimeZone(identifier: zone)!).map(\.day)
        }
        let morning = TestClock.date(hour: 7, minute: 30), evening = TestClock.date(hour: 20)
        XCTAssertEqual(days(TestClock.date(hour: 7, minute: 30, day: 15), nil, now: morning, in: "America/New_York"), [15])
        XCTAssertEqual(days(TestClock.date(hour: 20, day: 15), TestClock.date(hour: 20, day: 16), now: evening, in: "Asia/Tokyo"), [15, 16])
        XCTAssertEqual(days(TestClock.date(hour: 20, day: 15), nil, now: evening, in: "Europe/Istanbul"), [15])
        // Today is over in Tokyo already: what is left of the trip, or the day it is there.
        XCTAssertEqual(days(evening, nil, now: evening, in: "Asia/Tokyo"), [15])
        XCTAssertEqual(days(evening, TestClock.date(hour: 20, day: 16), now: evening, in: "Asia/Tokyo"), [15, 16])
    }

    func testMissingFutureForecast() {
        let days = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 9, day: 25), returnDate: nil, timeZone: TestClock.istanbul)
        let summary = engine.summarize(destination: snapshot(bursa, scenario: .sunny), origin: nil, days: days, now: now)
        XCTAssertTrue(summary.days.isEmpty)
        XCTAssertEqual(summary.unavailableDays.count, 1)
        XCTAssertTrue(summary.briefing.fullText.contains("henüz tahmin yok"))
        XCTAssertFalse(summary.briefing.fullText.contains("derece"))
    }

    func testPartlyCoveredTrip() {
        let days = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 9, day: 22), returnDate: TestClock.date(hour: 9, day: 25),
                                                         timeZone: TestClock.istanbul)
        let summary = engine.summarize(destination: snapshot(bursa, scenario: .cloudy), origin: nil, days: days, now: now)
        XCTAssertEqual(summary.days.count, 2)           // mock covers 10 days: 14–23
        XCTAssertEqual(summary.unavailableDays.count, 2)
        XCTAssertTrue(summary.briefing.fullText.contains("2 gün için tahmin henüz yayımlanmadı"))
    }

    func testDifferentTimeZone() {
        let london = Place(name: "Londra", coordinate: Coordinate(latitude: 51.5, longitude: -0.12),
                           timeZoneIdentifier: "Europe/London", source: .manual)
        // 01:00 in Istanbul is still the previous day in London.
        let early = TestClock.date(hour: 1, day: 15)
        let days = TravelWeatherSummaryEngine.travelDays(departure: early, returnDate: nil, timeZone: london.timeZone)
        XCTAssertEqual(days.first?.day, 14)
        var dest = MockWeatherData.snapshot(.cloudy, now: early, place: london)
        dest.source = .openMeteo
        let summary = engine.summarize(destination: dest, origin: snapshot(istanbul, scenario: .cloudy), days: days, now: early)
        XCTAssertTrue(summary.briefing.fullText.contains("Londra saati İstanbul saatinden 3 saat geride"), summary.briefing.fullText)
    }

    /// Delhi is two and a half hours ahead of Turkey; it was told as "2 saat".
    func testTimeDifferenceWithPartOfAnHour() {
        let delhi = Place(name: "Delhi", coordinate: Coordinate(latitude: 28.6, longitude: 77.2),
                          timeZoneIdentifier: "Asia/Kolkata", source: .manual)
        let days = TravelWeatherSummaryEngine.travelDays(departure: now, returnDate: nil, timeZone: delhi.timeZone)
        let summary = engine.summarize(destination: MockWeatherData.snapshot(.cloudy, now: now, place: delhi),
                                       origin: snapshot(istanbul, scenario: .cloudy), days: days, now: now)
        XCTAssertTrue(summary.briefing.fullText.contains("Delhi saati İstanbul saatinden 2 buçuk saat ileride"), summary.briefing.fullText)
        XCTAssertEqual([30, 60, 165, 45].map(TravelWeatherSummaryEngine.spokenDifference),
                       ["yarım saat", "1 saat", "2 saat 45 dakika", "45 dakika"])
    }

    /// "Hava çisentili. Yağış beklenmiyor." was told of a day with 59 % (Delhi): no single hour reached the limit.
    func testARainyDayWithoutARainyHourIsNotCalledDry() {
        func told(_ day: Int, at now: Date, _ condition: WeatherCondition, _ probability: Int?) -> String {
            var forecast = MockWeatherData.snapshot(.cloudy, now: now, place: bursa)
            for i in forecast.hourly.indices {
                forecast.hourly[i].condition = .cloudy
                forecast.hourly[i].precipitationProbability = 10
                forecast.hourly[i].precipitationMm = 0
            }
            for i in forecast.daily.indices {
                forecast.daily[i].condition = condition
                forecast.daily[i].precipitationProbability = probability
            }
            let days = TravelWeatherSummaryEngine.travelDays(departure: TestClock.date(hour: 9, day: day), returnDate: nil,
                                                             timeZone: bursa.timeZone)
            return engine.summarize(destination: forecast, origin: nil, days: days, now: now).briefing.fullText
        }
        let evening = TestClock.date(hour: 20, day: 14)
        XCTAssertTrue(told(15, at: evening, .drizzle, 59).contains("Yağış ihtimali yüzde 59."))
        XCTAssertTrue(told(15, at: evening, .drizzle, 20).contains("Yağış ihtimali düşük."))
        XCTAssertTrue(told(15, at: evening, .cloudy, 10).contains("Yağış beklenmiyor."))
        XCTAssertTrue(told(14, at: evening, .drizzle, 59).contains("Günün kalanında yağış beklenmiyor."))
        XCTAssertTrue(told(14, at: TestClock.date(hour: 1, day: 14), .drizzle, 59).contains("Yağış ihtimali yüzde 59."))
    }

    func testAblative() {
        XCTAssertEqual(TurkishGrammar.ablative("İstanbul"), "İstanbul'dan")
        XCTAssertEqual(TurkishGrammar.ablative("İzmir"), "İzmir'den")
        XCTAssertEqual(TurkishGrammar.ablative("Kars"), "Kars'tan")
    }

    func testLocativeOfNamesAbroad() {
        for name in ["Nancy", "Calgary", "Brooklyn", "Sydney", "Tromsø", "Győr", "Santa Fé"] {
            XCTAssertTrue(["\(name)'de", "\(name)'te"].contains(TurkishGrammar.locative(name)), TurkishGrammar.locative(name))
        }
        XCTAssertEqual(TurkishGrammar.locative("Reykjavík"), "Reykjavík'te")
        for name in ["Hatay", "Konya", "Alanya", "Bombay", "Bogotá", "York"] {
            XCTAssertTrue(["\(name)'da", "\(name)'ta"].contains(TurkishGrammar.locative(name)), TurkishGrammar.locative(name))
        }
    }
}
