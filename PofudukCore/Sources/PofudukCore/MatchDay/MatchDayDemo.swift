import Foundation

public extension MatchDayService {
    /// Labelled sample data: the chosen club plays a made-up opponent at home tomorrow at 20.00. `weather` is the demo
    /// repository; its source makes the words and the screen say that nothing here is real.
    static func demo(weather: WeatherRepository, catalog: @escaping @autoclosure @Sendable () -> ClubCatalog = .bundled,
                     now: @escaping @Sendable () -> Date) -> MatchDayService {
        MatchDayService(matches: DemoNextMatchProvider(catalog: catalog, now: now), weather: weather,
                        pastWeather: DemoPastWeather(now: now), catalog: catalog(), now: now)
    }
}

struct DemoNextMatchProvider: NextMatchProvider {
    let catalog: @Sendable () -> ClubCatalog
    let now: @Sendable () -> Date

    func nextMatch(clubId: String) async throws -> NextMatchResponse {
        guard let club = catalog().club(byId: clubId) else { throw MatchDayError.unknownClub }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MatchDayDates.timeZone(club.stadium.timezone)
        let kickoff = calendar.date(byAdding: .day, value: 1, to: now()).flatMap { calendar.date(bySettingHour: 20, minute: 0, second: 0, of: $0) }
        return NextMatchResponse(club: clubId, generatedAt: now(),
                                 match: MatchFixture(id: "demo", competition: "Örnek maç", home: club.name, away: "Örnekspor", kickoffUtc: kickoff))
    }
}

struct DemoPastWeather: PastWeatherProvider {
    let now: @Sendable () -> Date

    func pastDays(for place: Place) async throws -> PastWeather {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = place.timeZone
        let today = calendar.startOfDay(for: now())
        let samples: [(WeatherCondition, low: Double, high: Double, mm: Double)] = [
            (.clear, 5, 13, 0), (.partlyCloudy, 6, 14, 0), (.rain, 8, 12, 6), (.drizzle, 7, 11, 0.6), (.cloudy, 6, 12, 0),
        ]
        let days = samples.enumerated().compactMap { index, sample in
            calendar.date(byAdding: .day, value: index - samples.count, to: today).map {
                DailyForecast(date: calendar.startOfDay(for: $0), minTemperature: sample.low, maxTemperature: sample.high,
                              condition: sample.0, precipitationSumMm: sample.mm)
            }
        }
        return PastWeather(days: days, retrievedAt: now())
    }
}
