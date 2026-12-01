import Foundation

// The precomputed form of a run. A scheduled job (.github/workflows/forecast-data.yml) downloads one
// Turkey-wide subset per member and hour and publishes one small file per grid cell; the app then fetches
// only the manifest and its own cell instead of ~2000 files from NOAA.

public struct PublishedManifest: Codable, Equatable, Sendable {
    public var schema: Int
    public var model: ForecastModelID
    /// Run identifier, e.g. "2026113006".
    public var run: String
    public var publishedAt: Date
    public var horizonHours: Int
    public var region: GEFSRegion
    public var cells: Int
    public var failedRequests: Int
    public var attribution: String
}

public struct PublishedCell: Codable, Equatable, Sendable {
    public var schema: Int
    public var model: ForecastModelID
    public var run: String
    public var latitude: Double
    public var longitude: Double
    public var gridSpacingDegrees: Double
    public var members: Int
    public var horizonHours: Int
    /// Variable name → step → member; null = missing. Whole numbers in hundredths of the variable's unit
    /// (pressure in tenths of hPa). A variable without any value is left out; see `ForecastVariable.isOptional`.
    public var values: [String: [[Int?]]]
    /// Model surface height in whole metres.
    public var modelElevation: Double?
}

public enum PublishedForecast {
    public static let schema = 1
    public static let manifestPath = "v1/manifest.json"

    /// Stored value per unit: hundredths, except pressure (tenths of hPa keeps it at five digits).
    static func scale(for variable: ForecastVariable) -> Double { variable == .seaLevelPressure ? 10 : 100 }

    public static func cellPath(_ point: Coordinate) -> String {
        "v1/cells/\(String(format: "%.1f_%.1f", point.latitude, point.longitude)).json"
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Publisher

    /// Don't replace published data with the same or an older run.
    public static func isNewer(_ selection: RunSelection, horizonHours: Int, than current: PublishedManifest?) -> Bool {
        guard let current, current.schema == schema else { return true }
        if selection.run.identifier == current.run { return horizonHours > current.horizonHours }
        return selection.run.identifier > current.run
    }

    /// A run with more than 1 % of its files missing isn't published; the previous one stays.
    public static func isPublishable(failedRequests: Int, horizonHours: Int) -> Bool {
        failedRequests * 100 <= GEFS.members.count * GEFS.forecastHours(horizonHours: horizonHours).count
    }

    public static func cell(from forecast: EnsembleForecast) -> PublishedCell {
        var values: [String: [[Int?]]] = [:]
        for (variable, steps) in forecast.series {
            // A variable the model didn't deliver is left out, not written as a table of nulls.
            if variable.isOptional, !steps.contains(where: { !$0.values.isEmpty }) { continue }
            let factor = scale(for: variable)
            values[variable.rawValue] = steps.map { step in
                (0..<forecast.expectedMembers).map { member in step.values[member].map { Int(($0 * factor).rounded()) } }
            }
        }
        return PublishedCell(schema: schema, model: forecast.model, run: forecast.run.identifier,
                             latitude: forecast.gridPoint.latitude, longitude: forecast.gridPoint.longitude,
                             gridSpacingDegrees: forecast.gridSpacingDegrees, members: forecast.expectedMembers,
                             horizonHours: forecast.horizonHours, values: values,
                             modelElevation: forecast.modelElevation?.rounded())
    }

    /// Writes the manifest, one file per cell and a notice with the data's origin.
    @discardableResult
    public static func write(_ forecasts: [EnsembleForecast], region: GEFSRegion, publishedAt: Date,
                             to directory: URL) throws -> PublishedManifest {
        guard let first = forecasts.first else { throw LongRangeError.invalidData("nothing to publish") }
        let attribution = ForecastModelDescriptor.gfsEnsemble.license.attribution
        let manifest = PublishedManifest(schema: schema, model: first.model, run: first.run.identifier,
                                         publishedAt: publishedAt, horizonHours: first.horizonHours, region: region,
                                         cells: forecasts.count, failedRequests: first.failedRequests,
                                         attribution: attribution)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("v1/cells"),
                                                withIntermediateDirectories: true)
        for forecast in forecasts {
            try encoder.encode(cell(from: forecast)).write(to: directory.appendingPathComponent(cellPath(forecast.gridPoint)))
        }
        try encoder.encode(manifest).write(to: directory.appendingPathComponent(manifestPath))
        let notice = """
        # Pofuduk long-range data

        Generated automatically; replaced on every update. NOAA/NCEP GEFS model output on a 0.5° grid:
        temperature, precipitation, 10 m wind, humidity, sea level pressure and snow, converted to °C, mm,
        m/s, %, hPa and m, plus the model's surface height (m). Temperatures are not corrected for height
        here. Not an official forecast or warning.

        \(attribution)

        """
        try Data(notice.utf8).write(to: directory.appendingPathComponent("README.md"))
        return manifest
    }

    // MARK: - Reader

    public static func forecast(from cell: PublishedCell, retrievedAt: Date) throws -> EnsembleForecast {
        guard cell.schema == schema else { throw LongRangeError.invalidData("unknown schema \(cell.schema)") }
        guard let run = ForecastRun(identifier: cell.run) else { throw LongRangeError.invalidData("bad run") }
        let hours = GEFS.forecastHours(horizonHours: cell.horizonHours)
        guard !hours.isEmpty, (1...100).contains(cell.members) else { throw LongRangeError.invalidData("bad shape") }

        var series: [ForecastVariable: [EnsembleStep]] = [:]
        for variable in ForecastVariable.allCases {
            let rows: [[Int?]]
            if let stored = cell.values[variable.rawValue] {
                rows = stored
            } else if variable.isOptional {
                // Published before this variable was added: every value is missing, nothing is made up.
                rows = [[Int?]](repeating: [Int?](repeating: nil, count: cell.members), count: hours.count)
            } else {
                throw LongRangeError.invalidData("bad shape for \(variable.rawValue)")
            }
            guard rows.count == hours.count, rows.allSatisfy({ $0.count == cell.members }) else {
                throw LongRangeError.invalidData("bad shape for \(variable.rawValue)")
            }
            let factor = scale(for: variable)
            series[variable] = try zip(hours, rows).map { hour, row in
                var values: [Int: Double] = [:]
                for (member, packed) in row.enumerated() {
                    guard let packed else { continue }
                    let value = Double(packed) / factor
                    guard variable.plausibleRange.contains(value) else { throw LongRangeError.invalidData("value out of range") }
                    values[member] = value
                }
                let valid = run.referenceTime.addingTimeInterval(Double(hour) * 3600)
                let start = variable.isWindowed ? valid.addingTimeInterval(-Double(GEFS.stepHours) * 3600) : nil
                return EnsembleStep(validTime: valid, windowStart: start, values: values)
            }
        }
        if let height = cell.modelElevation, !ElevationCorrection.plausibleMetres.contains(height) {
            throw LongRangeError.invalidData("height out of range")
        }
        let point = Coordinate(latitude: cell.latitude, longitude: cell.longitude)
        return EnsembleForecast(model: cell.model, selection: RunSelection(run: run), requested: point, gridPoint: point,
                                gridSpacingDegrees: cell.gridSpacingDegrees, expectedMembers: cell.members,
                                horizonHours: hours.last!, series: series, retrievedAt: retrievedAt,
                                modelElevation: cell.modelElevation)
    }
}

/// Reads the published files. Plug it into `CachedEnsembleForecastRepository` for caching and offline use.
public struct PublishedEnsembleProvider: EnsembleForecastProvider {
    /// The `forecast-data` branch the workflow writes.
    public static let defaultBaseURL = URL(string: "https://raw.githubusercontent.com/onurercan88/pofuduk/forecast-data/")!

    public var descriptor: ForecastModelDescriptor { .gfsEnsemble }
    private let http: HTTPClient
    private let baseURL: URL

    public init(http: HTTPClient, baseURL: URL = PublishedEnsembleProvider.defaultBaseURL) {
        self.http = http
        self.baseURL = baseURL
    }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    public func manifest() async throws -> PublishedManifest {
        let response = try await http.get(baseURL.appendingPathComponent(PublishedForecast.manifestPath))
        guard response.statusCode == 200 else { throw LongRangeError.network }
        guard let manifest = try? PublishedForecast.decoder.decode(PublishedManifest.self, from: response.data),
              manifest.schema == PublishedForecast.schema else {
            throw LongRangeError.invalidData("unreadable manifest")
        }
        return manifest
    }

    /// The published run (the publisher already checked that it was complete).
    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        guard let run = ForecastRun(identifier: try await manifest().run) else {
            throw LongRangeError.invalidData("bad run")
        }
        return RunSelection(run: run)
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let path = PublishedForecast.cellPath(gridPoint(for: coordinate))
        let response = try await http.get(baseURL.appendingPathComponent(path))
        if response.statusCode == 404 { throw LongRangeError.outOfCoverage }
        guard response.statusCode == 200 else { throw LongRangeError.network }
        guard let cell = try? PublishedForecast.decoder.decode(PublishedCell.self, from: response.data) else {
            throw LongRangeError.invalidData("unreadable cell")
        }
        var forecast = try PublishedForecast.forecast(from: cell, retrievedAt: now)
        // While an update spreads through caches the cell may still be the previous run: try again later.
        guard forecast.run == selection.run else { throw LongRangeError.network }
        guard forecast.gridPoint == gridPoint(for: coordinate) else { throw LongRangeError.invalidData("wrong cell") }
        for (variable, steps) in forecast.series {
            forecast.series[variable] = steps.filter {
                $0.validTime <= selection.run.referenceTime.addingTimeInterval(Double(horizonHours) * 3600)
            }
        }
        forecast.horizonHours = min(forecast.horizonHours, horizonHours)
        forecast.requested = coordinate
        return forecast
    }
}
