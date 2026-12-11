import XCTest
@testable import PofudukCore

/// Owner's report: "26 aralık akşamı hava nasıl" was answered with this evening's weather.
final class CalendarDateQuestionTests: XCTestCase {
    private let parser = WeatherQueryParser()
    private let now = TestClock.date(hour: 9) // Saturday 14 November 2026
    private let hint = "Uzak günlerin olasılıklarına \"Önümüzdeki Günlerde Hava Nasıl?\" ekranından bakabilirsin."

    private func snapshot() -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(.rainyAfternoon, now: now)
        s.source = .openMeteo
        return s
    }

    private func ask(_ text: String) -> [String] {
        var conversation = ConversationManager()
        let query = conversation.interpret(text, now: now)
        return WeatherAnswerEngine().answer(query, snapshot: snapshot(), now: now).sentences
    }

    func testADateIsRead() {
        for text in ["26 aralık akşamı hava nasıl", "26 Aralık'ta hava", "26 Aralıkta yağmur var mı",
                     "Aralığın 26'sında hava nasıl", "26 Aralık Salı akşamı ne olur", "26 Aralık akşamı ne olur"] {
            XCTAssertEqual(parser.parse(text).date, .calendarDay(month: 12, day: 26), text)
            XCTAssertNotEqual(parser.parse(text).topic, .unknown, text)
        }
        XCTAssertEqual(parser.parse("26 aralık akşamı hava nasıl").dayPart, .evening)
        XCTAssertEqual(parser.parse("1 Ocakta kar var mı").date, .calendarDay(month: 1, day: 1))
        XCTAssertEqual(parser.parse("Ocağın 3'ünde hava").date, .calendarDay(month: 1, day: 3))
        XCTAssertEqual(parser.parse("ayın 9'unda yağmur var mı").date, .calendarDay(month: nil, day: 9))
        XCTAssertFalse(parser.parse("Peki 20 Kasım?").hasTopic)
    }

    func testWordsThatOnlyLookLikeDatesAreNot() {
        XCTAssertNil(parser.parse("Aralıklı yağış var mı").date)
        XCTAssertNil(parser.parse("saat 12 aralığında yağmur var mı").date)
        XCTAssertNil(parser.parse("31 Şubat hava").date)
        XCTAssertEqual(parser.parse("3 gün sonra hava").date, .inDays(3))
        XCTAssertEqual(parser.parse("Salı hava nasıl").date, .weekday(3))
    }

    func testTheNextSuchDay() {
        let resolver = ForecastDateResolver()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TestClock.istanbul
        func day(_ month: Int?, _ day: Int) -> [Int] {
            let date = resolver.days(for: .calendarDay(month: month, day: day), now: now, timeZone: TestClock.istanbul)[0]
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return [parts.year!, parts.month!, parts.day!]
        }
        XCTAssertEqual(day(11, 14), [2026, 11, 14])
        XCTAssertEqual(day(12, 26), [2026, 12, 26])
        XCTAssertEqual(day(1, 5), [2027, 1, 5])
        XCTAssertEqual(day(11, 10), [2026, 11, 10], "just gone")
        XCTAssertEqual(day(10, 1), [2027, 10, 1], "long gone: next year's")
        XCTAssertEqual(day(nil, 3), [2026, 12, 3])
        XCTAssertEqual(day(nil, 31), [2026, 12, 31], "November has no 31st")
        XCTAssertEqual(day(2, 29), [2028, 2, 29])
    }

    func testAFarDateIsNotAnsweredWithToday() {
        let days = snapshot().daily.count
        XCTAssertEqual(ask("26 aralık akşamı hava nasıl"),
                       ["26 Aralık Cumartesi için henüz bir tahminim yok.", "Şu an en fazla \(days) günlük tahmin verebiliyorum."])
        // Within the long-range report's reach: it is offered, except for another province.
        XCTAssertEqual(ask("28 Kasım hava nasıl").last, hint)
        XCTAssertFalse(ask("28 Kasım Ankara'da hava nasıl").contains(hint))
    }

    func testADateInTheForecastIsAnsweredByItsName() {
        let text = ask("16 Kasım hava nasıl").joined(separator: " ")
        XCTAssertTrue(text.hasPrefix("16 Kasım Pazartesi İstanbul'da"), text)
        XCTAssertTrue(ask("14 Kasım akşamı hava nasıl")[0].hasPrefix("Bu akşam"))
        XCTAssertTrue(ask("15 Kasım hava nasıl")[0].hasPrefix("Yarın"))
    }

    func testAPastDateSaysSo() {
        XCTAssertEqual(ask("10 Kasım hava nasıldı"), ["10 Kasım geride kaldı.", "Bugünü ve sonrasını sorabilirsin."])
    }
}
