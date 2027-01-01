import XCTest
@testable import PofudukCore

final class StubHTTPClient: HTTPClient, @unchecked Sendable {
    var responses: [HTTPResponse]
    var error: Error?
    private(set) var requestedURLs: [URL] = []

    init(json: String = "{}", status: Int = 200, error: Error? = nil) {
        responses = [HTTPResponse(data: Data(json.utf8), statusCode: status)]
        self.error = error
    }

    func get(_ url: URL) async throws -> HTTPResponse {
        requestedURLs.append(url)
        if let error { throw error }
        return responses.count > 1 ? responses.removeFirst() : responses[0]
    }
}

enum Fixtures {
    /// Amount, chance, gusts, UV and rain codes belong to the hour before their stamp: the rain is that of 14.00 to 15.00.
    static let openMeteo = """
    {"utc_offset_seconds":10800,
     "current":{"time":"2026-11-14T09:15","temperature_2m":18.4,"apparent_temperature":16.9,"relative_humidity_2m":71,
                "is_day":1,"weather_code":2,"wind_speed_10m":14.2,"wind_gusts_10m":30.1,"wind_direction_10m":200},
     "hourly":{"time":["2026-11-14T09:00","2026-11-14T10:00","2026-11-14T11:00","2026-11-14T14:00","2026-11-14T15:00"],
               "temperature_2m":[18.1,19.0,19.6,21.5,21.2],"apparent_temperature":[17.0,18.0,18.5,20.0,19.8],
               "precipitation_probability":[2,5,10,20,75],"precipitation":[0.0,0.0,0.0,0.0,3.1],"weather_code":[2,3,3,3,63],
               "wind_speed_10m":[14,15,16,20,19],"wind_gusts_10m":[29,30,31,33,40],"uv_index":[2.0,2.5,3.0,0.8,null]},
     "daily":{"time":["2026-11-14","2026-11-15"],"weather_code":[63,0],"temperature_2m_max":[22.0,20.0],
              "temperature_2m_min":[13.0,11.0],"precipitation_sum":[6.2,0.0],"precipitation_probability_max":[80,5],
              "wind_speed_10m_max":[25,12],"uv_index_max":[3.5,4.0],
              "sunrise":["2026-11-14T07:02","2026-11-15T07:03"],"sunset":["2026-11-14T16:52","2026-11-15T16:51"]}}
    """

    static let weatherAPI = """
    {"location":{"tz_id":"Europe/Istanbul"},
     "current":{"last_updated_epoch":1794636900,"temp_c":18.0,"feelslike_c":17.0,"condition":{"code":1003},
                "humidity":70,"wind_kph":14.4,"gust_kph":28.0,"wind_degree":210,"uv":3.0,"is_day":1},
     "forecast":{"forecastday":[{"date":"2026-11-14",
        "day":{"maxtemp_c":22.0,"mintemp_c":13.0,"totalprecip_mm":5.0,"daily_chance_of_rain":80,"daily_chance_of_snow":0,
               "maxwind_kph":25.0,"uv":3.0,"condition":{"code":1189}},
        "astro":{"sunrise":"07:02 AM","sunset":"04:52 PM"},
        "hour":[{"time_epoch":1794632400,"temp_c":17.5,"feelslike_c":16.5,"condition":{"code":1003},"chance_of_rain":5,
                 "chance_of_snow":0,"precip_mm":0.0,"wind_kph":14.0,"gust_kph":27.0,"uv":2.0},
                {"time_epoch":1794650400,"temp_c":21.0,"condition":{"code":1195},"chance_of_rain":85,"chance_of_snow":0,
                 "precip_mm":8.4,"wind_kph":20.0,"gust_kph":38.0,"uv":1.0}]}]}}
    """
}

final class OpenMeteoProviderTests: XCTestCase {
    let place = MockWeatherData.istanbul
    let now = TestClock.date(hour: 9, minute: 20)

    func testMapsCurrentHourlyDailyInLocalTime() async throws {
        let http = StubHTTPClient(json: Fixtures.openMeteo)
        let snap = try await OpenMeteoProvider(http: http, now: { [now] in now }).fetchSnapshot(for: place)
        XCTAssertEqual(snap.source, .openMeteo)
        XCTAssertEqual(snap.current.temperature, 18.4)
        XCTAssertEqual(snap.current.condition, .partlyCloudy)
        XCTAssertEqual(snap.current.uvIndex, 2.5, "Current UV comes from the current hour")
        XCTAssertEqual(snap.hourly.map(\.time), [9, 10, 14].map { TestClock.date(hour: $0) }, "11.00 and 15.00 have no next stamp")
        XCTAssertEqual(snap.hourly[2].temperature, 21.5)
        XCTAssertEqual(snap.hourly[2].precipitationProbability, 75)
        XCTAssertEqual(snap.hourly[2].condition, .rain)
        XCTAssertNil(snap.hourly[2].uvIndex)
        XCTAssertEqual(snap.daily.first?.date, TestClock.date(hour: 0))
        XCTAssertEqual(snap.daily.first?.sunset, TestClock.date(hour: 16, minute: 52))
        XCTAssertEqual(snap.expiresAt, now.addingTimeInterval(1800))
    }

    func testHoursBeyondAClockChangeKeepTheOffsetOfTheAnswer() async throws {
        // Asked on 25 March 2027, answered with London's winter offset; summer time starts on the 28th. The stamp 19:00
        // of 1 April is 19:00 UTC (20.00 on London's clocks); the day is still London's own day.
        let json = """
        {"utc_offset_seconds":0,
         "current":{"time":"2027-03-25T09:00","temperature_2m":9.0,"weather_code":3},
         "hourly":{"time":["2027-04-01T19:00","2027-04-01T20:00"],"temperature_2m":[11.0,10.0],"weather_code":[3,61]},
         "daily":{"time":["2027-04-01"],"weather_code":[61],"temperature_2m_max":[12.0],"temperature_2m_min":[5.0],
                  "sunrise":["2027-04-01T05:36"],"sunset":["2027-04-01T18:33"]}}
        """
        let london = Place(name: "Emirates Stadium", coordinate: Coordinate(latitude: 51.55, longitude: -0.11), timeZoneIdentifier: "Europe/London", source: .manual)
        let snap = try await OpenMeteoProvider(http: StubHTTPClient(json: json)).fetchSnapshot(for: london)
        XCTAssertEqual(snap.hourly.map(\.time), [MatchDayTestData.utc("2027-04-01T19:00:00Z")])
        XCTAssertEqual(snap.daily.map(\.date), [MatchDayTestData.utc("2027-03-31T23:00:00Z")])
        XCTAssertEqual(snap.daily.first?.sunrise, MatchDayTestData.utc("2027-04-01T05:36:00Z"))
        XCTAssertEqual(snap.daily.first?.sunset, MatchDayTestData.utc("2027-04-01T18:33:00Z"))
    }

    // MARK: - Values that belong to the hour before their stamp

    func testRainChanceGustsAndUVBelongToTheHourBeforeTheirStamp() async throws {
        let json = """
        {"utc_offset_seconds":10800,"current":{"time":"2026-12-22T20:15","temperature_2m":18.0,"weather_code":3},
         "hourly":{"time":["2026-12-22T20:00","2026-12-22T21:00","2026-12-22T22:00","2026-12-22T23:00"],
                   "temperature_2m":[18.0,17.0,16.0,15.0],"apparent_temperature":[17.5,16.5,15.5,14.5],
                   "precipitation":[1.5,0.0,6.0,0.0],"precipitation_probability":[80,5,95,10],"weather_code":[61,3,63,45],
                   "wind_speed_10m":[10,20,30,40],"wind_gusts_10m":[15,25,60,45],"uv_index":[4.0,3.0,2.0,1.0]}}
        """
        let hours = try await OpenMeteoProvider(http: StubHTTPClient(json: json)).fetchSnapshot(for: place).hourly
        func at(_ hour: Int) -> Date { MatchDayTestData.utc("2026-12-22T\(hour - 3):00:00Z") }
        XCTAssertEqual(hours, [
            // The rain stamped 20.00 fell before 20.00; the sky at 21.00 is all that is known of this hour.
            HourlyForecast(time: at(20), temperature: 18, feelsLike: 17.5, condition: .cloudy, precipitationProbability: 5, precipitationMm: 0,
                           windSpeedKmh: 10, windGustKmh: 25, uvIndex: 3),
            HourlyForecast(time: at(21), temperature: 17, feelsLike: 16.5, condition: .rain, precipitationProbability: 95, precipitationMm: 6,
                           windSpeedKmh: 20, windGustKmh: 60, uvIndex: 2),
            HourlyForecast(time: at(22), temperature: 16, feelsLike: 15.5, condition: .fog, precipitationProbability: 10, precipitationMm: 0,
                           windSpeedKmh: 30, windGustKmh: 45, uvIndex: 1),
        ])
        // A match from 20.00 to 22.00 has that rain.
        let match = KickoffHours.during(hours, kickoff: at(20), now: at(18))
        XCTAssertEqual(match.compactMap(\.precipitationMm), [0, 6])
    }

    func testRainThatEndedOnTheHourIsNotSaidToGoOnUntilTheNextRain() async throws {
        // Rain from 13.00 to 14.00 and from 16.00 to 18.00; "now" (14.05) is the reading of 13.45 to 14.00.
        let json = """
        {"utc_offset_seconds":10800,"current":{"time":"2026-11-14T14:00","temperature_2m":12.0,"weather_code":61,"precipitation":0.4},
         "hourly":{"time":["2026-11-14T13:00","2026-11-14T14:00","2026-11-14T15:00","2026-11-14T16:00","2026-11-14T17:00","2026-11-14T18:00","2026-11-14T19:00"],
                   "temperature_2m":[12,12,12,12,12,12,12],"precipitation":[0,1.5,0,0,1.2,1.2,0],
                   "precipitation_probability":[5,90,5,5,80,80,5],"weather_code":[3,61,3,3,61,61,3]}}
        """
        let snap = try await OpenMeteoProvider(http: StubHTTPClient(json: json)).fetchSnapshot(for: place)
        let analysis = WeatherSummaryEngine().analyze(snap, now: TestClock.date(hour: 14, minute: 5))
        let text = CharacterPersonalityEngine().briefing(for: analysis).fullText
        XCTAssertTrue(text.contains("Şu anki yağmur ara verebilir; saat 16.00 civarında yeniden başlaması bekleniyor"), text)
        XCTAssertFalse(text.contains("saat daha sürebilir"), text)
    }

    func testTheCodeOfAnHour() {
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 2, end: 3), 2, "the sky at the start")
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 45, end: 0), 45)
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 2, end: 51), 51)
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 95, end: 61), 61)
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 63, end: 1), 1)
        XCTAssertNil(OpenMeteoProvider.hourCode(start: 63, end: nil))
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: nil, end: 2), 2)
        XCTAssertEqual(OpenMeteoProvider.hourCode(start: 2, end: nil), 2)
    }

    /// `days` whole days from 00:00 of `first`, cloudy and dry but for `wet` (stamp → amount, chance, code), with daily values
    /// formed as Open-Meteo forms them: from the stamps 00:00 to 23:00 (checked with live answers on 2026-12-22).
    private func answer(from first: String, days: Int = 11, offset: Int = 10_800, wet: [String: (mm: Double?, chance: Int, code: Int)] = [:]) -> String {
        let formatter = ISO8601DateFormatter()
        let start = MatchDayTestData.utc(first + "T00:00:00Z")
        let stamps = (0..<days * 24).map { String(formatter.string(from: start.addingTimeInterval(Double($0) * 3600)).prefix(16)) }
        let hours = stamps.map { wet[$0] ?? (mm: 0, chance: 10, code: 3) }
        let byDay = (0..<days).map { hours[($0 * 24)..<($0 * 24 + 24)] }
        func list<T>(_ values: [T]) -> String { "[" + values.map { "\($0)" }.joined(separator: ",") + "]" }
        func text(_ values: [String]) -> String { "[" + values.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
        return """
        {"utc_offset_seconds":\(offset),"current":{"time":"\(first)T09:15","temperature_2m":9.0,"weather_code":3},
         "hourly":{"time":\(text(stamps)),"temperature_2m":\(list(stamps.map { _ in 9.0 })),
                   "precipitation":\(list(hours.map { $0.mm.map { "\($0)" } ?? "null" })),
                   "precipitation_probability":\(list(hours.map(\.chance))),"weather_code":\(list(hours.map(\.code)))},
         "daily":{"time":\(text((0..<days).map { String(stamps[$0 * 24].prefix(10)) })),
                  "temperature_2m_max":\(list(byDay.map { _ in 12.0 })),"temperature_2m_min":\(list(byDay.map { _ in 5.0 })),
                  "precipitation_sum":\(list(byDay.map { $0.compactMap(\.mm).reduce(0, +) })),
                  "precipitation_probability_max":\(list(byDay.map { $0.map(\.chance).max()! })),
                  "weather_code":\(list(byDay.map { $0.map(\.code).max()! }))}}
        """
    }

    func testTheTenthDayIsCompleteAndTheEleventhIsNotShown() async throws {
        let http = StubHTTPClient(json: answer(from: "2026-12-22", wet: ["2027-01-01T00:00": (2.5, 85, 61)]))
        let snap = try await OpenMeteoProvider(http: http).fetchSnapshot(for: place)
        XCTAssertTrue(http.requestedURLs[0].absoluteString.contains("forecast_days=11"))
        XCTAssertEqual(snap.daily.count, 10)
        XCTAssertEqual(snap.hourly.count, 240)
        // 31 December, 23.00: its rain is stamped with the midnight after it.
        XCTAssertEqual(snap.hourly.last, HourlyForecast(time: MatchDayTestData.utc("2026-12-31T20:00:00Z"), temperature: 9, condition: .rain,
                                                        precipitationProbability: 85, precipitationMm: 2.5))
        XCTAssertEqual(snap.daily.last?.precipitationSumMm, 2.5)
    }

    func testADayHasTheRainOfItsOwnHours() async throws {
        // Rain from 23.00 to midnight on the 22nd: the source's daily values give it to the 23rd.
        let json = answer(from: "2026-12-22", wet: ["2026-12-22T00:00": (3, 90, 63), "2026-12-23T00:00": (4.2, 80, 65), "2026-12-24T05:00": (nil, 60, 61)])
        let daily = try await OpenMeteoProvider(http: StubHTTPClient(json: json)).fetchSnapshot(for: place).daily
        XCTAssertEqual(daily.prefix(2).map(\.precipitationSumMm), [4.2, 0])
        XCTAssertEqual(daily.prefix(2).map(\.precipitationProbability), [80, 10])
        XCTAssertEqual(daily.prefix(2).map(\.condition), [.heavyRain, .cloudy])
        // An hour without an amount: the day keeps the source's sum, its chance and code are known.
        XCTAssertEqual(daily[2].precipitationSumMm, 0)
        XCTAssertEqual(daily[2].precipitationProbability, 60)
        XCTAssertEqual(daily[2].condition, .rain)
    }

    func testDaysBeyondAClockChangeAreComplete() async throws {
        // Berlin on 26 October 2027 (summer time, +2 h for the whole answer); the clocks go back on the 31st.
        let berlin = Place(name: "Berlin", coordinate: Coordinate(latitude: 52.52, longitude: 13.4), timeZoneIdentifier: "Europe/Berlin", source: .manual)
        // Stamped 01:00 on 5 November = 23:00Z on the 4th = midnight in Berlin: the last hour of the 4th.
        let json = answer(from: "2027-10-26", offset: 7200, wet: ["2027-11-05T01:00": (1.2, 70, 61)])
        let snap = try await OpenMeteoProvider(http: StubHTTPClient(json: json)).fetchSnapshot(for: berlin)
        XCTAssertEqual(snap.hourly.count, 241, "the 31st has 25 hours")
        XCTAssertEqual(snap.hourly.last?.time, MatchDayTestData.utc("2027-11-04T22:00:00Z"))
        XCTAssertEqual(snap.daily.last?.date, MatchDayTestData.utc("2027-11-03T23:00:00Z"))
        XCTAssertEqual(snap.daily.last?.precipitationSumMm, 1.2)
        XCTAssertEqual(snap.daily.last?.condition, .rain)
    }

    func testRequestUsesPlaceTimeZoneAndNoKey() async throws {
        let http = StubHTTPClient(json: Fixtures.openMeteo)
        _ = try await OpenMeteoProvider(http: http).fetchSnapshot(for: place)
        let url = try XCTUnwrap(http.requestedURLs.first?.absoluteString)
        XCTAssertTrue(url.contains("timezone=Europe/Istanbul"))
        XCTAssertTrue(url.contains("latitude=40.99"))
    }

    func testTheRequestCarriesNoMoreThanTwoDecimalsOfTheLocation() async throws {
        // A fix of a few metres: only about a kilometre leaves the device (three decimals count as a precise location).
        var precise = place
        precise.coordinate = Coordinate(latitude: 41.012345, longitude: 28.976543)
        let http = StubHTTPClient(json: Fixtures.openMeteo)
        _ = try await OpenMeteoProvider(http: http).fetchSnapshot(for: precise)
        let url = try XCTUnwrap(http.requestedURLs.first?.absoluteString)
        XCTAssertTrue(url.contains("latitude=41.01&longitude=28.98"), url)
        XCTAssertFalse(url.contains("41.012") || url.contains("28.976"), url)
    }

    func testHTTPErrorsMap() async {
        await assertThrows(OpenMeteoProvider(http: StubHTTPClient(status: 429)), .rateLimited)
        await assertThrows(OpenMeteoProvider(http: StubHTTPClient(status: 500)), .invalidResponse)
        await assertThrows(OpenMeteoProvider(http: StubHTTPClient(json: "not json")), .invalidResponse)
        await assertThrows(OpenMeteoProvider(http: StubHTTPClient(json: "{}")), .noData)
    }

    func testWMOCodes() {
        XCTAssertEqual(OpenMeteoProvider.condition(wmo: 65), .heavyRain)
        XCTAssertEqual(OpenMeteoProvider.condition(wmo: 95), .thunderstorm)
        XCTAssertEqual(OpenMeteoProvider.condition(wmo: 75), .snow)
        XCTAssertEqual(OpenMeteoProvider.condition(wmo: 45), .fog)
    }

    private func assertThrows(_ provider: WeatherProvider, _ expected: WeatherError, line: UInt = #line) async {
        do {
            _ = try await provider.fetchSnapshot(for: place)
            XCTFail("Expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? WeatherError, expected, line: line)
        }
    }
}

final class WeatherAPIProviderTests: XCTestCase {
    let place = MockWeatherData.istanbul

    func testMapsResponse() async throws {
        let http = StubHTTPClient(json: Fixtures.weatherAPI)
        let snap = try await WeatherAPIProvider(http: http, apiKey: { "TESTKEY" }).fetchSnapshot(for: place)
        XCTAssertEqual(snap.source, .weatherAPI)
        XCTAssertEqual(snap.current.condition, .partlyCloudy)
        XCTAssertEqual(snap.hourly.count, 2)
        XCTAssertEqual(snap.hourly[1].condition, .heavyRain)
        XCTAssertEqual(snap.hourly[1].precipitationMm, 8.4)
        XCTAssertEqual(snap.daily.first?.date, TestClock.date(hour: 0))
        XCTAssertEqual(snap.daily.first?.sunrise, TestClock.date(hour: 7, minute: 2))
        XCTAssertEqual(snap.daily.first?.sunset, TestClock.date(hour: 16, minute: 52))
        XCTAssertEqual(snap.daily.first?.precipitationProbability, 80)
    }

    func testMissingKeyFailsWithoutNetworkCall() async {
        let http = StubHTTPClient(json: Fixtures.weatherAPI)
        do {
            _ = try await WeatherAPIProvider(http: http, apiKey: { nil }).fetchSnapshot(for: place)
            XCTFail("Expected missingAPIKey")
        } catch {
            XCTAssertEqual(error as? WeatherError, .missingAPIKey)
            XCTAssertTrue(http.requestedURLs.isEmpty)
        }
    }

    func testUnauthorizedMapsToMissingKey() async {
        do {
            _ = try await WeatherAPIProvider(http: StubHTTPClient(status: 401), apiKey: { "BAD" }).fetchSnapshot(for: place)
            XCTFail()
        } catch {
            XCTAssertEqual(error as? WeatherError, .missingAPIKey)
        }
    }

    func testProbabilityTakesMaxOfRainAndSnow() {
        XCTAssertEqual(WeatherAPIProvider.probability(rain: 20, snow: 60), 60)
        XCTAssertNil(WeatherAPIProvider.probability(rain: nil, snow: nil))
    }
}

final class FallbackAndCacheTests: XCTestCase {
    /// Fails, but only after something else has happened.
    private struct LateFailingProvider: WeatherProvider {
        let source = WeatherDataSource.openMeteo
        let maxForecastDays = 16
        let meanwhile: @Sendable () async throws -> Void
        func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot {
            try await meanwhile()
            throw WeatherError.network
        }
    }

    let place = MockWeatherData.istanbul
    let now = TestClock.date(hour: 9)

    private func openMeteo(_ http: StubHTTPClient, now: Date) -> OpenMeteoProvider {
        OpenMeteoProvider(http: http, now: { now })
    }

    func testFallbackUsesSecondProviderWhenFirstFails() async throws {
        let primary = WeatherAPIProvider(http: StubHTTPClient(error: WeatherError.network), apiKey: { "K" })
        let secondary = openMeteo(StubHTTPClient(json: Fixtures.openMeteo), now: now)
        let outcome = try await WeatherProviderFallbackEngine(providers: [primary, secondary]).fetch(for: place)
        XCTAssertEqual(outcome.snapshot.source, .openMeteo)
        XCTAssertEqual(outcome.failures.count, 1)
    }

    func testAllProvidersFailingThrowsMostInformativeError() async {
        let a = WeatherAPIProvider(http: StubHTTPClient(status: 429), apiKey: { "K" })
        let b = openMeteo(StubHTTPClient(error: WeatherError.network), now: now)
        do {
            _ = try await WeatherProviderFallbackEngine(providers: [a, b]).fetch(for: place)
            XCTFail()
        } catch {
            XCTAssertEqual(error as? WeatherError, .rateLimited)
        }
    }

    func testFreshCacheAvoidsNetwork() async throws {
        let http = StubHTTPClient(json: Fixtures.openMeteo)
        let cache = InMemoryWeatherCacheStore()
        let repo = CachedWeatherRepository(engine: .init(providers: [openMeteo(http, now: now)]), cache: cache, now: { [now] in now })
        _ = try await repo.snapshot(for: place, forceRefresh: false)
        _ = try await repo.snapshot(for: place, forceRefresh: false)
        XCTAssertEqual(http.requestedURLs.count, 1)
    }

    /// The cache answers for half an hour, but opening the app asks for a newer forecast after ten minutes, and only once.
    func testOpeningTheAppRenewsAForecastOfTenMinutes() async throws {
        let cache = InMemoryWeatherCacheStore()
        let start = now
        func repository(_ http: StubHTTPClient, minutes: Double) -> (CachedWeatherRepository, Date) {
            let later = start.addingTimeInterval(minutes * 60)
            return (CachedWeatherRepository(engine: .init(providers: [openMeteo(http, now: later)]), cache: cache, now: { later }), later)
        }
        func opened(_ http: StubHTTPClient, minutes: Double, forceRefresh: Bool = false) async throws -> TimeInterval {
            let (repo, later) = repository(http, minutes: minutes)
            return try await repo.renewedSnapshot(for: place, forceRefresh: forceRefresh, at: later).retrievedAt.timeIntervalSince(start) / 60
        }
        let online = StubHTTPClient(json: Fixtures.openMeteo), offline = StubHTTPClient(error: WeatherError.network)
        var fetched = try await opened(online, minutes: 0)
        XCTAssertEqual(fetched, 0)
        fetched = try await opened(online, minutes: 9)
        XCTAssertEqual(fetched, 0)
        XCTAssertEqual(online.requestedURLs.count, 1, "nine minutes are new enough")

        fetched = try await opened(offline, minutes: 10)
        XCTAssertEqual(fetched, 0, "no connection: the old one is still current")
        let (question, _) = repository(online, minutes: 10)
        fetched = try await question.snapshot(for: place, forceRefresh: false).retrievedAt.timeIntervalSince(start)
        XCTAssertEqual(fetched, 0)
        XCTAssertEqual(online.requestedURLs.count, 1, "a question is answered from the cache")
        fetched = try await opened(online, minutes: 10)
        XCTAssertEqual(fetched, 10)
        XCTAssertEqual(online.requestedURLs.count, 2)
        fetched = try await opened(online, minutes: 11, forceRefresh: true)
        XCTAssertEqual(fetched, 11)
        XCTAssertEqual(online.requestedURLs.count, 3)

        let before = offline.requestedURLs.count
        fetched = try await opened(offline, minutes: 50)
        XCTAssertEqual(fetched, 11, "marked as old")
        XCTAssertEqual(offline.requestedURLs.count, before + 1, "not asked twice")
    }

    /// Connected, but nothing answers: an empty screen shows the forecast of the cache after a moment.
    func testARenewalThatDoesNotAnswerIsNotWaitedFor() async throws {
        struct Silent: WeatherRepository {
            let cached: WeatherSnapshot
            func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
                // As a request: it does not react to being cancelled.
                if forceRefresh { await withCheckedContinuation { done in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { done.resume() } } }
                return cached
            }
        }
        let cached = MockWeatherData.snapshot(.sunny, now: now, place: place)
        let started = Date()
        let shown = try await Silent(cached: cached).renewedSnapshot(for: place, at: now.addingTimeInterval(12 * 60), patience: 0.05)
        XCTAssertEqual(shown, cached)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    /// The saved copy has none of the rain that the second forecast added to the one on screen.
    func testAForecastIsKeptInsteadOfItsSavedCopy() {
        var found = place
        found.source = .gps
        var shown = MockWeatherData.snapshot(.sunny, now: now, place: place)
        shown.place.source = .lastKnown
        shown.crossCheckSource = .openMeteo
        var saved = shown
        saved.crossCheckSource = nil
        XCTAssertEqual(shown.kept(insteadOf: saved), shown)
        saved.place = found
        XCTAssertEqual(shown.kept(insteadOf: saved)?.crossCheckSource, .openMeteo)
        XCTAssertEqual(shown.kept(insteadOf: saved)?.place, found, "the place was found this time")
        shown.place = found
        saved.place.source = .lastKnown
        XCTAssertEqual(shown.kept(insteadOf: saved)?.place, found, "a fix that failed does not spoil it")

        saved.place = TurkishProvinces.search("Bursa")[0].place
        XCTAssertNil(shown.kept(insteadOf: saved), "another place")
        XCTAssertNil(shown.kept(insteadOf: MockWeatherData.snapshot(.sunny, now: now.addingTimeInterval(1), place: found)), "newer")
    }

    func testStaleCacheIsReturnedMarkedStaleWhenOffline() async throws {
        let cache = InMemoryWeatherCacheStore()
        let online = CachedWeatherRepository(engine: .init(providers: [openMeteo(StubHTTPClient(json: Fixtures.openMeteo), now: now)]),
                                             cache: cache, now: { [now] in now })
        _ = try await online.snapshot(for: place, forceRefresh: false)

        let later = now.addingTimeInterval(2 * 3600)
        let offline = CachedWeatherRepository(engine: .init(providers: [openMeteo(StubHTTPClient(error: WeatherError.network), now: later)]),
                                              cache: cache, now: { later })
        let snap = try await offline.snapshot(for: place, forceRefresh: false)
        XCTAssertTrue(snap.isStale(at: later), "Old data must stay flagged as stale")
        let a = WeatherSummaryEngine().analyze(snap, now: later)
        XCTAssertTrue(CharacterPersonalityEngine().briefing(for: a).fullText.contains("güncel olmayabilir"))
    }

    func testTooOldCacheIsNotUsed() async throws {
        let cache = InMemoryWeatherCacheStore()
        let online = CachedWeatherRepository(engine: .init(providers: [openMeteo(StubHTTPClient(json: Fixtures.openMeteo), now: now)]),
                                             cache: cache, now: { [now] in now })
        _ = try await online.snapshot(for: place, forceRefresh: false)
        let muchLater = now.addingTimeInterval(7 * 3600)
        let offline = CachedWeatherRepository(engine: .init(providers: [openMeteo(StubHTTPClient(error: WeatherError.network), now: muchLater)]),
                                              cache: cache, now: { muchLater })
        do {
            _ = try await offline.snapshot(for: place, forceRefresh: false)
            XCTFail()
        } catch {
            XCTAssertEqual(error as? WeatherError, .network)
        }
    }

    /// A question asked while the home screen loads the same place: its own request fails after the other one has succeeded.
    func testAForecastSavedMeanwhileIsUsedWhenTheRequestFails() async throws {
        let place = self.place, now = self.now
        let cache = InMemoryWeatherCacheStore()
        let home = CachedWeatherRepository(engine: .init(providers: [openMeteo(StubHTTPClient(json: Fixtures.openMeteo), now: now)]),
                                           cache: cache, now: { now })
        let failing = LateFailingProvider { _ = try await home.snapshot(for: place, forceRefresh: false) }
        let question = CachedWeatherRepository(engine: .init(providers: [failing]), cache: cache, now: { now })
        let snap = try await question.snapshot(for: place, forceRefresh: false)
        XCTAssertEqual(snap.retrievedAt, now)
        XCTAssertFalse(snap.isStale(at: now))
    }

    func testFileCacheRoundTrip() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pofuduk-cache-\(UUID().uuidString)")
        let store = FileWeatherCacheStore(directory: dir)
        let snap = MockWeatherData.snapshot(.sunny, now: now)
        await store.save(snap, key: "k")
        let loaded = await store.load(key: "k")
        XCTAssertEqual(loaded, snap)
        await store.removeAll()
        let afterRemove = await store.load(key: "k")
        XCTAssertNil(afterRemove)
        try? FileManager.default.removeItem(at: dir)
    }
}
