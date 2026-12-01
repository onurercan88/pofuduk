import Foundation

// The model's terrain is a smoothed 0.5° surface, so its 2 m temperature can belong to a height hundreds of
// metres from the real one (Antalya: 725 m instead of 55 m). The correction needs both heights.

/// Real height of a place, with the attribution its source requires.
public struct PlaceElevation: Codable, Equatable, Sendable {
    /// Metres above sea level.
    public var metres: Double
    public var attribution: String

    public init(metres: Double, attribution: String) {
        self.metres = metres
        self.attribution = attribution
    }
}

/// Moves 2 m temperatures to the place's height with the standard lapse rate. An estimate: inversions and sea
/// or valley effects are not captured. 850 hPa and precipitation are never changed.
public struct ElevationCorrection: Codable, Equatable, Sendable {
    public static let degreesPerKilometre = 6.5
    static let plausibleMetres = -500.0...9000.0

    public var modelElevation: Double
    public var place: PlaceElevation

    /// °C added to every member: positive when the model's surface is higher than the place.
    public var temperatureOffset: Double { (modelElevation - place.metres) / 1000 * Self.degreesPerKilometre }

    public init?(modelElevation: Double?, place: PlaceElevation?) {
        guard let modelElevation, let place, Self.plausibleMetres.contains(modelElevation),
              Self.plausibleMetres.contains(place.metres) else { return nil }
        self.modelElevation = modelElevation
        self.place = place
    }

    func applied(to forecast: EnsembleForecast) -> EnsembleForecast {
        var result = forecast
        let offset = temperatureOffset
        for variable in [ForecastVariable.temperature2m, .temperature2mMax, .temperature2mMin] {
            result.series[variable] = forecast.series[variable]?.map { step in
                var step = step
                step.values = step.values.mapValues { $0 + offset }
                return step
            }
        }
        return result
    }
}

public protocol ElevationProvider: Sendable {
    func elevation(at coordinate: Coordinate) async throws -> PlaceElevation
}

/// Copernicus DEM (90 m) through Open-Meteo's elevation API. Free for non-commercial use, attribution
/// required (API_INTEGRATIONS.md). Coordinates are rounded to ~1 km.
public struct OpenMeteoElevationProvider: ElevationProvider {
    public static let attribution = "Yükseklik verisi: Copernicus DEM, Open-Meteo.com (CC BY 4.0)."
    /// Copernicus WorldDEM-90 licence, art. 6(b): the notice for adapted data, shown word for word.
    public static let copernicusNotice = "produced using Copernicus WorldDEM™-90 © DLR e.V. 2010-2014 and "
        + "© Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; "
        + "all rights reserved"
    /// Art. 6(c) disclaimer; the licence allows a translation.
    public static let copernicusDisclaimer = "Copernicus programından yasa veya yetki devriyle sorumlu "
        + "kuruluşlar, Copernicus WorldDEM™-90 kullanımından hiçbir şekilde sorumlu tutulamaz."

    private let http: HTTPClient

    public init(http: HTTPClient) { self.http = http }

    public func elevation(at coordinate: Coordinate) async throws -> PlaceElevation {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/elevation")!
        components.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
        ]
        let response = try await http.get(components.url!)
        guard response.statusCode == 200 else { throw LongRangeError.network }
        struct Body: Decodable { var elevation: [Double] }
        guard let metres = (try? JSONDecoder().decode(Body.self, from: response.data))?.elevation.first,
              ElevationCorrection.plausibleMetres.contains(metres) else {
            throw LongRangeError.invalidData("no elevation")
        }
        return PlaceElevation(metres: metres, attribution: Self.attribution)
    }
}

/// Terrain doesn't change: one request per ~1 km square, kept in `directory` when one is given.
public actor CachedElevationProvider: ElevationProvider {
    private let base: ElevationProvider
    private let file: URL?
    private var known: [String: PlaceElevation] = [:]

    public init(base: ElevationProvider, directory: URL? = nil) {
        self.base = base
        file = directory?.appendingPathComponent("elevations.json")
        if let file, let data = try? Data(contentsOf: file),
           let stored = try? JSONDecoder().decode([String: PlaceElevation].self, from: data) {
            known = stored
        }
    }

    public func elevation(at coordinate: Coordinate) async throws -> PlaceElevation {
        let key = String(format: "%.2f_%.2f", coordinate.latitude, coordinate.longitude)
        if let elevation = known[key] { return elevation }
        let elevation = try await base.elevation(at: coordinate)
        known[key] = elevation
        if let file, let data = try? JSONEncoder().encode(known) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return elevation
    }

    public func removeAll() {
        known = [:]
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
