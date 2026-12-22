import Foundation

/// Open-Meteo adapter. Free API is NON-COMMERCIAL only (see API_INTEGRATIONS.md); attribution CC BY 4.0.
public struct OpenMeteoProvider: WeatherProvider {
    public let source = WeatherDataSource.openMeteo
    public let maxForecastDays = OpenMeteoProvider.forecastDays
    private static let forecastDays = 10
    public var cacheLifetime: TimeInterval = 30 * 60

    private let http: HTTPClient
    private let now: @Sendable () -> Date
    private let baseURL: URL

    public init(http: HTTPClient, now: @escaping @Sendable () -> Date = { Date() },
                baseURL: URL = URL(string: "https://api.open-meteo.com/v1/forecast")!) {
        self.http = http
        self.now = now
        self.baseURL = baseURL
    }

    func url(for place: Place) -> URL {
        var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            // Two decimals of a degree (about a kilometre): all the forecast needs, and not a precise location.
            .init(name: "latitude", value: String(format: "%.2f", place.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.2f", place.coordinate.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,precipitation,wind_speed_10m,wind_gusts_10m,wind_direction_10m"),
            .init(name: "hourly", value: "temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,wind_speed_10m,wind_gusts_10m,uv_index"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,uv_index_max,sunrise,sunset"),
            .init(name: "timezone", value: place.timeZoneIdentifier),
            // One day more than is shown: the rain of the last hour is stamped with the midnight after it.
            .init(name: "forecast_days", value: String(maxForecastDays + 1)),
            .init(name: "wind_speed_unit", value: "kmh")
        ]
        return c.url!
    }

    public func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot {
        let response = try await http.get(url(for: place))
        switch response.statusCode {
        case 200: break
        case 429: throw WeatherError.rateLimited
        default: throw WeatherError.invalidResponse
        }
        let dto: OpenMeteoResponse
        do { dto = try JSONDecoder().decode(OpenMeteoResponse.self, from: response.data) } catch {
            throw WeatherError.invalidResponse
        }
        return try Self.map(dto, place: place, retrievedAt: now(), lifetime: cacheLifetime)
    }

    static func map(_ dto: OpenMeteoResponse, place: Place, retrievedAt: Date, lifetime: TimeInterval) throws -> WeatherSnapshot {
        let tz = place.timeZone
        // Every stamp of an answer is written with one offset, the one in force now, also beyond a clock change.
        let stamps = dto.utc_offset_seconds.flatMap { TimeZone(secondsFromGMT: $0) } ?? tz
        guard let cur = dto.current, let curTime = LocalTimeParser.dateTime(cur.time, timeZone: stamps),
              let temp = cur.temperature_2m else { throw WeatherError.noData }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        var hours = dto.hourly.map { Self.hours($0, stamps: stamps) } ?? []

        var daily: [DailyForecast] = []
        if let d = dto.daily {
            for (i, t) in d.time.enumerated() {
                guard let date = LocalTimeParser.day(t, timeZone: tz) else { continue }
                if i >= forecastDays {
                    hours.removeAll { $0.forecast.time >= date }
                    break
                }
                guard let lo = d.temperature_2m_min?.at(i), let hi = d.temperature_2m_max?.at(i) else { continue }
                let own = wholeDay(date, of: hours, calendar: calendar)
                daily.append(DailyForecast(
                    date: date, minTemperature: lo, maxTemperature: hi,
                    condition: condition(wmo: own?.wmo ?? d.weather_code?.at(i)),
                    precipitationProbability: own?.probability ?? d.precipitation_probability_max?.at(i).map { Int($0.rounded()) },
                    precipitationSumMm: own?.mm ?? d.precipitation_sum?.at(i), maxWindKmh: d.wind_speed_10m_max?.at(i),
                    uvIndexMax: d.uv_index_max?.at(i),
                    sunrise: d.sunrise?.at(i).flatMap { LocalTimeParser.dateTime($0, timeZone: stamps) },
                    sunset: d.sunset?.at(i).flatMap { LocalTimeParser.dateTime($0, timeZone: stamps) }))
            }
        }

        // `current` has no UV index → use the current hour's hourly value.
        let hourly = hours.map(\.forecast)
        let hourStart = calendar.dateInterval(of: .hour, for: curTime)?.start ?? curTime
        let currentUV = hourly.first { abs($0.time.timeIntervalSince(hourStart)) < 1 }?.uvIndex

        let current = CurrentWeather(
            time: curTime, temperature: temp, feelsLike: cur.apparent_temperature ?? temp,
            condition: currentCondition(wmo: cur.weather_code, precipitationMm: cur.precipitation), humidity: Int((cur.relative_humidity_2m ?? 0).rounded()),
            windSpeedKmh: cur.wind_speed_10m ?? 0, windGustKmh: cur.wind_gusts_10m,
            windDirectionDegrees: cur.wind_direction_10m.map { Int($0.rounded()) },
            uvIndex: currentUV, isDay: (cur.is_day ?? 1) == 1)

        return WeatherSnapshot(place: place, current: current, hourly: hourly, daily: daily, source: .openMeteo,
                               retrievedAt: retrievedAt, expiresAt: retrievedAt.addingTimeInterval(lifetime))
    }

    private typealias Hour = (forecast: HourlyForecast, wmo: Int?)

    /// The answer's hours, each stamped with its START like everywhere else in the app. Open-Meteo stamps temperature and
    /// wind speed with their instant, but the amount, the chance, the gusts and the UV index with the END of the hour they
    /// belong to: those come from the next stamp. An hour without a next stamp is left out, its rain is not known.
    private static func hours(_ h: OpenMeteoResponse.Hourly, stamps: TimeZone) -> [Hour] {
        let times = h.time.map { LocalTimeParser.dateTime($0, timeZone: stamps) }
        return times.indices.dropLast().compactMap { i in
            let next = i + 1
            guard let time = times[i], times[next] == time.addingTimeInterval(3600), let temp = h.temperature_2m.at(i) else { return nil }
            let wmo = hourCode(start: h.weather_code?.at(i), end: h.weather_code?.at(next))
            return (HourlyForecast(
                time: time, temperature: temp, feelsLike: h.apparent_temperature?.at(i), condition: condition(wmo: wmo),
                precipitationProbability: h.precipitation_probability?.at(next).map { Int($0.rounded()) },
                precipitationMm: h.precipitation?.at(next),
                windSpeedKmh: h.wind_speed_10m?.at(i), windGustKmh: h.wind_gusts_10m?.at(next),
                uvIndex: h.uv_index?.at(next)), wmo)
        }
    }

    /// The weather code of the hour between two stamps. A code from 51 names what fell in the hour BEFORE its stamp; the
    /// others are the sky or the fog at the stamp itself. So rain at the end is this hour's, and rain at the start was the
    /// hour before's: then the sky at the end is all that is known.
    static func hourCode(start: Int?, end: Int?) -> Int? {
        let falls = 51
        if (end ?? 0) >= falls || (start ?? 0) >= falls { return end }
        return start ?? end
    }

    /// Amount, highest chance and worst code of the day's own hours. The source's daily values add up the stamps 00:00 to
    /// 23:00, which is the rain from 23:00 the evening before to 23:00. nil unless every hour of the day is there.
    private static func wholeDay(_ date: Date, of hours: [Hour], calendar: Calendar) -> (mm: Double?, probability: Int?, wmo: Int?)? {
        guard let end = calendar.date(byAdding: .day, value: 1, to: date).map(calendar.startOfDay(for:)) else { return nil }
        let day = hours.filter { $0.forecast.time >= date && $0.forecast.time < end }
        guard Double(day.count) * 3600 == end.timeIntervalSince(date) else { return nil }
        func all<T>(_ values: [T?]) -> [T]? { values.contains { $0 == nil } ? nil : values.compactMap { $0 } }
        return (all(day.map(\.forecast.precipitationMm)).map { ($0.reduce(0, +) * 100).rounded() / 100 },
                all(day.map(\.forecast.precipitationProbability))?.max(), all(day.map(\.wmo))?.max())
    }

    /// The current weather code can say "cloudy" while the model's current precipitation amount
    /// (sum of the preceding 15 minutes) shows it is raining. Measured amount wins over the code,
    /// in both directions: a "rain" code with under 0.1 mm measured is shown as drizzle at most
    /// (seen 2026-12-04: code 61 with 0.03 mm, nothing fell outside).
    static func currentCondition(wmo code: Int?, precipitationMm: Double?) -> WeatherCondition {
        let fromCode = condition(wmo: code)
        guard let mm = precipitationMm else { return fromCode }
        let measurable = 0.1
        if fromCode == .rain, mm < measurable { return .drizzle }
        guard !fromCode.isPrecipitation, mm >= measurable else { return fromCode }
        return mm < 0.5 ? .drizzle : .rain
    }

    /// WMO weather interpretation codes.
    static func condition(wmo code: Int?) -> WeatherCondition {
        switch code ?? -1 {
        case 0, 1: return .clear
        case 2: return .partlyCloudy
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51, 53, 55: return .drizzle
        case 56, 57, 66, 67: return .sleet
        case 61, 63, 80, 81: return .rain
        case 65, 82: return .heavyRain
        case 71, 73, 75, 77, 85, 86: return .snow
        case 95, 96, 99: return .thunderstorm
        default: return .cloudy
        }
    }
}

// MARK: - DTOs

struct OpenMeteoResponse: Decodable {
    struct Current: Decodable {
        var time: String
        var temperature_2m: Double?
        var apparent_temperature: Double?
        var relative_humidity_2m: Double?
        var is_day: Int?
        var weather_code: Int?
        var precipitation: Double?
        var wind_speed_10m: Double?
        var wind_gusts_10m: Double?
        var wind_direction_10m: Double?
    }
    struct Hourly: Decodable {
        var time: [String]
        var temperature_2m: [Double?]
        var apparent_temperature: [Double?]?
        var precipitation_probability: [Double?]?
        var precipitation: [Double?]?
        var weather_code: [Int?]?
        var wind_speed_10m: [Double?]?
        var wind_gusts_10m: [Double?]?
        var uv_index: [Double?]?
    }
    struct Daily: Decodable {
        var time: [String]
        var weather_code: [Int?]?
        var temperature_2m_max: [Double?]?
        var temperature_2m_min: [Double?]?
        var precipitation_sum: [Double?]?
        var precipitation_probability_max: [Double?]?
        var wind_speed_10m_max: [Double?]?
        var uv_index_max: [Double?]?
        var sunrise: [String?]?
        var sunset: [String?]?
    }
    var utc_offset_seconds: Int?
    var current: Current?
    var hourly: Hourly?
    var daily: Daily?
}

extension Array {
    /// Safe element access that flattens optional elements.
    func at<T>(_ index: Int) -> T? where Element == T? {
        indices.contains(index) ? self[index] : nil
    }
}
