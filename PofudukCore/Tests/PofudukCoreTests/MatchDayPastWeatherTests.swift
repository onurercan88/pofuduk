import XCTest
@testable import PofudukCore

/// Open-Meteo's `past_days` at a ground; mirrored by the Android `PastWeatherTest`.
final class MatchDayPastWeatherTests: XCTestCase {
    private let place = Place(name: "Şükrü Saracoğlu Stadyumu", coordinate: Coordinate(latitude: 40.98768, longitude: 29.03692),
                              timeZoneIdentifier: "Europe/Istanbul", source: .manual)
    /// 22 December 2026, 12.00 in Istanbul.
    private let now = MatchDayTestData.utc("2026-12-22T09:00:00Z")

    private func provider(_ http: StubHTTPClient, now: Date? = nil) -> OpenMeteoPastWeather {
        let at = now ?? self.now
        return OpenMeteoPastWeather(http: http, now: { at })
    }

    private func day(_ iso: String) -> Date { LocalTimeParser.day(iso, timeZone: place.timeZone)! }

    private func assertThrows(_ http: StubHTTPClient, _ expected: WeatherError, line: UInt = #line) async {
        do {
            _ = try await provider(http).pastDays(for: place)
            XCTFail("no error", line: line)
        } catch {
            XCTAssertEqual(error as? WeatherError, expected, line: line)
        }
    }

    private static let json = """
    {"timezone":"Europe/Istanbul","daily":{
      "time":["2026-12-17","2026-12-18","2026-12-19","2026-12-20","2026-12-21","2026-12-22"],
      "weather_code":[61,3,0,73,2,95],
      "temperature_2m_max":[11.2,10.1,8.4,3.0,7.7,9.9],
      "temperature_2m_min":[6.0,5.5,2.1,-1.2,1.9,4.0],
      "precipitation_sum":[7.4,0.0,0.0,4.6,null,12.0],
      "wind_speed_10m_max":[31.0,12.0,9.5,28.4,15.0,40.0]}}
    """

    func testAsksForFivePastDaysAtTheRoundedGroundInItsOwnZone() async throws {
        let http = StubHTTPClient(json: Self.json)
        _ = try await provider(http).pastDays(for: place)
        let items = URLComponents(url: http.requestedURLs[0], resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query, ["latitude": "40.99", "longitude": "29.04", "timezone": "Europe/Istanbul", "past_days": "5",
                               "forecast_days": "1", "wind_speed_unit": "kmh",
                               "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,wind_speed_10m_max"])
    }

    func testGivesTheFiveDaysBeforeTodayOldestFirst() async throws {
        let past = try await provider(StubHTTPClient(json: Self.json)).pastDays(for: place)
        XCTAssertEqual(past.retrievedAt, now)
        XCTAssertEqual(past.days, [
            DailyForecast(date: day("2026-12-17"), minTemperature: 6.0, maxTemperature: 11.2, condition: .rain, precipitationSumMm: 7.4, maxWindKmh: 31.0),
            DailyForecast(date: day("2026-12-18"), minTemperature: 5.5, maxTemperature: 10.1, condition: .cloudy, precipitationSumMm: 0, maxWindKmh: 12.0),
            DailyForecast(date: day("2026-12-19"), minTemperature: 2.1, maxTemperature: 8.4, condition: .clear, precipitationSumMm: 0, maxWindKmh: 9.5),
            DailyForecast(date: day("2026-12-20"), minTemperature: -1.2, maxTemperature: 3.0, condition: .snow, precipitationSumMm: 4.6, maxWindKmh: 28.4),
            DailyForecast(date: day("2026-12-21"), minTemperature: 1.9, maxTemperature: 7.7, condition: .partlyCloudy, precipitationSumMm: nil, maxWindKmh: 15.0),
        ])
    }

    func testTodayIsDecidedByTheGroundsClockNotByTheAnswer() async throws {
        // 22.30 UTC on the 21st is already 01.30 on the 22nd in Istanbul: the 21st is over.
        let late = MatchDayTestData.utc("2026-12-21T22:30:00Z")
        let past = try await provider(StubHTTPClient(json: Self.json), now: late).pastDays(for: place)
        XCTAssertEqual(past.days.map(\.date), ["2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21"].map(day))
        // An hour before midnight the 21st is still today, and the server has sent one day less than wanted.
        let early = MatchDayTestData.utc("2026-12-21T20:00:00Z")
        let before = try await provider(StubHTTPClient(json: Self.json), now: early).pastDays(for: place)
        XCTAssertEqual(before.days.map(\.date), ["2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"].map(day))
        // After midnight the 22nd is over too, and the 17th would be a sixth day.
        let next = MatchDayTestData.utc("2026-12-22T21:30:00Z")
        let after = try await provider(StubHTTPClient(json: Self.json), now: next).pastDays(for: place)
        XCTAssertEqual(after.days.map(\.date), ["2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21", "2026-12-22"].map(day))
    }

    func testTheDayOfAClockChangeAtMidnightStillHasFiveDaysBeforeIt() async throws {
        // 28 March 2027 has no 00.00 in the Azores; the five days before it start at midnight as usual.
        let ponta = Place(name: "Estádio de São Miguel", coordinate: Coordinate(latitude: 37.76, longitude: -25.62),
                          timeZoneIdentifier: "Atlantic/Azores", source: .manual)
        let json = """
        {"daily":{"time":["2027-03-23","2027-03-24","2027-03-25","2027-03-26","2027-03-27","2027-03-28"],"weather_code":[0,0,0,0,0,0],
          "temperature_2m_max":[15.0,15.0,15.0,15.0,15.0,15.0],"temperature_2m_min":[9.0,9.0,9.0,9.0,9.0,9.0]}}
        """
        let past = try await provider(StubHTTPClient(json: json), now: MatchDayTestData.utc("2027-03-28T12:00:00Z")).pastDays(for: ponta)
        XCTAssertEqual(past.days.map(\.date), (23...27).map { MatchDayTestData.utc("2027-03-\($0)T01:00:00Z") })
    }

    func testADayWithoutBothTemperaturesOrWithABrokenDateIsLeftOutAndARepeatCountsOnce() async throws {
        let json = """
        {"daily":{"time":["2026-12-18","2026-12-19","19 Aralık","2026-12-20","2026-12-20"],"weather_code":[0,0,0,0],
          "temperature_2m_max":[10.0,null,9.0,8.0,1.0],"temperature_2m_min":[1.0,1.0,1.0,2.0,0.0]}}
        """
        let past = try await provider(StubHTTPClient(json: json)).pastDays(for: place)
        XCTAssertEqual(past.days, [
            DailyForecast(date: day("2026-12-18"), minTemperature: 1, maxTemperature: 10, condition: .clear),
            DailyForecast(date: day("2026-12-20"), minTemperature: 2, maxTemperature: 8, condition: .clear),
        ])
    }

    func testErrorsAreTyped() async {
        await assertThrows(StubHTTPClient(status: 429), .rateLimited)
        await assertThrows(StubHTTPClient(status: 500), .invalidResponse)
        await assertThrows(StubHTTPClient(json: "<html>"), .invalidResponse)
        await assertThrows(StubHTTPClient(json: "{}"), .noData)
        await assertThrows(StubHTTPClient(json: #"{"daily":{"time":["2026-12-22"],"temperature_2m_max":[9.0],"temperature_2m_min":[1.0]}}"#), .noData)
        await assertThrows(StubHTTPClient(error: WeatherError.network), .network)
    }
}
