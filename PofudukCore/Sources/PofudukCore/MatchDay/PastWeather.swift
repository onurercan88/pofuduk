import Foundation

/// The weather of the last days at a ground, oldest first. It comes from a weather model's analysis, not from a
/// station at the stadium.
public struct PastWeather: Equatable, Sendable {
    /// Only days before today (in the ground's zone), at most `OpenMeteoPastWeather.dayCount`. A day the source left
    /// out is missing here, never filled in. `precipitationProbability` is always nil: these days are over.
    public var days: [DailyForecast]
    public var retrievedAt: Date

    public init(days: [DailyForecast], retrievedAt: Date) {
        self.days = days.sorted { $0.date < $1.date }
        self.retrievedAt = retrievedAt
    }
}

public protocol PastWeatherProvider: Sendable {
    /// Throws `WeatherError`; an answer without a single usable day is `.noData`.
    func pastDays(for place: Place) async throws -> PastWeather
}

/// Open-Meteo's `past_days`. Same terms as `OpenMeteoProvider`: free for non-commercial use, attribution CC BY 4.0.
public struct OpenMeteoPastWeather: PastWeatherProvider {
    public static let dayCount = 5

    private let http: HTTPClient
    private let now: @Sendable () -> Date
    private let baseURL: URL

    /// `http` should give up quickly (`URLSessionHTTPClient(timeout: 5, retry: false)`): the whole report waits for
    /// these optional days, and a server that does not answer would hold it for half a minute.
    public init(http: HTTPClient, now: @escaping @Sendable () -> Date = { Date() },
                baseURL: URL = URL(string: "https://api.open-meteo.com/v1/forecast")!) {
        self.http = http
        self.now = now
        self.baseURL = baseURL
    }

    func url(for place: Place) -> URL {
        var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", place.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.2f", place.coordinate.longitude)),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,wind_speed_10m_max"),
            .init(name: "timezone", value: place.timeZoneIdentifier),
            .init(name: "past_days", value: String(Self.dayCount)),
            // Today comes along and is dropped below: the server's "today" and ours may differ around midnight.
            .init(name: "forecast_days", value: "1"),
            .init(name: "wind_speed_unit", value: "kmh")
        ]
        return c.url!
    }

    public func pastDays(for place: Place) async throws -> PastWeather {
        let response = try await http.get(url(for: place))
        switch response.statusCode {
        case 200: break
        case 429: throw WeatherError.rateLimited
        default: throw WeatherError.invalidResponse
        }
        guard let dto = try? JSONDecoder().decode(OpenMeteoResponse.self, from: response.data) else {
            throw WeatherError.invalidResponse
        }
        return try Self.map(dto, timeZone: place.timeZone, now: now())
    }

    static func map(_ dto: OpenMeteoResponse, timeZone: TimeZone, now: Date) throws -> PastWeather {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -dayCount, to: today).map(calendar.startOfDay(for:)) ?? today
        var days: [DailyForecast] = []
        if let d = dto.daily {
            for (i, text) in d.time.enumerated() {
                guard let date = LocalTimeParser.day(text, timeZone: timeZone), date >= first, date < today,
                      !days.contains(where: { $0.date == date }),
                      let low = d.temperature_2m_min?.at(i), let high = d.temperature_2m_max?.at(i) else { continue }
                days.append(DailyForecast(date: date, minTemperature: low, maxTemperature: high,
                                          condition: OpenMeteoProvider.condition(wmo: d.weather_code?.at(i)),
                                          precipitationSumMm: d.precipitation_sum?.at(i),
                                          maxWindKmh: d.wind_speed_10m_max?.at(i)))
            }
        }
        guard !days.isEmpty else { throw WeatherError.noData }
        return PastWeather(days: days, retrievedAt: now)
    }
}
