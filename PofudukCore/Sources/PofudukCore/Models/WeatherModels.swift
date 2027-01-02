import Foundation

public struct Coordinate: Equatable, Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// How a place was determined. IP-based locations are always approximate.
/// `lastKnown`: the device couldn't get a fix right now, so the last GPS place (≤ 12 h old, ~1 km) is used
/// and labelled as such.
public enum LocationSource: String, Codable, Sendable {
    case gps, ipApproximate, manual, demo, lastKnown
}

public struct Place: Equatable, Hashable, Codable, Sendable {
    public var name: String
    public var district: String?
    public var province: String?
    public var coordinate: Coordinate
    public var timeZoneIdentifier: String
    public var source: LocationSource

    public init(name: String, district: String? = nil, province: String? = nil,
                coordinate: Coordinate, timeZoneIdentifier: String, source: LocationSource) {
        self.name = name
        self.district = district
        self.province = province
        self.coordinate = coordinate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.source = source
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? .current }

    public var displayName: String {
        if let district, district != name { return "\(district), \(name)" }
        return name
    }

    /// No country is stored with a place. The box around Turkey also holds Greek islands, Batumi and Aleppo, so the name of a
    /// province or the time zone has to fit, too.
    public var isInTurkey: Bool {
        guard (35.7...42.3).contains(coordinate.latitude), (25.5...45.0).contains(coordinate.longitude) else { return false }
        return timeZoneIdentifier == "Europe/Istanbul" || [province, name].contains { $0.map(TurkishProvinces.isProvince) == true }
    }

    /// Abroad the geocoder's district is a county ("Augsburg, Schwaben"), so the city stands alone. Where the name is the province
    /// (no city known, or a city state) the county stays.
    public var withoutCountyAbroad: Place {
        guard !isInTurkey, name != province else { return self }
        var place = self
        place.district = nil
        return place
    }

    /// A search result as a list row: in Turkey the district, with its province under it. Abroad `district` is a county, so the city
    /// is the title, and the county only tells apart what has the name of its province.
    public var searchRow: (title: String, detail: String?) {
        let isAbroad = timeZoneIdentifier != "Europe/Istanbul"
        let title = isAbroad ? name : (district ?? name)
        let detail = province == title ? district : province
        return (title, detail == title ? nil : detail)
    }
}

/// Provider-independent weather condition.
public enum WeatherCondition: String, Codable, Sendable, CaseIterable {
    case clear, partlyCloudy, cloudy, fog
    case drizzle, rain, heavyRain, thunderstorm
    case snow, sleet
    /// Hail ("dolu"): only Apple Weather reports it on its own; the other sources count it as a thunderstorm or not at all.
    case hail
    case windy

    public var isPrecipitation: Bool {
        switch self {
        case .drizzle, .rain, .heavyRain, .thunderstorm, .snow, .sleet, .hail: return true
        default: return false
        }
    }
}

public struct CurrentWeather: Equatable, Codable, Sendable {
    public var time: Date
    public var temperature: Double
    public var feelsLike: Double
    public var condition: WeatherCondition
    public var humidity: Int
    public var windSpeedKmh: Double
    public var windGustKmh: Double?
    public var windDirectionDegrees: Int?
    public var uvIndex: Double?
    public var isDay: Bool

    public init(time: Date, temperature: Double, feelsLike: Double, condition: WeatherCondition,
                humidity: Int, windSpeedKmh: Double, windGustKmh: Double? = nil,
                windDirectionDegrees: Int? = nil, uvIndex: Double? = nil, isDay: Bool = true) {
        self.time = time
        self.temperature = temperature
        self.feelsLike = feelsLike
        self.condition = condition
        self.humidity = humidity
        self.windSpeedKmh = windSpeedKmh
        self.windGustKmh = windGustKmh
        self.windDirectionDegrees = windDirectionDegrees
        self.uvIndex = uvIndex
        self.isDay = isDay
    }
}

public struct HourlyForecast: Equatable, Codable, Sendable, Identifiable {
    public var id: Date { time }
    public var time: Date
    public var temperature: Double
    public var feelsLike: Double?
    public var condition: WeatherCondition
    /// 0...100
    public var precipitationProbability: Int?
    /// Millimetres expected within this hour.
    public var precipitationMm: Double?
    public var windSpeedKmh: Double?
    public var windGustKmh: Double?
    public var uvIndex: Double?

    public init(time: Date, temperature: Double, feelsLike: Double? = nil, condition: WeatherCondition,
                precipitationProbability: Int? = nil, precipitationMm: Double? = nil,
                windSpeedKmh: Double? = nil, windGustKmh: Double? = nil, uvIndex: Double? = nil) {
        self.time = time
        self.temperature = temperature
        self.feelsLike = feelsLike
        self.condition = condition
        self.precipitationProbability = precipitationProbability
        self.precipitationMm = precipitationMm
        self.windSpeedKmh = windSpeedKmh
        self.windGustKmh = windGustKmh
        self.uvIndex = uvIndex
    }
}

public struct DailyForecast: Equatable, Codable, Sendable, Identifiable {
    public var id: Date { date }
    /// Start of the day in the place's time zone.
    public var date: Date
    public var minTemperature: Double
    public var maxTemperature: Double
    public var condition: WeatherCondition
    public var precipitationProbability: Int?
    public var precipitationSumMm: Double?
    public var maxWindKmh: Double?
    public var uvIndexMax: Double?
    public var sunrise: Date?
    public var sunset: Date?

    public init(date: Date, minTemperature: Double, maxTemperature: Double, condition: WeatherCondition,
                precipitationProbability: Int? = nil, precipitationSumMm: Double? = nil,
                maxWindKmh: Double? = nil, uvIndexMax: Double? = nil,
                sunrise: Date? = nil, sunset: Date? = nil) {
        self.date = date
        self.minTemperature = minTemperature
        self.maxTemperature = maxTemperature
        self.condition = condition
        self.precipitationProbability = precipitationProbability
        self.precipitationSumMm = precipitationSumMm
        self.maxWindKmh = maxWindKmh
        self.uvIndexMax = uvIndexMax
        self.sunrise = sunrise
        self.sunset = sunset
    }
}

extension Array where Element == DailyForecast {
    /// Whether the sun is up at `date` (sun or moon in the picture): between that day's sunrise and sunset,
    /// 06–18 when the source gives none.
    public func isDaylight(at date: Date, timeZone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if let day = first(where: { calendar.isDate($0.date, inSameDayAs: date) }),
           let sunrise = day.sunrise, let sunset = day.sunset {
            return date >= sunrise && date < sunset
        }
        return (6..<18).contains(calendar.component(.hour, from: date))
    }
}

public enum WeatherDataSource: String, Codable, Sendable {
    case weatherAPI, openMeteo
    /// Apple Weather (WeatherKit). Only cross-checks current conditions; never the forecast source.
    case appleWeather
    /// Built-in sample data. Must always be labelled as such in the UI.
    case demo

    public var attribution: String {
        switch self {
        case .weatherAPI: return "WeatherAPI.com"
        case .openMeteo: return "Open-Meteo.com"
        case .appleWeather: return "Apple Weather"
        case .demo: return "Örnek veri"
        }
    }
}

/// A forecast plus provenance. Never present an expired snapshot as live.
public struct WeatherSnapshot: Equatable, Codable, Sendable {
    public var place: Place
    public var current: CurrentWeather
    public var hourly: [HourlyForecast]
    public var daily: [DailyForecast]
    public var source: WeatherDataSource
    public var retrievedAt: Date
    public var expiresAt: Date
    /// Set when `current` was cross-checked against a second source (needs its own attribution in the UI).
    public var crossCheckSource: WeatherDataSource?

    public init(place: Place, current: CurrentWeather, hourly: [HourlyForecast], daily: [DailyForecast],
                source: WeatherDataSource, retrievedAt: Date, expiresAt: Date,
                crossCheckSource: WeatherDataSource? = nil) {
        self.place = place
        self.current = current
        self.hourly = hourly.sorted { $0.time < $1.time }
        self.daily = daily.sorted { $0.date < $1.date }
        self.source = source
        self.retrievedAt = retrievedAt
        self.expiresAt = expiresAt
        self.crossCheckSource = crossCheckSource
    }

    public func isStale(at now: Date) -> Bool { now >= expiresAt }

    /// From this age on, opening the app looks for a newer forecast, although this one is still current for a while.
    public static let renewalAge: TimeInterval = 10 * 60

    public func isWorthRenewing(at now: Date) -> Bool {
        isStale(at: now) || now.timeIntervalSince(retrievedAt) >= Self.renewalAge
    }

    /// A renewal that failed brings the saved copy of this forecast, without the rain that a second forecast added to it: then
    /// this one stays, at the place just found (a fix that failed this time does not count). Nil if `loaded` is newer or for
    /// another place.
    public func kept(insteadOf loaded: WeatherSnapshot) -> WeatherSnapshot? {
        guard loaded.retrievedAt <= retrievedAt,
              LocationPreference.coarsened(loaded.place.coordinate) == LocationPreference.coarsened(place.coordinate) else { return nil }
        var kept = self
        if loaded.place.source != .lastKnown { kept.place = loaded.place }
        return kept
    }
}
