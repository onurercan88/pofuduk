import XCTest
@testable import PofudukCore

/// The words about a match (`MatchDayFacts` + `MatchDayCommentary`); mirrored by the Android `MatchDayCommentaryTest`
/// with the same inputs and the same sentences: change one side, change the other.
final class MatchDayCommentaryTests: XCTestCase {
    private typealias Data = MatchDayTestData
    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    /// Tuesday 22 December 2026, 12.00 in Istanbul.
    private let now = MatchDayTestData.utc("2026-12-22T09:00:00Z")
    /// The next day, 20.00 in Istanbul.
    private let tomorrowEvening = MatchDayTestData.utc("2026-12-23T17:00:00Z")

    // MARK: - Builders

    private func facts(_ fixture: MatchFixture?, club: Club = MatchDayTestData.fenerbahce, now: Date? = nil, updated: Date? = nil,
                       catalog: ClubCatalog = MatchDayTestData.catalog) -> MatchDayFacts {
        let at = now ?? self.now
        return MatchDayFacts(club: club, answer: NextMatchResponse(club: club.id, generatedAt: updated ?? at, match: fixture),
                             catalog: catalog, now: at)
    }

    /// Hourly forecast from 00.00 UTC of `kickoff`'s day for two days; `change` edits the hours it wants (UTC hour index).
    private func snapshot(_ facts: MatchDayFacts, day: String, temperature: Double = 14, condition: WeatherCondition = .partlyCloudy,
                          hourCount: Int = 48, days: [DailyForecast] = [], retrieved: Date? = nil, source: WeatherDataSource = .openMeteo,
                          change: (Int, inout HourlyForecast) -> Void = { _, _ in }) -> WeatherSnapshot {
        let start = Data.utc("\(day)T00:00:00Z")
        let hours = (0..<hourCount).map { index -> HourlyForecast in
            var hour = HourlyForecast(time: start.addingTimeInterval(Double(index) * 3600), temperature: temperature, feelsLike: temperature,
                                      condition: condition, precipitationProbability: 5, precipitationMm: 0, windSpeedKmh: 10, windGustKmh: 20)
            change(index, &hour)
            return hour
        }
        let at = retrieved ?? now
        return WeatherSnapshot(place: facts.ground!, current: CurrentWeather(time: at, temperature: temperature, feelsLike: temperature,
                                                                            condition: condition, humidity: 60, windSpeedKmh: 10),
                               hourly: hours, daily: days, source: source, retrievedAt: at, expiresAt: at.addingTimeInterval(3 * 3600))
    }

    private func pastDays(_ amounts: [Double?], highs: [Double]) -> PastWeather {
        PastWeather(days: zip(amounts, highs).enumerated().map { index, day in
            DailyForecast(date: Data.utc("2026-12-16T21:00:00Z").addingTimeInterval(Double(index) * 86_400), minTemperature: day.1 - 5,
                          maxTemperature: day.1, condition: .cloudy, precipitationSumMm: day.0)
        }, retrievedAt: now)
    }

    private func say(_ facts: MatchDayFacts, now: Date? = nil, zone: TimeZone? = nil) -> Briefing {
        MatchDayCommentary().briefing(for: facts, now: now ?? self.now, userZone: zone ?? istanbul)
    }

    /// Kasımpaşa – Fenerbahçe tomorrow at 20.00, with a forecast that `change` edits.
    private func tomorrow(temperature: Double = 14, condition: WeatherCondition = .partlyCloudy, hourCount: Int = 48,
                          change: (Int, inout HourlyForecast) -> Void = { _, _ in }) -> MatchDayFacts {
        var f = facts(Data.fixture(kickoff: tomorrowEvening))
        f.snapshot = snapshot(f, day: "2026-12-23", temperature: temperature, condition: condition, hourCount: hourCount, change: change)
        return f
    }

    /// The sentences after the three about the match itself.
    private func weather(_ facts: MatchDayFacts) -> [String] { Array(say(facts).sentences.dropFirst(3)) }

    // MARK: - The match

    func testTellsTheWholeStoryOfAnAwayMatch() {
        var f = tomorrow(temperature: 6, condition: .clear) { _, hour in hour.feelsLike = 2 }
        f.past = pastDays([7.4, 0, 0, 4.6, 0], highs: [11.2, 10.1, 8.4, 6.6, 7.7])
        let briefing = say(f)
        XCTAssertEqual(briefing.sentences, [
            "Sıradaki Süper Lig maçı Kasımpaşa ile Fenerbahçe arasında.",
            "Maç yarın, başlama saati 20.00.",
            "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
            "Maç saatinde hava açık, sıcaklık 6 derece, hissedilen 2 derece.",
            "Maç sırasında yağış beklenmiyor.",
            "Tribün buz gibi olabilir, stada gideceksen kat kat giyin.",
            "Stadın çevresine son 5 günde toplam yaklaşık 12 milimetre yağış düştü, gündüz en yüksek sıcaklık 7 ile 11 derece arasındaydı.",
        ])
        XCTAssertEqual(briefing.theme, .night)
        XCTAssertEqual(briefing.restingMood, .happy)
        XCTAssertEqual(f.side, .away)
        XCTAssertEqual(f.hours.map(\.time), (16...19).map { Data.utc("2026-12-23T\($0):00:00Z") })
    }

    func testAHomeMatchTodayAndAMatchLaterInTheWeek() {
        let home = Data.fixture(home: "Fenerbahce", away: "Rapid Wien", kickoff: Data.utc("2026-12-22T17:45:00Z"))
        XCTAssertEqual(Array(say(facts(home)).sentences.prefix(3)), [
            "Sıradaki Süper Lig maçı Fenerbahçe ile Rapid Wien arasında.", "Maç bugün, başlama saati 20.45.",
            "Fenerbahçe kendi evinde, stat Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi.",
        ])
        let sunday = say(facts(Data.fixture(kickoff: Data.utc("2026-12-27T13:00:00Z")))).sentences
        XCTAssertEqual(sunday[1], "Maç 27 Aralık Pazar günü, başlama saati 16.00.")
        let newYear = say(facts(Data.fixture(kickoff: Data.utc("2027-01-01T08:30:00Z")))).sentences
        XCTAssertEqual(newYear[1], "Maç 1 Ocak Cuma günü, başlama saati 11.30.")
    }

    /// The Odds API lists no Turkish Cup and the league only round by round: on 2026-12-22 its next match of Fenerbahçe was
    /// in the Champions League four weeks later, with a cup match the same evening and a league round before it.
    func testTheNextMatchIsTheNextOneOfItsCompetition() {
        var match = Data.fixture(home: "Fenerbahce", away: "Villarreal", kickoff: Data.utc("2027-01-20T17:45:00Z"), uefa: true)
        match.competition = "UEFA Şampiyonlar Ligi"
        XCTAssertEqual(Array(say(facts(match)).sentences.prefix(3)), [
            "Sıradaki UEFA Şampiyonlar Ligi maçı Fenerbahçe ile Villarreal arasında.", "Maç 20 Ocak Çarşamba günü, başlama saati 20.45.",
            "Bundan önce listemde olmayan bir maç daha olabilir.",
        ])
        match.competition = nil
        XCTAssertEqual(say(facts(match)).sentences[0], "Sıradaki maç Fenerbahçe ile Villarreal arasında.")
        func cautions(_ kickoff: String) -> Bool { say(facts(Data.fixture(kickoff: Data.utc(kickoff)))).sentences.contains { $0.contains("listemde olmayan") } }
        XCTAssertFalse(cautions("2026-12-29T17:00:00Z"))   // a week later: the usual rhythm
        XCTAssertTrue(cautions("2026-12-30T17:00:00Z"))
    }

    func testAFarKickoffIsCalledProvisionalAndHasNoForecastYet() {
        var f = facts(Data.fixture(kickoff: Data.utc("2027-01-10T16:00:00Z")))
        f.past = pastDays([0, 0, 0, 0, 0], highs: [9, 9, 9, 9, 9])
        let sentences = say(f).sentences
        XCTAssertEqual(sentences, [
            "Sıradaki Süper Lig maçı Kasımpaşa ile Fenerbahçe arasında.",
            "Maç 10 Ocak Pazar günü, başlama saati şimdilik 19.00.",
            "Bundan önce listemde olmayan bir maç daha olabilir.",
            "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
            "Hava tahmini maça yaklaşık 10 gün kala geliyor, o zaman tekrar bakalım.",
        ], "the last days say nothing about a match weeks away")
    }

    func testAnUnknownTimeIsSaidAndTheDayIsTold() {
        var f = facts(Data.fixture(dateOnly: "2026-12-26"))
        let start = LocalTimeParser.day("2026-12-26", timeZone: istanbul)!
        f.snapshot = snapshot(f, day: "2026-12-23", days: [
            DailyForecast(date: start.addingTimeInterval(-86_400), minTemperature: 20, maxTemperature: 30, condition: .clear),
            DailyForecast(date: start, minTemperature: -2, maxTemperature: 3.4, condition: .cloudy, precipitationProbability: 10, precipitationSumMm: 0, maxWindKmh: 18),
        ])
        XCTAssertEqual(Array(say(f).sentences.dropFirst()), [
            "Maç 26 Aralık Cumartesi günü, saati henüz kesinleşmedi.",
            "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
            "O gün hava bulutlu, sıcaklık eksi 2 ile 3 derece arasında.",
            "Yağış beklenmiyor.",
            "Tribün buz gibi olabilir, stada gideceksen kat kat giyin.",
            "Maça daha birkaç gün var, tahmin değişebilir.",
        ])
        XCTAssertEqual(f.hours, [])
        // The placeholder "midnight UTC" is no time either.
        let placeholder = say(facts(Data.fixture(kickoff: Data.utc("2026-12-26T00:00:00Z")))).sentences
        XCTAssertEqual(placeholder[1], "Maç 26 Aralık Cumartesi günü, saati henüz kesinleşmedi.")
    }

    func testAMatchAbroadIsToldInBothClocks() {
        // 20.00 in London is 23.00 in Istanbul.
        let fixture = Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-23T20:00:00Z"), uefa: true)
        let sentences = say(facts(fixture)).sentences
        XCTAssertEqual(sentences[1], "Maç yarın, başlama saati senin saatinle 23.00, stadın saatiyle 20.00.")
        XCTAssertEqual(sentences[2], "Fenerbahçe deplasmanda, stat Emirates Stadium.")
        // 22.30 in London is already the day after in Istanbul: the user's day is told.
        let late = Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-23T22:30:00Z"), uefa: true)
        XCTAssertEqual(say(facts(late)).sentences[1], "Maç 24 Aralık Perşembe günü, başlama saati senin saatinle 01.30, stadın saatiyle yarın 22.30.")
        // Tomorrow at 04.00 in Melbourne is today at 20.00 in Istanbul.
        let evening = facts(Data.fixture(kickoff: Data.utc("2026-12-22T17:00:00Z")))
        XCTAssertEqual(say(evening, zone: TimeZone(identifier: "Australia/Melbourne")!).sentences[1],
                       "Maç yarın, başlama saati senin saatinle 04.00, stadın saatiyle bugün 20.00.")
        let friday = Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-25T22:30:00Z"), uefa: true)
        XCTAssertEqual(say(facts(friday)).sentences[1],
                       "Maç 26 Aralık Cumartesi günü, başlama saati senin saatinle 01.30, stadın saatiyle 25 Aralık Cuma günü 22.30.")
        // A user in London sees one clock.
        XCTAssertEqual(say(facts(fixture), zone: TimeZone(identifier: "Europe/London")!).sentences[1], "Maç yarın, başlama saati 20.00.")
    }

    func testADateWithoutATimeIsToldAsWrittenWhereverTheUserIs() {
        // Midnight of the 24th in London is 03.00 of the 24th in Istanbul, and still the 23rd in New York.
        let fixture = Data.fixture(home: "Arsenal", dateOnly: "2026-12-24")
        for zone in ["Europe/Istanbul", "America/New_York", "Asia/Tokyo"] {
            XCTAssertEqual(say(facts(fixture), zone: TimeZone(identifier: zone)!).sentences[1],
                           "Maç 24 Aralık Perşembe günü, saati henüz kesinleşmedi.", zone)
        }
    }

    func testOnNeutralGroundNobodyIsAtHome() {
        let named = facts(Data.fixture(home: "Fenerbahçe", away: "Galatasaray", kickoff: tomorrowEvening, venueName: "Papara Park"))
        XCTAssertNil(named.side)
        XCTAssertEqual(say(named).sentences[2], "Maçın oynanacağı stat Papara Park.")
        let own = facts(Data.fixture(home: "Galatasaray", kickoff: tomorrowEvening, venueName: "RAMS Park"))
        XCTAssertEqual(own.side, .away)
        XCTAssertEqual(say(own).sentences[2], "Fenerbahçe deplasmanda, stat RAMS Park.")
    }

    func testAGroundTheTableDoesNotKnowMakesTheHomeGroundOnlyProbable() {
        func third(_ venueName: String) -> String {
            say(facts(Data.fixture(home: "Fenerbahçe", away: "Galatasaray", kickoff: tomorrowEvening, venueName: venueName))).sentences[2]
        }
        XCTAssertEqual(third("Al-Awwal Park"), "Maçın oynanacağı stat büyük ihtimalle Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi.")
        XCTAssertEqual(third("Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi, İstanbul"),
                       "Fenerbahçe kendi evinde, stat Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi.")
    }

    func testCoordinatesOfTheHomeGroundKeepItAHomeMatchAndItsClock() {
        // About 300 m from the table's point; the name is not in the table.
        let near = facts(Data.fixture(home: "Fenerbahçe", away: "Galatasaray", kickoff: tomorrowEvening, venueName: "Kadıköy", lat: 40.99, lon: 29.036))
        XCTAssertEqual(near.side, .home)
        XCTAssertEqual(near.ground?.timeZoneIdentifier, "Europe/Istanbul")
        XCTAssertEqual(say(near).sentences[2], "Fenerbahçe kendi evinde, stat Kadıköy.")
        // Coordinates without a name: nothing to call the ground.
        let unnamed = facts(Data.fixture(home: "Fenerbahçe", away: "Galatasaray", kickoff: tomorrowEvening, lat: 40.99, lon: 29.036))
        XCTAssertEqual(say(unnamed).sentences[2], "Fenerbahçe kendi evinde.")
        XCTAssertEqual(unnamed.ground?.name, "Fenerbahçe")
        // Far from every ground in the table: whose clock it runs on is unknown, so no weather is told.
        let far = facts(Data.fixture(home: "Fenerbahçe", away: "Galatasaray", kickoff: tomorrowEvening, venueName: "Al-Awwal Park", lat: 24.7, lon: 46.7))
        XCTAssertNil(far.ground)
        XCTAssertNil(far.side)
        XCTAssertEqual(say(far).sentences.suffix(2), ["Maçın oynanacağı stat Al-Awwal Park.", "Bu stadın hava durumunu henüz söyleyemiyorum."])
    }

    func testAnUnknownHomeClubHasNoGroundAndIsWrittenAsTheSourceWritesIt() {
        let f = facts(Data.fixture(home: "Bodø/Glimt", kickoff: tomorrowEvening))
        XCTAssertEqual(f.side, .away)
        XCTAssertNil(f.ground)
        let briefing = say(f)
        XCTAssertEqual(briefing.sentences, [
            "Sıradaki Süper Lig maçı Bodø/Glimt ile Fenerbahçe arasında.", "Maç yarın, başlama saati 20.00.", "Fenerbahçe deplasmanda.",
            "Bu maçın stadını bulamadım, o yüzden havasını söyleyemiyorum.",
        ])
        XCTAssertEqual(briefing.restingMood, .idle)
    }

    func testAClubFoundByTheStartOfItsNameIsOnlyProbable() {
        let f = facts(Data.fixture(home: "Trabzon", kickoff: tomorrowEvening))
        XCTAssertEqual(f.homeName, "Trabzon")
        XCTAssertEqual(say(f).sentences[2], "Fenerbahçe deplasmanda, stat büyük ihtimalle Papara Park.")
    }

    func testNoMatchAPassedMatchAndOldFixtures() {
        XCTAssertEqual(say(facts(nil)).sentences, ["Fenerbahçe için önümüzdeki haftalarda kayıtlı bir maç bulamadım.", "Fikstür belli olunca buradan söylerim."])
        let passed = facts(Data.fixture(kickoff: Data.utc("2026-12-22T05:59:59Z")))
        XCTAssertEqual(passed.plan, .passed)
        XCTAssertEqual(say(passed).sentences, ["Fenerbahçe için sıradaki maçın bilgisi henüz gelmedi.", "Biraz sonra tekrar bakalım."])
        let old = "Maç bilgisi birkaç gündür yenilenmedi, gün ve saat değişmiş olabilir."
        let limit = now.addingTimeInterval(-72 * 3600)
        XCTAssertFalse(say(facts(Data.fixture(kickoff: tomorrowEvening), updated: limit)).sentences.contains(old))
        XCTAssertEqual(say(facts(Data.fixture(kickoff: tomorrowEvening), updated: limit.addingTimeInterval(-1))).sentences[2], old)
        XCTAssertEqual(say(facts(nil, updated: limit.addingTimeInterval(-1))).sentences, [
            "Fenerbahçe için önümüzdeki haftalarda kayıtlı bir maç bulamadım.", "Maç bilgisi birkaç gündür yenilenmedi, yeni maçlar eklenmiş olabilir.",
        ])
    }

    // MARK: - The weather in the hours of the match

    func testRainInTheFirstHourIsToldWithItsChanceNotAsASky() {
        let f = tomorrow { index, hour in
            guard index >= 17 else { return }
            hour.condition = .rain; hour.precipitationProbability = 80; hour.precipitationMm = 3
        }
        let briefing = say(f)
        XCTAssertEqual(Array(briefing.sentences.dropFirst(3)), [
            "Maç saatinde sıcaklık 14 derece.", "Maç sırasında yağmur bekleniyor, ihtimal yüzde 80.",
            "Zemin ıslak olabilir, stada gideceksen yağmurluğunu al.",
        ])
        XCTAssertEqual(briefing.theme, .rainy)
    }

    func testRainThatStartsLaterHeavyLightAndPossibleRain() {
        let later = tomorrow { index, hour in
            if index == 18 { hour.condition = .heavyRain; hour.precipitationProbability = 90; hour.precipitationMm = 9 }
        }
        XCTAssertEqual(weather(later), [
            "Maç saatinde hava parçalı bulutlu, sıcaklık 14 derece.", "Maçın ilerleyen dakikalarında kuvvetli yağmur bekleniyor, ihtimal yüzde 90.",
            "Zemin ağırlaşabilir, stada gideceksen yağmurluğunu al.",
        ])
        let possible = tomorrow { index, hour in
            if index == 17 { hour.condition = .drizzle; hour.precipitationProbability = 40; hour.precipitationMm = 0.3 }
        }
        XCTAssertEqual(weather(possible), [
            "Maç saatinde sıcaklık 14 derece.", "Maç sırasında hafif yağmur ihtimali var, yüzde 40.", "Stada gideceksen yağmurluğun yanında olsun.",
        ])
        let slight = tomorrow { index, hour in
            if index == 17 { hour.condition = .rain; hour.precipitationProbability = 20; hour.precipitationMm = 0.2 }
        }
        XCTAssertEqual(weather(slight), [
            "Maç saatinde sıcaklık 14 derece.", "Maç sırasında düşük bir yağış ihtimali var.", "Hava serin, stada gideceksen üzerine bir şey al.",
        ])
    }

    func testRainBeforeAndAfterTheMatchIsNotToldAsRainInTheMatch() {
        let f = tomorrow(temperature: 18) { index, hour in
            if index == 16 || index == 19 { hour.condition = .rain; hour.precipitationProbability = 95; hour.precipitationMm = 5 }
        }
        XCTAssertEqual(weather(f), [
            "Maç saatinde hava parçalı bulutlu, sıcaklık 18 derece.", "Maç sırasında yağış beklenmiyor.", "Futbol için güzel bir hava görünüyor.",
        ])
        // 20.30: the match runs into the third hour.
        var half = facts(Data.fixture(kickoff: tomorrowEvening.addingTimeInterval(1800)))
        half.snapshot = snapshot(half, day: "2026-12-23", temperature: 18) { index, hour in
            if index == 19 { hour.condition = .rain; hour.precipitationProbability = 95; hour.precipitationMm = 5 }
        }
        XCTAssertEqual(weather(half)[1], "Maçın ilerleyen dakikalarında yağmur bekleniyor, ihtimal yüzde 95.")
    }

    func testSnowSleetHailAndThunder() {
        func last(_ condition: WeatherCondition, _ chance: Int) -> [String] {
            Array(weather(tomorrow(temperature: 1) { index, hour in
                if index >= 17 { hour.condition = condition; hour.precipitationProbability = chance; hour.precipitationMm = 1 }
            }).suffix(2))
        }
        XCTAssertEqual(last(.snow, 70), ["Maç sırasında kar yağışı bekleniyor, ihtimal yüzde 70.", "Stada gideceksen sıkı giyin, belki turuncu top bile görürüz."])
        XCTAssertEqual(last(.snow, 30), ["Maç sırasında kar yağışı ihtimali var, yüzde 30.", "Stada gideceksen sıkı giyin."])
        XCTAssertEqual(last(.sleet, 65), ["Maç sırasında karla karışık yağmur bekleniyor, ihtimal yüzde 65.", "Zemin ıslak olabilir, stada gideceksen sıkı giyin."])
        XCTAssertEqual(last(.hail, 60), ["Maç sırasında dolu yağışı bekleniyor, ihtimal yüzde 60.", "Stada gideceksen üstü kapalı bir yer seç."])
        XCTAssertEqual(last(.thunderstorm, 50), ["Maç sırasında gök gürültülü sağanak ihtimali var, yüzde 50.", "Gök gürültülü havada maç gecikebilir, yola çıkmadan önce duyurulara bak."])
        let storm = tomorrow { _, hour in hour.condition = .thunderstorm; hour.precipitationProbability = 90; hour.precipitationMm = 4 }
        XCTAssertEqual(say(storm).theme, .stormy)
        XCTAssertEqual(say(storm).restingMood, .warning)
    }

    /// (condition, chance, mm) of the match's hours from 20.00; dry clouds around them.
    private func hours(_ wet: [(WeatherCondition, Int, Double)], temperature: Double = 22, feelsLike: Double? = nil) -> MatchDayFacts {
        tomorrow(temperature: temperature, condition: .cloudy) { index, hour in
            hour.feelsLike = feelsLike ?? temperature
            guard wet.indices.contains(index - 17) else { return }
            (hour.condition, hour.precipitationProbability, hour.precipitationMm) = wet[index - 17]
        }
    }

    func testAThunderstormInAnyHourOfTheMatchIsToldBesideTheRain() {
        let delay = "Gök gürültülü havada maç gecikebilir, yola çıkmadan önce duyurulara bak."
        let after = hours([(.rain, 70, 3), (.thunderstorm, 55, 4)])
        XCTAssertEqual(weather(after), ["Maç saatinde sıcaklık 22 derece.", "Maç sırasında yağmur bekleniyor, ihtimal yüzde 70.",
                                        "Gök gürültülü sağanak ihtimali de var, yüzde 55.", delay])
        XCTAssertEqual(say(after).theme, .rainy) // the storm is only possible
        let likely = hours([(.rain, 60, 1), (.thunderstorm, 90, 8)])
        XCTAssertEqual(Array(weather(likely).dropFirst()), ["Maç sırasında hafif yağmur bekleniyor, ihtimal yüzde 60.",
                                                            "Gök gürültülü sağanak da bekleniyor, ihtimal yüzde 90.", delay])
        XCTAssertEqual(say(likely).theme, .stormy)
        XCTAssertEqual(say(likely).restingMood, .warning)
        let first = hours([(.thunderstorm, 50, 2), (.rain, 70, 3)])
        XCTAssertEqual(Array(weather(first).dropFirst()), ["Maç sırasında gök gürültülü sağanak ihtimali var, yüzde 50.",
                                                           "Yağmur da bekleniyor, ihtimal yüzde 70.", delay])
        // Rain that is only possible says nothing that the storm does not.
        XCTAssertEqual(weather(hours([(.cloudy, 5, 0), (.thunderstorm, 80, 4)]))[1], "Maçın ilerleyen dakikalarında gök gürültülü sağanak bekleniyor, ihtimal yüzde 80.")
        XCTAssertEqual(weather(hours([(.rain, 40, 1), (.thunderstorm, 80, 4)])).count, 3)
    }

    func testPossibleRainThatIsEarlierOrMoreProbableThanTheStormIsToldToo() {
        let delay = "Gök gürültülü havada maç gecikebilir, yola çıkmadan önce duyurulara bak."
        XCTAssertEqual(weather(hours([(.rain, 55, 3), (.thunderstorm, 30, 1)], temperature: 18)),
                       ["Maç saatinde sıcaklık 18 derece.", "Maç sırasında yağmur ihtimali var, yüzde 55.",
                        "Gök gürültülü sağanak ihtimali de var, yüzde 30.", delay])
        XCTAssertEqual(weather(hours([(.thunderstorm, 40, 1), (.rain, 55, 3)])),
                       ["Maç saatinde sıcaklık 22 derece.", "Maç sırasında gök gürültülü sağanak ihtimali var, yüzde 40.",
                        "Yağmur ihtimali de var, yüzde 55.", delay])
        // Later and less probable: the storm's sentence covers it.
        XCTAssertEqual(weather(hours([(.thunderstorm, 50, 1), (.rain, 40, 3)])).count, 3)
    }

    func testAStormThatIsHardlyPossibleIsNamedButNotShown() {
        let f = hours([(.thunderstorm, 20, 0.3)])
        XCTAssertEqual(weather(f), ["Maç saatinde sıcaklık 22 derece.", "Maç sırasında düşük bir gök gürültülü sağanak ihtimali var.",
                                    "Yola çıkmadan önce tahmine bir daha bak."])
        XCTAssertEqual(say(f).theme, .night)
        XCTAssertEqual(say(f).restingMood, .happy)
        // Not told beside likely rain, so not shown either.
        XCTAssertEqual(say(hours([(.thunderstorm, 20, 0.3), (.rain, 70, 3)])).theme, .rainy)
    }

    func testSnowAndRainInOneMatchAreToldAsBoth() {
        for wet: [(WeatherCondition, Int, Double)] in [[(.snow, 80, 1), (.rain, 70, 1)], [(.rain, 70, 1), (.snow, 80, 1)]] {
            XCTAssertEqual(weather(hours(wet, temperature: 1)).suffix(2),
                           ["Maç sırasında karla karışık yağmur bekleniyor, ihtimal yüzde 80.", "Zemin ıslak olabilir, stada gideceksen sıkı giyin."])
        }
    }

    func testWhatTheSourceDoesNotNameIsNotCalledRain() {
        XCTAssertEqual(weather(hours([(.cloudy, 50, 0.3), (.cloudy, 50, 0.3)], temperature: -6, feelsLike: -11)), [
            "Maç saatinde hava bulutlu, sıcaklık eksi 6 derece, hissedilen eksi 11 derece.", "Maç sırasında yağış ihtimali var, yüzde 50.",
            "Stada gideceksen sıkı giyin.",
        ])
        XCTAssertEqual(weather(hours([(.cloudy, 70, 1)])).suffix(2), ["Maç sırasında yağış bekleniyor, ihtimal yüzde 70.",
                                                                       "Zemin ıslak olabilir, stada gideceksen yağmurluğunu al."])
    }

    func testAChanceTheSourceDoesNotGiveIsNotInvented() {
        let f = tomorrow { index, hour in
            if index >= 17 { hour.condition = .rain; hour.precipitationProbability = nil; hour.precipitationMm = 3 }
        }
        XCTAssertEqual(weather(f)[1], "Maç sırasında yağmur bekleniyor.")
    }

    func testWindFogHeatAndCold() {
        XCTAssertEqual(weather(tomorrow { _, hour in hour.windSpeedKmh = 42; hour.windGustKmh = 65 }).suffix(2),
                       ["Rüzgâr saatte 42 kilometreye kadar çıkabilir, ani esintiler 65 kilometreyi bulabilir.", "Rüzgâr uzun topları şaşırtabilir."])
        XCTAssertEqual(weather(tomorrow { _, hour in hour.windSpeedKmh = nil; hour.windGustKmh = 61 }).suffix(2),
                       ["Ani esintiler saatte 61 kilometreyi bulabilir.", "Rüzgâr uzun topları şaşırtabilir."])
        XCTAssertEqual(weather(tomorrow { _, hour in hour.windSpeedKmh = 40; hour.windGustKmh = 44 })[2], "Rüzgâr saatte 40 kilometreye kadar çıkabilir.")
        XCTAssertEqual(weather(tomorrow(condition: .fog)), ["Maç saatinde hava sisli, sıcaklık 14 derece.", "Maç sırasında yağış beklenmiyor.", "Sis görüşü düşürebilir."])
        XCTAssertEqual(weather(tomorrow(temperature: 31)).last, "Hava çok sıcak olabilir, stada gideceksen bol su iç.")
        XCTAssertEqual(weather(tomorrow(temperature: 9.9)).last, "Tribün soğuk olabilir, stada gideceksen sıkı giyin.")
        XCTAssertEqual(weather(tomorrow(temperature: -4)).first, "Maç saatinde hava parçalı bulutlu, sıcaklık eksi 4 derece.")
    }

    func testFogThatComesLaterInTheMatchIsTold() {
        func foggy(_ temperature: Double) -> MatchDayFacts {
            tomorrow(temperature: temperature) { index, hour in if index == 18 { hour.condition = .fog } }
        }
        XCTAssertEqual(weather(foggy(18)), ["Maç saatinde hava parçalı bulutlu, sıcaklık 18 derece.", "Maç sırasında yağış beklenmiyor.",
                                            "Maçın ilerleyen dakikalarında sis olabilir.", "Sis görüşü düşürebilir."])
        XCTAssertEqual(weather(foggy(2)).suffix(2), ["Maçın ilerleyen dakikalarında sis olabilir.", "Tribün buz gibi olabilir, stada gideceksen kat kat giyin."])
        // Under way there is no remark any more, but the fog is still told.
        let started = Data.utc("2026-12-23T17:20:00Z")
        var f = facts(Data.fixture(kickoff: tomorrowEvening), now: started)
        f.snapshot = snapshot(f, day: "2026-12-23", retrieved: started) { index, hour in if index == 18 { hour.condition = .fog } }
        XCTAssertEqual(say(f, now: started).sentences.last, "Maçın kalanında sis olabilir.")
    }

    func testHeatCountsInEveryHourAndBeatsRainThatIsOnlyPossible() {
        let hot = "Hava çok sıcak olabilir, stada gideceksen bol su iç."
        let warmer = tomorrow { index, hour in
            hour.temperature = index >= 18 ? 31.2 : 29.4
            hour.feelsLike = hour.temperature
        }
        XCTAssertEqual(weather(warmer), ["Maç saatinde hava parçalı bulutlu, sıcaklık 29 derece.", "Maç sırasında yağış beklenmiyor.", hot])
        XCTAssertEqual(weather(hours([(.cloudy, 5, 0), (.drizzle, 30, 0.1)], temperature: 37)).suffix(2),
                       ["Maçın ilerleyen dakikalarında hafif yağmur ihtimali var, yüzde 30.", hot])
        XCTAssertEqual(weather(hours([(.rain, 80, 3)], temperature: 37)).last, "Zemin ıslak olabilir, stada gideceksen yağmurluğunu al.")
    }

    func testTheMostImportantRemarkComesFirst() {
        func remark(_ temperature: Double, _ condition: WeatherCondition = .partlyCloudy, wind: Double = 45, gust: Double = 60) -> String? {
            weather(tomorrow(temperature: temperature, condition: condition) { _, hour in hour.windSpeedKmh = wind; hour.windGustKmh = gust }).last
        }
        XCTAssertEqual(remark(-8), "Tribün buz gibi olabilir, stada gideceksen kat kat giyin.")
        XCTAssertEqual(remark(39), "Hava çok sıcak olabilir, stada gideceksen bol su iç.")
        XCTAssertEqual(remark(-7, .fog, wind: 5, gust: 10), "Tribün buz gibi olabilir, stada gideceksen kat kat giyin.")
        // Wind that is dangerous beats even the rain, and nobody is happy about it.
        let danger = "Rüzgâr çok kuvvetli, stada gideceksen açık alanlarda dikkatli ol."
        XCTAssertEqual(remark(14, wind: 60, gust: 70), danger)
        XCTAssertEqual(remark(14, wind: 50, gust: 89), "Rüzgâr uzun topları şaşırtabilir.")
        XCTAssertEqual(remark(14, wind: 50, gust: 90), danger)
        let storm = tomorrow { index, hour in
            hour.windSpeedKmh = 75; hour.windGustKmh = 115
            if index >= 17 { hour.condition = .rain; hour.precipitationProbability = 80; hour.precipitationMm = 3 }
        }
        XCTAssertEqual(weather(storm).last, danger)
        XCTAssertEqual(say(storm).restingMood, .warning)
    }

    func testDaylightDecidesBetweenSunnyAndClear() {
        var f = facts(Data.fixture(kickoff: Data.utc("2026-12-23T11:00:00Z")))
        f.snapshot = snapshot(f, day: "2026-12-23", temperature: 18, condition: .clear)
        XCTAssertEqual(weather(f)[0], "Maç saatinde hava güneşli, sıcaklık 18 derece.")
        XCTAssertEqual(say(f).theme, .sunny)
    }

    func testNoRainIsOnlyPromisedWhenEveryHourOfTheMatchIsThere() {
        // The forecast ends with the first hour of the match.
        XCTAssertEqual(weather(tomorrow(temperature: 18, hourCount: 18)), ["Maç saatinde hava parçalı bulutlu, sıcaklık 18 derece.", "Futbol için güzel bir hava görünüyor."])
    }

    func testWithoutTheKickoffHourTheDayIsToldAndWithoutTheDayNothingIsInvented() {
        var f = tomorrow(hourCount: 10)
        XCTAssertEqual(weather(f), ["Bu maç için hava tahmini henüz yok."])
        let start = LocalTimeParser.day("2026-12-23", timeZone: istanbul)!
        f.snapshot?.daily = [DailyForecast(date: start, minTemperature: 12, maxTemperature: 21, condition: .rain, precipitationProbability: 70, precipitationSumMm: 6, maxWindKmh: 45)]
        XCTAssertEqual(weather(f), [
            "Yarın sıcaklık 12 ile 21 derece arasında.", "Yağmur bekleniyor, ihtimal yüzde 70.",
            "Rüzgâr saatte 45 kilometreye kadar çıkabilir.", "Zemin ıslak olabilir, stada gideceksen yağmurluğunu al.",
        ])
    }

    /// The match's day only, tomorrow.
    private func day(_ forecast: DailyForecast, kickoff: Date? = nil, hourCount: Int = 0) -> MatchDayFacts {
        var f = facts(kickoff.map { Data.fixture(kickoff: $0) } ?? Data.fixture(dateOnly: "2026-12-23"))
        f.snapshot = snapshot(f, day: "2026-12-23", hourCount: hourCount, days: [forecast])
        return f
    }

    func testAHotAFrostyAndAStormyDay() {
        let start = LocalTimeParser.day("2026-12-23", timeZone: istanbul)!
        func last(_ low: Double, _ high: Double, _ condition: WeatherCondition = .clear, chance: Int = 0, mm: Double = 0, wind: Double? = nil) -> [String] {
            weather(day(DailyForecast(date: start, minTemperature: low, maxTemperature: high, condition: condition, precipitationProbability: chance,
                                      precipitationSumMm: mm, maxWindKmh: wind))).suffix(2)
        }
        XCTAssertEqual(last(20, 38), ["Yağış beklenmiyor.", "Hava çok sıcak olabilir, stada gideceksen bol su iç."])
        XCTAssertEqual(last(20, 33), ["Yağış beklenmiyor.", "Futbol için güzel bir hava görünüyor."])
        XCTAssertEqual(last(-10, -4, .cloudy, chance: 70, mm: 2), ["Yağış bekleniyor, ihtimal yüzde 70.", "Zemin ıslak olabilir, stada gideceksen sıkı giyin."])
        XCTAssertEqual(last(10, 14, wind: 70), ["Rüzgâr saatte 70 kilometreye kadar çıkabilir.", "Rüzgâr çok kuvvetli, stada gideceksen açık alanlarda dikkatli ol."])
        XCTAssertEqual(last(18, 24, .thunderstorm, chance: 20, mm: 0.4), ["Düşük bir gök gürültülü sağanak ihtimali var.", "Yola çıkmadan önce tahmine bir daha bak."])
        XCTAssertEqual(last(18, 24, .thunderstorm, chance: 80, mm: 6)[0], "Gök gürültülü sağanak bekleniyor, ihtimal yüzde 80.")
    }

    func testHoursThatStopBeforeTheMatchDoNotPromiseADryDay() {
        // The hours end at noon in Istanbul: their amount (0 mm) is the morning's, the chance is the whole day's.
        let forecast = DailyForecast(date: LocalTimeParser.day("2026-12-23", timeZone: istanbul)!, minTemperature: 9, maxTemperature: 18, condition: .cloudy,
                                     precipitationProbability: 70, precipitationSumMm: 0)
        XCTAssertEqual(weather(day(forecast, kickoff: tomorrowEvening, hourCount: 10)), [
            "Yarın hava bulutlu, sıcaklık 9 ile 18 derece arasında.", "Yağış bekleniyor, ihtimal yüzde 70.",
            "Zemin ıslak olabilir, stada gideceksen yağmurluğunu al.",
        ])
        // Hours up to midnight there: the day's amount counts.
        XCTAssertEqual(weather(day(forecast, hourCount: 21))[1], "Yağış beklenmiyor.")
        XCTAssertEqual(weather(day(forecast, hourCount: 20))[1], "Yağış bekleniyor, ihtimal yüzde 70.")
    }

    func testTheGroundsDayIsNotCalledTheUsersDay() {
        // 01.30 on the 24th in Istanbul, 22.30 on the 23rd in London; the forecast has that day, not the hour.
        let london = TimeZone(identifier: "Europe/London")!
        var f = facts(Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-23T22:30:00Z"), uefa: true))
        f.snapshot = snapshot(f, day: "2026-12-23", hourCount: 0, days: [
            DailyForecast(date: LocalTimeParser.day("2026-12-23", timeZone: london)!, minTemperature: 1, maxTemperature: 4, condition: .cloudy),
        ])
        XCTAssertEqual(weather(f)[0], "Maç günü statta hava bulutlu, sıcaklık 1 ile 4 derece arasında.")
    }

    func testADayWithOnlyAChanceNamesNoKind() {
        var f = facts(Data.fixture(dateOnly: "2026-12-22"))
        let start = LocalTimeParser.day("2026-12-22", timeZone: istanbul)!
        f.snapshot = snapshot(f, day: "2026-12-22", hourCount: 0, days: [
            DailyForecast(date: start, minTemperature: 14.6, maxTemperature: 15.4, condition: .cloudy, precipitationProbability: 45, precipitationSumMm: 1),
        ])
        XCTAssertEqual(Array(say(f).sentences.dropFirst()), [
            "Maç bugün, saati henüz kesinleşmedi.", "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
            "Bugün hava bulutlu, sıcaklık 15 derece civarında.", "Yağış ihtimali var, yüzde 45.", "Stada gideceksen yağmurluğun yanında olsun.",
        ])
    }

    func testAMatchThatHasStartedIsToldFromNowOn() {
        let started = Data.utc("2026-12-23T18:10:00Z")
        var f = facts(Data.fixture(kickoff: tomorrowEvening), now: started)
        f.snapshot = snapshot(f, day: "2026-12-23", retrieved: started) { index, hour in
            if index == 17 { hour.condition = .rain; hour.precipitationProbability = 90; hour.precipitationMm = 3 }
        }
        XCTAssertEqual(say(f, now: started).sentences, [
            "Programa göre Kasımpaşa ile Fenerbahçe maçının başlama saati bugün 20.00.",
            "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
            "Statta şu sıralar hava parçalı bulutlu, sıcaklık 14 derece.",
            "Maçın kalanında yağış beklenmiyor.",
        ])
        // Two and a half hours in: no hour of the match is left.
        let late = Data.utc("2026-12-23T19:30:00Z")
        XCTAssertEqual(say(f, now: late).sentences.count, 2)
        // After midnight it was yesterday.
        let night = facts(Data.fixture(kickoff: Data.utc("2026-12-23T19:00:00Z")), now: Data.utc("2026-12-23T21:30:00Z"))
        XCTAssertEqual(say(night, now: Data.utc("2026-12-23T21:30:00Z")).sentences[0], "Programa göre Kasımpaşa ile Fenerbahçe maçının başlama saati dün 22.00.")
    }

    func testAnOldForecastThatIsNotToldIsNotExcused() {
        // Two hours in, without a connection: nothing about the weather is said, so nothing about its age either.
        let late = Data.utc("2026-12-23T19:10:00Z")
        var f = facts(Data.fixture(kickoff: tomorrowEvening), now: late)
        f.snapshot = snapshot(f, day: "2026-12-23", retrieved: late.addingTimeInterval(-4 * 3600), source: .demo)
        XCTAssertEqual(say(f, now: late).sentences, [
            "Programa göre Kasımpaşa ile Fenerbahçe maçının başlama saati bugün 20.00.", "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.",
        ])
    }

    func testAMatchUnderWayWhoseHourIsMissingIsToldByItsDay() {
        let started = Data.utc("2026-12-23T17:20:00Z")
        var f = facts(Data.fixture(kickoff: tomorrowEvening), now: started)
        f.snapshot = snapshot(f, day: "2026-12-23", hourCount: 0, days: [
            DailyForecast(date: LocalTimeParser.day("2026-12-23", timeZone: istanbul)!, minTemperature: 9, maxTemperature: 12, condition: .rain,
                          precipitationProbability: 80, precipitationSumMm: 4),
        ], retrieved: started)
        // No advice any more: whoever goes has gone.
        XCTAssertEqual(Array(say(f, now: started).sentences.dropFirst(2)), ["Bugün sıcaklık 9 ile 12 derece arasında.", "Yağmur bekleniyor, ihtimal yüzde 80."])
        f.snapshot?.daily = []
        XCTAssertEqual(Array(say(f, now: started).sentences.dropFirst(2)), ["Bu maç için hava tahmini henüz yok."])
    }

    func testAnUncertainForecastFromThreeDaysAhead() {
        for (kickoff, isUncertain) in [("2026-12-24T17:00:00Z", false), ("2026-12-25T17:00:00Z", true)] {
            var f = facts(Data.fixture(kickoff: Data.utc(kickoff)))
            f.snapshot = snapshot(f, day: "2026-12-24")
            XCTAssertEqual(say(f).sentences.contains("Maça daha birkaç gün var, tahmin değişebilir."), isUncertain, kickoff)
        }
    }

    func testAFailedForecastAnOldOneAndSampleDataAreSaid() {
        var f = facts(Data.fixture(kickoff: tomorrowEvening))
        f.forecastError = .rateLimited
        XCTAssertEqual(weather(f), ["Stadın hava tahminine şu an ulaşamadım.", WeatherError.rateLimited.turkishExplanation])
        f.snapshot = snapshot(f, day: "2026-12-23", temperature: 18, retrieved: now.addingTimeInterval(-4 * 3600), source: .demo)
        XCTAssertEqual(weather(f).suffix(2), ["Bu bilgiler güncel olmayabilir.", "Bu cevap örnek verilere dayanıyor."])
    }

    // MARK: - The last days

    func testTheLastDaysNeedFiveDaysAndEveryAmountForATotal() {
        func told(_ amounts: [Double?], _ highs: [Double]) -> String? {
            var f = facts(Data.fixture(kickoff: tomorrowEvening))
            f.past = pastDays(amounts, highs: highs)
            let sentences = say(f).sentences
            return sentences.count == 6 ? sentences[5] : nil
        }
        XCTAssertEqual(told([0, 0, 0.3, 0.2, 0], [-3, 2, 1, 0, 1]), "Stadın çevresinde son 5 gün neredeyse yağışsız geçti, gündüz en yüksek sıcaklık eksi 3 ile 2 derece arasındaydı.")
        XCTAssertEqual(told([0, nil, 9, 0, 0], [8, 9, 10, 11, 12]), "Stadın çevresinde son 5 günde gündüz en yüksek sıcaklık 8 ile 12 derece arasındaydı.")
        XCTAssertNil(told([5, 5, 5, 5], [8, 9, 10, 11]))
    }

    func testTheLastDaysAreToldOnlyWhenTheMatchIsNear() {
        func tells(_ kickoff: String) -> Bool {
            var f = facts(Data.fixture(kickoff: Data.utc(kickoff)))
            f.past = pastDays([0, 0, 0, 0, 0], highs: [9, 9, 9, 9, 9])
            XCTAssertEqual(MatchDayCommentary().tellsPastDays(f, now: now, userZone: istanbul), say(f).sentences.contains { $0.contains("son 5 gün") })
            return say(f).sentences.contains { $0.contains("son 5 gün") }
        }
        XCTAssertTrue(tells("2026-12-22T17:00:00Z"))
        XCTAssertTrue(tells("2026-12-24T17:00:00Z"))
        XCTAssertFalse(tells("2026-12-25T17:00:00Z"))
        XCTAssertFalse(MatchDayCommentary().tellsPastDays(facts(nil), now: now, userZone: istanbul))
    }

    // MARK: - The coming days

    /// The two sentences about the coming days of a match weeks away; the forecast starts at the ground's `first` day.
    /// The hours are like their day, or only the `wet` ones of today (UTC) when they are given.
    private func coming(_ days: [(WeatherCondition, chance: Int?, high: Double)], first: String = "2026-12-22", now: Date? = nil, zone: TimeZone? = nil,
                        home: String = "Kasimpasa", wet: ClosedRange<Int>? = nil) -> [String] {
        var f = facts(Data.fixture(home: home, kickoff: Data.utc("2027-01-10T16:00:00Z")), now: now)
        let start = LocalTimeParser.day(first, timeZone: f.ground!.timeZone)!
        f.snapshot = snapshot(f, day: "2026-12-22", days: days.enumerated().map { index, day in
            DailyForecast(date: start.addingTimeInterval(Double(index) * 86_400), minTemperature: day.high - 6, maxTemperature: day.high, condition: day.0,
                          precipitationProbability: day.chance)
        }, retrieved: now) { index, hour in
            let offset = Int((hour.time.timeIntervalSince(start) / 86_400).rounded(.down))
            guard days.indices.contains(offset), wet?.contains(index) ?? true else { return }
            (hour.condition, hour.precipitationProbability, hour.precipitationMm) = (days[offset].0, days[offset].chance, nil)
        }
        let sentences = say(f, now: now, zone: zone).sentences
        let horizon = sentences.firstIndex { $0.contains("10 gün kala") }!
        return Array(sentences.suffix(from: horizon + 1))
    }

    func testAMatchBeyondTheForecastGetsTheComingDaysAtTheGround() {
        XCTAssertEqual(coming([(.rain, 80, 12), (.cloudy, 10, 14.6), (.clear, 0, 9), (.rain, 70, 11), (.rain, 40, 10), (.snow, 90, -3), (.rain, 90, 20)]), [
            "Stadın çevresinde önümüzdeki 5 günde gündüz en yüksek sıcaklık 9 ile 15 derece arasında.",
            "Bugün ve Cuma günü yağış bekleniyor, Cumartesi günü de yağış ihtimali var.",
        ])
        let dry = (WeatherCondition.clear, chance: Int?.some(5), high: 10.0)
        func rain(_ days: [(WeatherCondition, chance: Int?, high: Double)]) -> String { coming(days).last! }
        XCTAssertEqual(rain([dry, dry, dry, dry, dry]), "Yağış beklenmiyor.")
        XCTAssertEqual(rain([dry, (.rain, 10, 10), dry, dry, dry]), "Yağış ihtimali düşük.")
        XCTAssertEqual(rain([dry, (.rain, 40, 10), dry, dry, dry]), "Yarın yağış ihtimali var.")
        XCTAssertEqual(rain([dry, dry, dry, dry, (.snow, 40, 0)]), "Cumartesi günü yağış ihtimali var.")
        XCTAssertEqual(rain([dry, (.rain, 80, 10), (.rain, 80, 10), (.rain, 80, 10), dry]), "Yarın, Perşembe ve Cuma günü yağış bekleniyor.")
        XCTAssertEqual(rain([(.rain, 80, 10), (.rain, 80, 10), dry, dry, dry]), "Bugün ve yarın yağış bekleniyor.")
        XCTAssertEqual(rain(Array(repeating: (.rain, chance: 80, high: 10), count: 5)), "Her gün yağış bekleniyor.")
        let possible = (WeatherCondition.rain, chance: Int?.some(40), high: 10.0), likely = (WeatherCondition.rain, chance: Int?.some(80), high: 10.0)
        XCTAssertEqual(rain([likely, possible, dry, dry, dry]), "Bugün yağış bekleniyor, yarın da yağış ihtimali var.")
        XCTAssertEqual(rain([likely, possible, possible, possible, possible]), "Bugün yağış bekleniyor, diğer günlerde de yağış ihtimali var.")
        XCTAssertEqual(rain([possible, likely, dry, likely, dry]), "Bugün yağış ihtimali var, yarın ve Cuma günü yağış bekleniyor.")
        XCTAssertEqual(rain([possible, possible, possible, possible, possible]), "Her gün yağış ihtimali var.")
        XCTAssertEqual(coming([dry]), [], "one day is no outlook")
        XCTAssertEqual(coming([dry, dry], first: "2026-12-20"), [], "days that are over are not told")
    }

    func testWhatIsOverTodayIsNotToldAsComing() {
        // Rain from 06.00 to 10.00 in Istanbul.
        let days: [(WeatherCondition, chance: Int?, high: Double)] = [(.rain, 90, 12), (.clear, 0, 10), (.clear, 0, 9), (.clear, 0, 10), (.rain, 45, 9)]
        XCTAssertEqual(coming(days, now: Data.utc("2026-12-22T18:00:00Z"), wet: 3...7), [
            "Stadın çevresinde önümüzdeki 5 günde gündüz en yüksek sıcaklık 9 ile 10 derece arasında.", "Cumartesi günü yağış ihtimali var.",
        ])
        XCTAssertEqual(coming(days, now: Data.utc("2026-12-22T06:00:00Z"), wet: 3...7), [
            "Stadın çevresinde önümüzdeki 5 günde gündüz en yüksek sıcaklık 9 ile 12 derece arasında.",
            "Bugün yağış bekleniyor, Cumartesi günü de yağış ihtimali var.",
        ])
    }

    func testTheLikelyRainOfTodayIsToldBeforeAPossibleStorm() {
        func today(_ fixture: MatchFixture, at: Date) -> [String] {
            var f = facts(fixture, now: at)
            let start = LocalTimeParser.day("2026-12-22", timeZone: istanbul)!
            f.snapshot = snapshot(f, day: "2026-12-22", condition: .clear, days: (0..<2).map {
                DailyForecast(date: start.addingTimeInterval(Double($0) * 86_400), minTemperature: 4, maxTemperature: 12, condition: .clear,
                              precipitationProbability: 0)
            }, retrieved: at) { index, hour in
                // Rain from 12.00 to 16.00 in Istanbul, perhaps a storm at 17.00.
                if (9...12).contains(index) { (hour.condition, hour.precipitationProbability, hour.precipitationMm) = (.rain, 80, 1) }
                if index == 14 { (hour.condition, hour.precipitationProbability, hour.precipitationMm) = (.thunderstorm, 35, 0.5) }
            }
            return say(f, now: at).sentences
        }
        let morning = Data.utc("2026-12-22T07:00:00Z"), open = Data.fixture(dateOnly: "2026-12-22")
        XCTAssertEqual(today(Data.fixture(kickoff: Data.utc("2027-01-10T16:00:00Z")), at: morning).last, "Bugün yağış bekleniyor.")
        XCTAssertTrue(today(open, at: morning).contains("Yağmur bekleniyor, ihtimal yüzde 80."))
        XCTAssertTrue(today(open, at: Data.utc("2026-12-22T18:00:00Z")).contains("Bugün hava açık, sıcaklık 4 ile 12 derece arasında."))
    }

    func testTheComingDaysHaveNoTodayWhileTheGroundHasAnotherDate() {
        // 00.30 on Wednesday in Istanbul, 21.30 on Tuesday in London.
        let days: [(WeatherCondition, chance: Int?, high: Double)] = [(.rain, 80, 10), (.clear, 0, 10), (.rain, 80, 10)]
        let night = Data.utc("2026-12-22T21:30:00Z")
        XCTAssertEqual(coming(days, now: night, home: "Arsenal").last, "Salı ve Perşembe günü yağış bekleniyor.")
        XCTAssertEqual(coming(days, now: night, zone: TimeZone(identifier: "Europe/London")!, home: "Arsenal").last, "Bugün ve Perşembe günü yağış bekleniyor.")
    }

    // MARK: - Voice

    func testTheVoiceReadsClocksAndForeignNamesRight() {
        let said = say(facts(Data.fixture(home: "Arsenal", kickoff: Data.utc("2026-12-23T20:00:00Z"), uefa: true))).sentences
            .map { SpeechTextNormalizer.spoken($0).text }
        // The last full stop goes: "20." would be read as "yirminci".
        XCTAssertEqual(said[1], "Maç yarın, başlama saati senin saatinle 23, stadın saatiyle 20")
        let snow = weather(tomorrow(temperature: 0) { _, hour in hour.condition = .snow; hour.precipitationProbability = 80; hour.precipitationMm = 1 })
        XCTAssertEqual(SpeechTextNormalizer.spoken(snow[1]).text, "Maç sırasında kar yağışı bekleniyor, ihtimal yüzde 80")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Sıradaki maç 1. FC Köln ile Fenerbahçe arasında.").text,
                       "Sıradaki maç 1. FC Köln ile Fenerbahçe arasında.")
    }
}
