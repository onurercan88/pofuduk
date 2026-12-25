import XCTest
@testable import PofudukCore

/// The short texts of the "Maç günü" card and screen, the sample data and the picker's search; mirrored by the Android
/// `MatchDayOverviewTest` with the same inputs and the same texts: change one side, change the other.
final class MatchDayOverviewTests: XCTestCase {
    private typealias Data = MatchDayTestData
    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    /// Tuesday 22 December 2026, 12.00 in Istanbul.
    private let now = MatchDayTestData.utc("2026-12-22T09:00:00Z")
    /// The next day, 20.00 in Istanbul (hour 17 of the forecast).
    private let tomorrowEvening = MatchDayTestData.utc("2026-12-23T17:00:00Z")

    private func facts(_ fixture: MatchFixture?, now: Date? = nil, updated: Date? = nil) -> MatchDayFacts {
        let at = now ?? self.now
        return MatchDayFacts(club: Data.fenerbahce, answer: NextMatchResponse(club: "fenerbahce", generatedAt: updated ?? at, match: fixture),
                             catalog: Data.catalog, now: at)
    }

    /// Two days from 00.00 UTC of 23 December, 14 degrees and partly cloudy; `change` edits the hours it wants.
    private func snapshot(_ facts: MatchDayFacts, hourCount: Int = 48, days: [DailyForecast] = [], source: WeatherDataSource = .openMeteo,
                          change: (Int, inout HourlyForecast) -> Void = { _, _ in }) -> WeatherSnapshot {
        let start = Data.utc("2026-12-23T00:00:00Z")
        let hours = (0..<hourCount).map { index -> HourlyForecast in
            var hour = HourlyForecast(time: start.addingTimeInterval(Double(index) * 3600), temperature: 14, feelsLike: 14, condition: .partlyCloudy,
                                      precipitationProbability: 5, precipitationMm: 0, windSpeedKmh: 10, windGustKmh: 20)
            change(index, &hour)
            return hour
        }
        return WeatherSnapshot(place: facts.ground!, current: CurrentWeather(time: now, temperature: 14, feelsLike: 14, condition: .partlyCloudy,
                                                                            humidity: 60, windSpeedKmh: 10),
                               hourly: hours, daily: days, source: source, retrievedAt: now, expiresAt: now.addingTimeInterval(3 * 3600))
    }

    /// Kasımpaşa – Fenerbahçe tomorrow at 20.00.
    private func tomorrow(change: (Int, inout HourlyForecast) -> Void = { _, _ in }) -> MatchDayFacts {
        var f = facts(Data.fixture(kickoff: tomorrowEvening))
        f.snapshot = snapshot(f, change: change)
        return f
    }

    private func overview(_ facts: MatchDayFacts, now: Date? = nil, zone: TimeZone? = nil) -> MatchDayOverview {
        MatchDayCommentary().overview(for: facts, now: now ?? self.now, userZone: zone ?? istanbul)
    }

    private func day(_ condition: WeatherCondition, chance: Int?, wind: Double? = nil) -> DailyForecast {
        DailyForecast(date: Data.utc("2026-12-22T21:00:00Z"), minTemperature: 3.6, maxTemperature: 9.2, condition: condition,
                      precipitationProbability: chance, precipitationSumMm: chance == nil ? nil : 4, maxWindKmh: wind)
    }

    // MARK: - The match

    func testAMatchInTheForecast() {
        let o = overview(tomorrow())
        XCTAssertEqual(o.title, "Kasımpaşa – Fenerbahçe")
        XCTAssertEqual(o.competition, "Süper Lig")
        XCTAssertEqual(o.when, "Yarın · 20.00")
        XCTAssertNil(o.groundClock)
        XCTAssertEqual(o.place, "Recep Tayyip Erdoğan Stadyumu · Deplasmanda")
        XCTAssertEqual(o.summary, "Maç saatinde 14° · parçalı bulutlu")
        XCTAssertEqual(o.condition, .partlyCloudy)
        XCTAssertFalse(o.isDay)
        XCTAssertEqual(o.hours.map(\.clock), ["19.00", "20.00", "21.00", "22.00"])
        XCTAssertEqual(o.hours.map(\.isKickoff), [false, true, false, false])
        XCTAssertEqual(o.hours.map(\.temperature), ["14°", "14°", "14°", "14°"])
        XCTAssertEqual(o.hours[1].accessibilityLabel, "Saat 20.00, maçın başladığı saat, 14 derece, parçalı bulutlu")
        XCTAssertEqual(o.comingDays, [])
        XCTAssertEqual(o.notices, [])
    }

    func testAMatchWeeksAwaySaysThatThereMayBeOneBeforeIt() {
        let notice = "Bundan önce listede olmayan bir maç olabilir"
        XCTAssertEqual(overview(facts(Data.fixture(kickoff: Data.utc("2027-01-20T17:45:00Z"), uefa: true))).notices, [notice])
        XCTAssertFalse(overview(facts(Data.fixture(kickoff: Data.utc("2026-12-29T17:00:00Z")))).notices.contains(notice))
    }

    func testAKickOffWithinTheHourIsReadWithItsOwnTime() {
        var f = facts(Data.fixture(kickoff: tomorrowEvening.addingTimeInterval(30 * 60)))
        f.snapshot = snapshot(f)
        let o = overview(f)
        XCTAssertEqual(o.when, "Yarın · 20.30")
        XCTAssertEqual(o.hours.filter(\.isKickoff).map(\.accessibilityLabel), ["Saat 20.00, maçın başlama saati 20.30, 14 derece, parçalı bulutlu"])
    }

    func testTheHomeScreenCreditsTheCardsForecastUnlessItNamesTheSameSources() {
        func report(_ f: MatchDayFacts) -> MatchDayReport {
            MatchDayReport(facts: f, briefing: Briefing(sentences: [], restingMood: .idle, theme: .cloudy), overview: overview(f))
        }
        let match = tomorrow()   // Open-Meteo
        XCTAssertEqual(report(match).uncreditedSnapshot(besides: nil), match.snapshot)
        var home = snapshot(match, source: .appleWeather)
        XCTAssertEqual(report(match).uncreditedSnapshot(besides: home), match.snapshot)
        home.crossCheckSource = .openMeteo
        XCTAssertNil(report(match).uncreditedSnapshot(besides: home))
        XCTAssertNil(report(match).uncreditedSnapshot(besides: match.snapshot))
        var completed = match
        completed.snapshot = snapshot(match, source: .appleWeather)
        completed.snapshot?.crossCheckSource = .openMeteo
        XCTAssertEqual(report(completed).uncreditedSnapshot(besides: snapshot(match, source: .appleWeather)), completed.snapshot)
        // No weather on the card, nothing to credit.
        XCTAssertNil(report(facts(nil)).uncreditedSnapshot(besides: nil))
    }

    func testTheClocksAreTheUsersWithTheGroundsBesideThem() {
        let berlin = overview(tomorrow(), zone: TimeZone(identifier: "Europe/Berlin")!)
        XCTAssertEqual(berlin.when, "Yarın · 18.00")
        XCTAssertEqual(berlin.groundClock, "Stadın saatiyle 20.00")
        XCTAssertEqual(berlin.hours.map(\.clock), ["17.00", "18.00", "19.00", "20.00"])
        let tokyo = overview(tomorrow(), zone: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(tokyo.when, "24 Aralık Perşembe · 02.00")
        XCTAssertEqual(tokyo.groundClock, "Stadın saatiyle yarın 20.00")
    }

    func testWhatIsNotSureAboutTheTimeIsSaid() {
        let dateOnly = overview(facts(Data.fixture(dateOnly: "2026-12-27")))
        XCTAssertEqual(dateOnly.when, "27 Aralık Pazar · saati belli değil")
        let far = overview(facts(Data.fixture(kickoff: Data.utc("2027-01-17T16:00:00Z"))))
        XCTAssertEqual(far.when, "17 Ocak Pazar · 19.00 (kesinleşmedi)")
        XCTAssertEqual(far.summary, "Hava tahmini maça yaklaşık 10 gün kala geliyor.")
        XCTAssertNil(far.condition)
        XCTAssertEqual(far.hours, [])
        var named = Data.fixture(kickoff: tomorrowEvening)
        named.venueName = "Yeni Stat"
        XCTAssertEqual(overview(facts(named)).place, "Recep Tayyip Erdoğan Stadyumu (büyük ihtimalle)")
    }

    func testAMatchThatHasStartedAndOneThatIsAboutOver() {
        let during = tomorrowEvening.addingTimeInterval(30 * 60)
        let started = overview(tomorrow(), now: during)
        XCTAssertEqual(started.when, "Bugün · 20.00 (programa göre başladı)")
        XCTAssertEqual(started.summary, "Statta şu sıralar 14° · parçalı bulutlu")
        let over = overview(tomorrow(), now: tomorrowEvening.addingTimeInterval(2 * 3600))
        XCTAssertNil(over.summary)
        XCTAssertNil(over.condition)
        XCTAssertEqual(over.hours, [])
        XCTAssertEqual(over.title, "Kasımpaşa – Fenerbahçe")
    }

    func testWithoutAMatchOnlyTheClubIsNamed() {
        let none = overview(facts(nil))
        XCTAssertEqual(none, MatchDayOverview(title: "Fenerbahçe", summary: "Önümüzdeki haftalarda kayıtlı maç yok."))
        let passed = overview(facts(Data.fixture(kickoff: now.addingTimeInterval(-4 * 3600)), updated: now.addingTimeInterval(-73 * 3600)))
        XCTAssertEqual(passed, MatchDayOverview(title: "Fenerbahçe", summary: "Sıradaki maçın bilgisi henüz gelmedi.",
                                                notices: ["Maç bilgisi birkaç gündür yenilenmedi"]))
    }

    func testWithoutWeatherTheReasonIsSaid() {
        XCTAssertEqual(overview(facts(Data.fixture(kickoff: tomorrowEvening))).summary, "Stadın hava tahminine şu an ulaşamadım.")
        XCTAssertEqual(overview(facts(Data.fixture(home: "Bilinmeyen", kickoff: tomorrowEvening))).summary, "Bu maçın stadını bulamadım.")
        let named = overview(facts(Data.fixture(home: "Bilinmeyen", kickoff: tomorrowEvening, venueName: "Yeni Stat", lat: 41, lon: 29)))
        XCTAssertEqual(named.summary, "Bu stadın havasını henüz söyleyemiyorum.")
        XCTAssertEqual(named.place, "Yeni Stat")
        var empty = facts(Data.fixture(kickoff: tomorrowEvening))
        empty.snapshot = snapshot(empty, hourCount: 0)
        XCTAssertEqual(overview(empty).summary, "Bu maç için hava tahmini henüz yok.")
    }

    // MARK: - The weather in a few words

    func testRainIsShownWithItsChanceAndSymbol() {
        let o = overview(tomorrow { index, hour in
            if index == 18 { hour.condition = .rain; hour.precipitationProbability = 70; hour.precipitationMm = 1 }
        })
        XCTAssertEqual(o.summary, "Maç saatinde 14° · hafif yağmur ihtimali %70")
        XCTAssertEqual(o.condition, .rain)
        XCTAssertEqual(o.hours.map(\.chance), [nil, nil, 70, nil])
        XCTAssertEqual(o.hours[2].accessibilityLabel, "Saat 21.00, 14 derece, yağmurlu, yağış ihtimali yüzde 70")
    }

    func testAStormInAnyHourOfTheMatchComesFirst() {
        let o = overview(tomorrow { index, hour in
            if index == 17 { hour.condition = .rain; hour.precipitationProbability = 80; hour.precipitationMm = 1 }
            if index == 18 { hour.condition = .thunderstorm; hour.precipitationProbability = 40; hour.precipitationMm = 1 }
        })
        XCTAssertEqual(o.summary, "Maç saatinde 14° · gök gürültülü sağanak ihtimali %40")
        XCTAssertEqual(o.condition, .thunderstorm)
    }

    func testARainTooUnlikelyToBeToldIsNotDrawn() {
        let slight = overview(tomorrow { index, hour in
            if index == 17 { hour.condition = .drizzle; hour.precipitationProbability = 10 }
        })
        XCTAssertEqual(slight.summary, "Maç saatinde 14° · düşük yağış ihtimali")
        XCTAssertEqual(slight.condition, .cloudy)
        let storm = overview(tomorrow { index, hour in
            if index == 18 { hour.condition = .thunderstorm; hour.precipitationProbability = 10 }
        })
        XCTAssertEqual(storm.summary, "Maç saatinde 14° · düşük gök gürültülü sağanak ihtimali")
        XCTAssertEqual(storm.condition, .partlyCloudy)
    }

    func testAChanceTheSourceDoesNotGiveIsNotInvented() {
        let o = overview(tomorrow { _, hour in
            hour.condition = .snow
            hour.precipitationProbability = nil
            hour.precipitationMm = 1
        })
        XCTAssertEqual(o.summary, "Maç saatinde 14° · kar yağışı bekleniyor")
        XCTAssertEqual(o.hours.map(\.chance), [nil, nil, nil, nil])
    }

    func testStrongWindIsAdded() {
        let o = overview(tomorrow { index, hour in if index == 18 { hour.windSpeedKmh = 45 } })
        XCTAssertEqual(o.summary, "Maç saatinde 14° · parçalı bulutlu · kuvvetli rüzgâr")
    }

    func testWithoutTheHourTheDayIsShown() {
        var dateOnly = facts(Data.fixture(dateOnly: "2026-12-23"))
        dateOnly.snapshot = snapshot(dateOnly, days: [day(.rain, chance: 60)])
        let o = overview(dateOnly)
        XCTAssertEqual(o.when, "Yarın · saati belli değil")
        XCTAssertEqual(o.summary, "Maç günü 9° / 4° · yağmur ihtimali %60")
        XCTAssertEqual(o.condition, .rain)
        XCTAssertTrue(o.isDay)
        XCTAssertEqual(o.hours, [])
        var noHoursYet = facts(Data.fixture(kickoff: tomorrowEvening))
        noHoursYet.snapshot = snapshot(noHoursYet, hourCount: 6, days: [day(.cloudy, chance: 10, wind: 50)])
        XCTAssertEqual(overview(noHoursYet).summary, "Maç günü 9° / 4° · bulutlu · kuvvetli rüzgâr")
    }

    // MARK: - The coming days and what to know about the data

    /// Twelve days at the ground from 21 December (yesterday): 10, 11, 12… degrees, cloudy; `change` edits the days it wants.
    private func days(_ facts: MatchDayFacts, change: (Int, inout DailyForecast) -> Void = { _, _ in }) -> [DailyForecast] {
        let start = LocalTimeParser.day("2026-12-21", timeZone: facts.ground!.timeZone)!
        return (0..<12).map { index in
            var day = DailyForecast(date: start.addingTimeInterval(Double(index) * 86_400), minTemperature: Double(index) - 3, maxTemperature: Double(index) + 9,
                                    condition: .cloudy, precipitationProbability: 5)
            change(index, &day)
            return day
        }
    }

    func testTheComingDaysAreListedFromTodayAndTheMatchDayIsMarked() {
        var f = tomorrow()
        f.snapshot!.daily = days(f) { index, day in
            if index == 1 { (day.condition, day.precipitationProbability, day.maxWindKmh) = (.rain, 60, 50) }
            if index == 3 { (day.condition, day.precipitationProbability) = (.rain, 10) }
        }
        let coming = overview(f).comingDays
        XCTAssertEqual(coming.map(\.name), ["Bugün", "Yarın · maç günü", "24 Aralık Perşembe", "25 Aralık Cuma", "26 Aralık Cumartesi"])
        XCTAssertEqual(coming.map(\.words), ["Yağmur ihtimali %60 · kuvvetli rüzgâr", "Bulutlu", "Düşük yağış ihtimali", "Bulutlu", "Bulutlu"])
        XCTAssertEqual(coming.map(\.condition), [.rain, .cloudy, .cloudy, .cloudy, .cloudy])
        XCTAssertEqual(coming.map(\.temperatures), ["10° / -2°", "11° / -1°", "12° / 0°", "13° / 1°", "14° / 2°"])
        XCTAssertEqual(coming.prefix(2).map(\.accessibilityLabel), [
            "Bugün, yağmur ihtimali yüzde 60, kuvvetli rüzgâr, en yüksek 10 derece, en düşük eksi 2 derece",
            "Yarın, maç günü, bulutlu, en yüksek 11 derece, en düşük eksi 1 derece",
        ])
    }

    func testTheListReachesTheDayOfTheMatchOnlyInsideTheForecast() {
        func names(_ kickoff: String) -> [String] {
            var f = facts(Data.fixture(kickoff: Data.utc(kickoff)))
            f.snapshot = snapshot(f, days: days(f))
            return overview(f).comingDays.map(\.name)
        }
        let five = ["Bugün", "Yarın", "24 Aralık Perşembe", "25 Aralık Cuma", "26 Aralık Cumartesi"]
        XCTAssertEqual(names("2026-12-28T17:00:00Z"), five + ["27 Aralık Pazar", "28 Aralık Pazartesi · maç günü"])
        XCTAssertEqual(names("2027-01-01T17:00:00Z"), five, "beyond the forecast, though the data has that day")
        XCTAssertEqual(names("2027-01-16T16:00:00Z"), five)
        XCTAssertEqual(names("2026-12-22T06:10:00Z"), [], "about over: nothing left to say")
    }

    func testAMatchWeeksAwayStillSaysThatItsOwnForecastIsNotThere() {
        var f = facts(Data.fixture(kickoff: Data.utc("2027-01-16T16:00:00Z")))
        f.snapshot = snapshot(f, days: days(f))
        let o = overview(f)
        XCTAssertEqual(o.summary, "Hava tahmini maça yaklaşık 10 gün kala geliyor.")
        XCTAssertNil(o.condition)
        XCTAssertEqual(o.hours, [])
        f.snapshot = nil
        f.forecastError = .network
        XCTAssertEqual(overview(f).summary, "Hava tahmini maça yaklaşık 10 gün kala geliyor.")
        XCTAssertEqual(overview(f).comingDays, [])
    }

    func testInTheEveningTodayIsWhatIsLeftOfIt() {
        // 21.00 on the 23rd: the rain of that morning is over, and so is the forecast's freshness.
        let evening = Data.utc("2026-12-23T18:00:00Z")
        var f = facts(Data.fixture(kickoff: Data.utc("2027-01-16T16:00:00Z")), now: evening)
        f.snapshot = snapshot(f, days: days(f) { index, day in
            if index == 2 { (day.condition, day.precipitationProbability, day.maxWindKmh) = (.rain, 90, 50) }
        }) { index, hour in
            if index < 6 { (hour.condition, hour.precipitationProbability, hour.precipitationMm) = (.rain, 90, 2) }
        }
        let o = overview(f, now: evening)
        XCTAssertEqual(o.comingDays.first?.name, "Bugün")
        XCTAssertEqual(o.comingDays.first?.words, "Parçalı bulutlu")
        XCTAssertEqual(o.comingDays.first?.condition, .partlyCloudy)
        XCTAssertEqual(o.comingDays.prefix(2).map(\.isDay), [false, true])
        // There is no forecast of the match that could be old; that of the days is, and that is said beside them.
        XCTAssertEqual(o.notices, ["Bundan önce listede olmayan bir maç olabilir"])
        XCTAssertEqual(o.comingNote, "Bu tahmin güncel olmayabilir. İleriki günlerin tahmini değişebilir.")
        XCTAssertEqual(overview(f, now: now).comingNote, "İleriki günlerin tahmini değişebilir.")
    }

    func testTheDaysHaveTheirDatesWhileTheGroundHasAnotherOne() {
        // 00.30 on Wednesday in Istanbul, 21.30 on Tuesday in London.
        let night = Data.utc("2026-12-22T21:30:00Z")
        var f = facts(Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-24T20:00:00Z")), now: night)
        f.snapshot = snapshot(f, days: days(f))
        XCTAssertEqual(overview(f, now: night).comingDays.map(\.name),
                       ["22 Aralık Salı", "23 Aralık Çarşamba", "24 Aralık Perşembe · maç günü", "25 Aralık Cuma", "26 Aralık Cumartesi"])
        XCTAssertEqual(overview(f, now: night, zone: TimeZone(identifier: "Europe/London")!).comingDays.prefix(2).map(\.name), ["Bugün", "Yarın"])
    }

    func testOldAndSampleDataAreNamed() {
        var f = facts(Data.fixture(kickoff: tomorrowEvening), updated: now.addingTimeInterval(-73 * 3600))
        f.snapshot = snapshot(f, source: .demo)
        XCTAssertEqual(overview(f).notices, ["Örnek veri — gerçek maç değil", "Maç bilgisi birkaç gündür yenilenmedi"])
        XCTAssertEqual(overview(tomorrow(), now: now.addingTimeInterval(4 * 3600)).notices, ["Hava tahmini güncel olmayabilir"])
    }

    func testTheAgeOfTheFixturesIsWrittenOnTheUsersClock() {
        XCTAssertEqual(MatchDayTexts.fixturesUpdated(now, timeZone: istanbul), "Maç bilgisi güncellemesi: 22 Aralık 12.00")
    }

    // MARK: - Sample data

    private struct SampleWeather: WeatherRepository {
        let now: Date
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            MockWeatherData.snapshot(.sunny, now: now, place: place)
        }
    }

    func testTheSampleMatchIsTomorrowEveningAtHomeAndSaysItIsNotReal() async throws {
        let now = now
        let service = MatchDayService.demo(weather: SampleWeather(now: now), catalog: Data.catalog, now: { now })
        let report = try await service.report(for: Data.arsenal, userZone: istanbul)
        let o = report.overview
        XCTAssertEqual(o.title, "Arsenal – Örnekspor")
        XCTAssertEqual(o.competition, "Örnek Lig")
        XCTAssertEqual(o.when, "Yarın · 23.00")
        XCTAssertEqual(o.groundClock, "Stadın saatiyle 20.00")
        XCTAssertEqual(o.place, "Emirates Stadium · Evinde")
        XCTAssertEqual(o.notices, ["Örnek veri — gerçek maç değil"])
        XCTAssertEqual(o.hours.count, 4)
        XCTAssertEqual(o.comingDays.map(\.name), ["Bugün", "Yarın · maç günü", "24 Aralık Perşembe", "25 Aralık Cuma", "26 Aralık Cumartesi"])
        XCTAssertTrue(report.briefing.sentences.contains { $0.contains("son 5 günde toplam yaklaşık 7 milimetre") })
        XCTAssertTrue(report.briefing.sentences.contains("Bu cevap örnek verilere dayanıyor."))
    }

    func testTheSampleWorksForEveryClubOfTheRealCatalog() async throws {
        let now = now
        let service = MatchDayService.demo(weather: SampleWeather(now: now), now: { now })
        for club in ClubCatalog.bundled.clubs {
            let report = try await service.report(for: club, userZone: istanbul)
            XCTAssertEqual(report.overview.title, "\(club.name) – Örnekspor")
            XCTAssertEqual(report.overview.hours.count, 4, club.name)
        }
    }

    func testTheClubTableIsReadWithTheFirstReportNotBefore() async throws {
        final class Reads: @unchecked Sendable { var count = 0 }
        let now = now, reads = Reads()
        @Sendable func read() -> ClubCatalog { reads.count += 1; return Data.catalog }
        let service = MatchDayService.demo(weather: SampleWeather(now: now), catalog: read(), now: { now })
        XCTAssertEqual(reads.count, 0)
        _ = try await service.report(for: Data.arsenal, userZone: istanbul)
        XCTAssertGreaterThan(reads.count, 0)
    }

    // MARK: - Club picker

    func testSearchAlsoFindsALaterWordOfTheNameAfterTheOnesThatStartWithIt() {
        let clubs = [("Atlético Madrid", "a"), ("Madrid United", "b"), ("Real Madrid", "c"), ("Manchester City", "d")].map {
            Club(id: $0.1, name: $0.0, stadium: Data.arsenal.stadium)
        }
        let catalog = ClubCatalog(clubs: clubs)
        XCTAssertEqual(catalog.search("madrid").map(\.id), ["b", "a", "c"])
        XCTAssertEqual(catalog.search("cit").map(\.id), ["d"])
        XCTAssertEqual(catalog.search("adrid"), [])
        XCTAssertEqual(ClubCatalog.bundled.search("").prefix(4).map(\.name), ["Fenerbahçe", "Galatasaray", "Beşiktaş", "Trabzonspor"])
        XCTAssertEqual(ClubCatalog.bundled.search("karagümrük").map(\.name), ["Fatih Karagümrük"])
    }
}
