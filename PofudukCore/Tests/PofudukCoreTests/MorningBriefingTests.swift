import XCTest
@testable import PofudukCore

final class MorningBriefingTests: XCTestCase {
    let engine = MorningBriefingEngine()
    let tz = TestClock.istanbul

    func testShouldGreetWindowAndOncePerDay() {
        var s = MorningBriefingSettings()            // 07:30
        XCTAssertFalse(engine.shouldGreet(now: TestClock.date(hour: 7, minute: 10), settings: s, timeZone: tz))
        XCTAssertTrue(engine.shouldGreet(now: TestClock.date(hour: 7, minute: 45), settings: s, timeZone: tz))
        XCTAssertFalse(engine.shouldGreet(now: TestClock.date(hour: 12, minute: 5), settings: s, timeZone: tz))
        s.lastGreetedDay = MorningBriefingEngine.dayKey(TestClock.date(hour: 8), timeZone: tz)
        XCTAssertFalse(engine.shouldGreet(now: TestClock.date(hour: 9), settings: s, timeZone: tz), "Once per day")
        XCTAssertTrue(engine.shouldGreet(now: TestClock.date(hour: 9, day: 15), settings: s, timeZone: tz), "Next day again")
        s.isEnabled = false
        XCTAssertFalse(engine.shouldGreet(now: TestClock.date(hour: 9, day: 15), settings: s, timeZone: tz))
    }

    func testCustomTime() {
        var s = MorningBriefingSettings()
        s.minuteOfDay = 6 * 60 + 15
        XCTAssertTrue(engine.shouldGreet(now: TestClock.date(hour: 6, minute: 20), settings: s, timeZone: tz))
    }

    private func briefing(_ scenario: MockWeatherData.Scenario, at hour: Int, warnings: [OfficialWarning] = []) -> Briefing {
        let now = TestClock.date(hour: hour)
        var snap = MockWeatherData.snapshot(scenario, now: now)
        snap.source = .openMeteo
        let a = WeatherSummaryEngine().analyze(snap, now: now)
        let c = ClothingRecommendationEngine().recommend(for: snap, now: now)
        return engine.briefing(snapshot: snap, analysis: a, warnings: warnings, clothing: c, now: now)
    }

    func testMorningArcRainAndUmbrella() {
        let b = briefing(.rainyAfternoon, at: 8)
        XCTAssertEqual(b.sentences.first, "Günaydın!")
        XCTAssertTrue(b.fullText.contains("sabah"), b.fullText)
        XCTAssertTrue(b.fullText.contains("dereceyle başlıyoruz"), b.fullText)
        XCTAssertTrue(b.fullText.contains("Öğleden sonra sıcaklık"), b.fullText)
        XCTAssertTrue(b.fullText.contains("Ancak öğleden sonra yağmur bekleniyor."), b.fullText)
        XCTAssertTrue(b.fullText.contains("Saat 14.00 ile 18.00 arasında şemsiye"), b.fullText)
        XCTAssertEqual(b.sentences.last, "Güzel bir gün geçirmeni dilerim!")
    }

    func testSunnyMorningIsCheerfulAndMentionsUV() {
        let b = briefing(.sunny, at: 8)
        XCTAssertTrue(b.fullText.contains("Bugün senin için güzel bir gün olabilir."))
        XCTAssertTrue(b.fullText.contains("Gün boyu yağış beklenmiyor."))
        XCTAssertTrue(b.fullText.contains("UV indeksi 7"))
        XCTAssertEqual(b.restingMood, .happy)
    }

    func testLateMorningUsesCurrentTemperature() {
        XCTAssertTrue(briefing(.cloudy, at: 11).fullText.contains("şu an"))
    }

    func testOfficialWarningComesRightAfterGreetingAndIsSerious() {
        let now = TestClock.date(hour: 8)
        let w = OfficialWarning(id: "1", level: .red, hazard: "Fırtına", description: "", provinces: ["İstanbul"],
                                validFrom: now.addingTimeInterval(-60), validUntil: now.addingTimeInterval(3600),
                                sourceURL: URL(string: "https://www.mgm.gov.tr")!)
        let b = briefing(.sunny, at: 8, warnings: [w])
        XCTAssertEqual(b.sentences[0], "Günaydın.")
        XCTAssertTrue(b.sentences[1].contains("kırmızı seviyede"))
        XCTAssertFalse(b.fullText.contains("güzel bir gün"))
        XCTAssertEqual(b.restingMood, .warning)
    }

    func testClothingIncludedWhenNoteworthy() {
        XCTAssertTrue(briefing(.snowy, at: 8).fullText.contains("mont"))
    }

    // MARK: Notification

    private func settings(_ minute: Int = 7 * 60 + 30) -> MorningBriefingSettings {
        var s = MorningBriefingSettings()
        s.sendsNotification = true
        s.minuteOfDay = minute
        return s
    }

    /// Who opens the app at eight every morning was never told anything: the forecast was too old for the next one.
    func testTheNextMorningsAreScheduledAtOnce() {
        let now = TestClock.date(hour: 8)
        var snap = MockWeatherData.snapshot(.rainyAfternoon, now: now)
        snap.source = .openMeteo
        let mornings = engine.notifications(snapshot: snap, settings: settings(), now: now, timeZone: tz)
        XCTAssertEqual(mornings.map(\.fireDate), (15...21).map { TestClock.date(hour: 7, minute: 30, day: $0) })
        XCTAssertEqual(mornings.first?.id, "morningBriefing-2026-11-15-450")
        XCTAssertEqual(Set(mornings.map(\.id)).count, 7)
        // Tomorrow's tells the forecast and when it was made; the later ones claim nothing about the weather.
        let body = mornings[0].body
        XCTAssertTrue(body.hasPrefix("Bugün ") && body.contains("Yağış ihtimali"), body)
        XCTAssertTrue(body.hasSuffix("tahmini, dün 08.00 itibarıyla."), body)
        XCTAssertEqual(Set(mornings.dropFirst().map(\.body)), [MorningBriefingEngine.reminder])
    }

    func testTodaysMorningIsStillToCome() {
        let now = TestClock.date(hour: 6)
        var snap = MockWeatherData.snapshot(.sunny, now: now)
        snap.source = .openMeteo
        let mornings = engine.notifications(snapshot: snap, settings: settings(), now: now, timeZone: tz)
        XCTAssertEqual(mornings.first?.fireDate, TestClock.date(hour: 7, minute: 30))
        XCTAssertEqual(mornings.count, 7)
        XCTAssertTrue(mornings[0].body.hasSuffix("tahmini, 06.00 itibarıyla."), mornings[0].body)
        XCTAssertTrue(mornings[1].body.hasSuffix("tahmini, dün 06.00 itibarıyla."), mornings[1].body)
        XCTAssertEqual(mornings[2].body, MorningBriefingEngine.reminder)
        // At the very minute it is tomorrow's.
        XCTAssertEqual(engine.notifications(snapshot: snap, settings: settings(), now: TestClock.date(hour: 7, minute: 30), timeZone: tz).first?.fireDate,
                       TestClock.date(hour: 7, minute: 30, day: 15))
    }

    func testNothingIsToldFromAnOldForecast() {
        let evening = TestClock.date(hour: 21)
        var snap = MockWeatherData.snapshot(.sunny, now: evening)
        snap.source = .openMeteo
        XCTAssertTrue(engine.notifications(snapshot: snap, settings: MorningBriefingSettings(), now: evening, timeZone: tz).isEmpty, "Opt-in")
        var off = settings()
        off.isEnabled = false
        XCTAssertTrue(engine.notifications(snapshot: snap, settings: off, now: evening, timeZone: tz).isEmpty)
        func first(_ snapshot: WeatherSnapshot?) -> String? {
            engine.notifications(snapshot: snapshot, settings: settings(), now: evening, timeZone: tz).first?.body
        }
        XCTAssertEqual(first(nil), MorningBriefingEngine.reminder)
        snap.retrievedAt = TestClock.date(hour: 23, day: 13)
        XCTAssertEqual(first(snap), MorningBriefingEngine.reminder, "Two days before that morning")
        snap.retrievedAt = TestClock.date(hour: 0)
        XCTAssertTrue(first(snap)?.contains("dün 00.00") == true)
        snap.source = .demo
        XCTAssertEqual(first(snap), MorningBriefingEngine.reminder)
    }

    /// The phone wakes its owner by its own clock, wherever the place on the screen is.
    func testTheClockOfThePhoneCounts() throws {
        let berlin = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let evening = TestClock.date(hour: 21)
        var snap = MockWeatherData.snapshot(.sunny, now: evening)
        snap.source = .openMeteo
        let first = try XCTUnwrap(engine.notifications(snapshot: snap, settings: settings(), now: evening, timeZone: berlin).first)
        XCTAssertEqual(first.fireDate, TestClock.date(hour: 9, minute: 30, day: 15))
        XCTAssertTrue(first.body.contains("dün 19.00"), first.body)
        // The night the clocks change (25 October 2026) keeps half past seven.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        let before = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 12)))
        let times = engine.notifications(snapshot: nil, settings: settings(), now: before, timeZone: berlin)
            .map { calendar.dateComponents([.hour, .minute], from: $0.fireDate) }
        XCTAssertEqual(Set(times), [DateComponents(hour: 7, minute: 30)])
        // Cairo's clocks go from midnight to one (30 April 2027): that day is still a day.
        let cairo = try XCTUnwrap(TimeZone(identifier: "Africa/Cairo"))
        calendar.timeZone = cairo
        let friday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 4, day: 30, hour: 18)))
        var there = MockWeatherData.snapshot(.sunny, now: friday)
        there.source = .openMeteo
        let bodies = engine.notifications(snapshot: there, settings: settings(), now: friday, timeZone: cairo).map(\.body)
        XCTAssertTrue(bodies[0].contains("dün 18.00"), bodies[0])
        XCTAssertEqual(bodies[1], MorningBriefingEngine.reminder)
    }
}

final class NotificationPlannerTests: XCTestCase {
    private let planner = NotificationPlanner()
    private let now = TestClock.date(hour: 13)
    private var preferences: NotificationPreferences { var p = NotificationPreferences(); p.isEnabled = true; return p }
    private var morning: MorningBriefingSettings { var m = MorningBriefingSettings(); m.sendsNotification = true; return m }
    private var rainy: WeatherSnapshot {
        var s = MockWeatherData.snapshot(.rainyAfternoon, now: now)
        s.source = .openMeteo
        return s
    }

    private func plan(_ snapshot: WeatherSnapshot?, _ preferences: NotificationPreferences? = nil, morning: MorningBriefingSettings? = nil,
                      granted: Bool = true, log: NotificationDeliveryLog = InMemoryNotificationLog(), at time: Date? = nil) -> [PlannedNotification] {
        planner.plan(snapshot: snapshot, warnings: [], preferences: preferences ?? self.preferences, morning: morning ?? self.morning,
                     permissionGranted: granted, log: log, now: time ?? now, timeZone: TestClock.istanbul)
    }

    func testRainAndMorningsArePlannedAndRecorded() {
        let log = InMemoryNotificationLog()
        let planned = plan(rainy, log: log)
        XCTAssertEqual(planned.map(\.category), [.rainSoon] + Array(repeating: .morningBriefing, count: 7))
        XCTAssertEqual(log.fireDate(for: planned[0].id), planned[0].fireDate)
        XCTAssertEqual(planner.plan(snapshot: rainy, warnings: [], preferences: preferences, morning: morning, morningsOnly: true, permissionGranted: true,
                                    log: log, now: now, timeZone: TestClock.istanbul), Array(planned.dropFirst()))
        XCTAssertEqual(NotificationPlanner.listed(planned).map(\.fireDate), planned.prefix(2).map(\.fireDate), "Only the next morning is listed")
    }

    func testNothingWithoutOptInPermissionOrRealData() {
        XCTAssertTrue(plan(rainy, NotificationPreferences()).isEmpty)
        XCTAssertTrue(plan(rainy, granted: false).isEmpty)
        XCTAssertTrue(plan(MockWeatherData.snapshot(.rainyAfternoon, now: now)).isEmpty, "Demo")
        XCTAssertEqual(Set(plan(nil).map(\.category)), [.morningBriefing], "The mornings do not wait for a forecast")
        XCTAssertTrue(plan(nil, morning: MorningBriefingSettings()).isEmpty)
    }

    /// Planned in Istanbul, landed in London before the morning: half past seven is still to come there.
    func testAMorningIsNotLostOnAFlightToTheWest() throws {
        let log = InMemoryNotificationLog()
        XCTAssertEqual(plan(nil, log: log).first?.fireDate, TestClock.date(hour: 7, minute: 30, day: 15))
        let london = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        let landed = planner.plan(snapshot: nil, warnings: [], preferences: preferences, morning: morning, permissionGranted: true, log: log,
                                  now: TestClock.date(hour: 9, day: 15), timeZone: london)
        XCTAssertEqual(landed.first?.fireDate, TestClock.date(hour: 10, minute: 30, day: 15))
    }

    /// A delivered morning is not repeated; a time chosen after it is a new one.
    func testATimeChangedAfterTodaysNotification() {
        let log = InMemoryNotificationLog()
        var m = morning
        m.minuteOfDay = 13 * 60 + 5
        XCTAssertEqual(plan(nil, morning: m, log: log).first?.fireDate, TestClock.date(hour: 13, minute: 5))
        let later = TestClock.date(hour: 13, minute: 6)
        XCTAssertEqual(plan(nil, morning: m, log: log, at: later).first?.fireDate, TestClock.date(hour: 13, minute: 5, day: 15))
        m.minuteOfDay = 13 * 60 + 10
        XCTAssertEqual(plan(nil, morning: m, log: log, at: later).first?.fireDate, TestClock.date(hour: 13, minute: 10))
    }
}
