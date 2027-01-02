import Foundation

// GFS Ensemble (GEFS) from NOAA NOMADS: directory listings to find a complete run, and the GRIB filter
// to download a few grid points per member and forecast hour.

public enum GEFS {
    /// Control (0) + 30 perturbed members.
    public static let members = Array(0...30)
    public static let gridSpacing = 0.5
    public static let maxHorizonHours = 384
    /// Windowed fields reset every 6 hours, so 6-hourly steps give clean, non-overlapping windows.
    public static let stepHours = 6

    public static func forecastHours(horizonHours: Int) -> [Int] {
        Array(stride(from: stepHours, through: min(horizonHours, maxHorizonHours), by: stepHours))
    }

    static func directory(_ run: ForecastRun) -> String {
        "gefs.\(run.dayStamp)/\(run.hourStamp)/atmos/pgrb2ap5"
    }

    static func fileName(run: ForecastRun, member: Int, hour: Int) -> String {
        let name = member == 0 ? "gec00" : String(format: "gep%02d", member)
        return "\(name).t\(run.hourStamp)z.pgrb2a.0p50.f\(String(format: "%03d", hour))"
    }

    public static func listingURL(_ run: ForecastRun) -> URL {
        URL(string: "https://nomads.ncep.noaa.gov/pub/data/nccf/com/gens/prod/\(directory(run))/")!
    }

    /// What one request asks for. The filter returns every variable at every level listed, so a few extra
    /// messages come back (wind and humidity at 850 hPa); `GEFSNormalizer` ignores what it doesn't need.
    /// More variables cost bytes, not requests.
    static let forecastFields = [
        // temperature, window maximum and minimum, precipitation, humidity, wind components, sea level pressure,
        // snow type share, snow depth
        "var_TMP=on", "var_TMAX=on", "var_TMIN=on", "var_APCP=on",
        "var_RH=on", "var_UGRD=on", "var_VGRD=on", "var_PRMSL=on", "var_CSNOW=on", "var_SNOD=on",
        "lev_2_m_above_ground=on", "lev_10_m_above_ground=on", "lev_850_mb=on", "lev_mean_sea_level=on",
        "lev_surface=on"
    ]

    private static func filterURL(run: ForecastRun, member: Int, hour: Int, region: GEFSRegion,
                                  fields: [String]) -> URL {
        func east(_ longitude: Double) -> Double { longitude < 0 ? longitude + 360 : longitude }
        let query = (["dir=%2F" + directory(run).replacingOccurrences(of: "/", with: "%2F"),
                      "file=" + fileName(run: run, member: member, hour: hour)] + fields + [
            "subregion=",
            "toplat=\(region.north)",
            "leftlon=\(east(region.west))",
            "rightlon=\(east(region.east))",
            "bottomlat=\(region.south)"
        ]).joined(separator: "&")
        return URL(string: "https://nomads.ncep.noaa.gov/cgi-bin/filter_gefs_atmos_0p50a.pl?\(query)")!
    }

    /// Temperatures, precipitation, humidity, wind, pressure and snow for every point of `region`.
    public static func subsetURL(run: ForecastRun, member: Int, hour: Int, region: GEFSRegion) -> URL {
        filterURL(run: run, member: member, hour: hour, region: region, fields: forecastFields)
    }

    /// The model's surface height for `region`: one extra file per run (control member, analysis hour).
    public static func terrainURL(run: ForecastRun, region: GEFSRegion) -> URL {
        filterURL(run: run, member: 0, hour: 0, region: region, fields: ["var_HGT=on", "lev_surface=on"])
    }

    public static func gridPoint(for coordinate: Coordinate) -> Coordinate {
        Coordinate(latitude: (coordinate.latitude / gridSpacing).rounded() * gridSpacing,
                   longitude: (coordinate.longitude / gridSpacing).rounded() * gridSpacing)
    }

    static func isRateLimited(_ response: HTTPResponse) -> Bool {
        if response.statusCode == 429 || response.statusCode == 302 { return true }
        let text = String(decoding: response.data.prefix(2000), as: UTF8.self)
        // NOAA answers throttled or blocked clients with an HTML page.
        return text.contains("Over Rate Limit") || text.contains("Connection Has Been Blocked")
    }
}

/// A box on the model grid. One request returns all of its points, so a region costs as much as one point.
public struct GEFSRegion: Codable, Equatable, Sendable {
    public var south, north, west, east: Double

    public init(south: Double, north: Double, west: Double, east: Double) {
        self.south = south
        self.north = north
        self.west = west
        self.east = east
    }

    /// Every grid cell nearest to a place in Turkey.
    public static let turkey = GEFSRegion(south: 35.5, north: 42.5, west: 25.5, east: 45)

    /// One grid step around a grid point.
    static func around(_ center: Coordinate) -> GEFSRegion {
        GEFSRegion(south: max(-90, center.latitude - GEFS.gridSpacing), north: min(90, center.latitude + GEFS.gridSpacing),
                   west: center.longitude - GEFS.gridSpacing, east: center.longitude + GEFS.gridSpacing)
    }

    /// Grid points south to north, west to east.
    public var points: [Coordinate] {
        let step = GEFS.gridSpacing
        return stride(from: south, through: north, by: step).flatMap { latitude in
            stride(from: west, through: east, by: step).map { Coordinate(latitude: latitude, longitude: $0) }
        }
    }
}

// MARK: - Run resolution

/// Picks the newest run for which every member has every required forecast hour published.
/// A freshly started run lists only its first hours and is therefore never used as if complete.
public struct GFSEnsembleRunResolver: ForecastRunResolver {
    private let http: HTTPClient
    /// 8 six-hourly cycles = two days back.
    private let maxCandidates: Int

    public init(http: HTTPClient, maxCandidates: Int = 8) {
        self.http = http
        self.maxCandidates = maxCandidates
    }

    public func resolve(horizonHours: Int, now: Date) async throws -> RunSelection {
        let cycle: TimeInterval = 6 * 3600
        let latest = (now.timeIntervalSince1970 / cycle).rounded(.down) * cycle
        var skipped: [RunCompleteness] = []
        for index in 0..<maxCandidates {
            let run = ForecastRun(referenceTime: Date(timeIntervalSince1970: latest - Double(index) * cycle))
            let status = try await completeness(of: run, horizonHours: horizonHours)
            if status.isComplete { return RunSelection(run: run, newerIncomplete: skipped) }
            skipped.append(status)
        }
        throw LongRangeError.noCompleteRun(skipped)
    }

    func completeness(of run: ForecastRun, horizonHours: Int) async throws -> RunCompleteness {
        // A file's index is written after the file itself, so it marks a finished file.
        let expected = GEFS.members.flatMap { member in
            GEFS.forecastHours(horizonHours: horizonHours).map { GEFS.fileName(run: run, member: member, hour: $0) + ".idx" }
        }
        let response = try await http.get(GEFS.listingURL(run))
        if GEFS.isRateLimited(response) { throw LongRangeError.rateLimited }
        switch response.statusCode {
        case 200:
            let listed = Set(String(decoding: response.data, as: UTF8.self)
                .split(separator: "\"").filter { $0.hasSuffix(".idx") }.map(String.init))
            return RunCompleteness(run: run, availableFiles: expected.filter(listed.contains).count,
                                   expectedFiles: expected.count)
        case 403, 404:
            // NOMADS answers 403 for a directory that doesn't exist yet.
            return RunCompleteness(run: run, availableFiles: 0, expectedFiles: expected.count)
        default:
            throw LongRangeError.network
        }
    }
}

// MARK: - Provider

/// Spaces request starts so the data server's rate limit is respected.
actor RequestThrottle {
    private let interval: TimeInterval
    private var next = Date.distantPast

    init(requestsPerMinute: Int) {
        interval = requestsPerMinute > 0 ? 60 / Double(requestsPerMinute) : 0
    }

    func waitForTurn() async throws {
        let now = Date()
        let start = max(now, next)
        next = start.addingTimeInterval(interval)
        let delay = start.timeIntervalSince(now)
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
    }
}

public struct GFSEnsembleProvider: EnsembleForecastProvider {
    public var descriptor: ForecastModelDescriptor { .gfsEnsemble }

    private let http: HTTPClient
    private let resolver: ForecastRunResolver
    private let throttle: RequestThrottle
    private let concurrency: Int
    private let progress: (@Sendable (_ done: Int, _ total: Int) -> Void)?

    /// - Parameter requestsPerMinute: NOAA publishes no figure we could verify; stay well below the 120 often quoted.
    ///   0 disables throttling (tests only).
    public init(http: HTTPClient, resolver: ForecastRunResolver? = nil, requestsPerMinute: Int = 60,
                concurrency: Int = 4, progress: (@Sendable (Int, Int) -> Void)? = nil) {
        self.http = http
        self.resolver = resolver ?? GFSEnsembleRunResolver(http: http)
        self.throttle = RequestThrottle(requestsPerMinute: requestsPerMinute)
        self.concurrency = max(1, concurrency)
        self.progress = progress
    }

    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        try await resolver.resolve(horizonHours: horizonHours, now: now)
    }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    private struct Request: Sendable {
        var member: Int
        var hour: Int
    }

    private struct Download: Sendable {
        var request: Request
        /// One entry per wanted point; nil when the file couldn't be downloaded.
        var values: [[ForecastVariable: Double]]?
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let center = GEFS.gridPoint(for: coordinate)
        var forecast = try await fetch(box: .around(center), points: [center], selection: selection,
                                       horizonHours: horizonHours, now: now)[0]
        forecast.requested = coordinate
        return forecast
    }

    /// Every grid point of a region, for the same number of requests as a single point.
    public func forecasts(for region: GEFSRegion, selection: RunSelection, horizonHours: Int,
                          now: Date) async throws -> [EnsembleForecast] {
        try await fetch(box: region, points: region.points, selection: selection, horizonHours: horizonHours, now: now)
    }

    private func fetch(box: GEFSRegion, points: [Coordinate], selection: RunSelection, horizonHours: Int,
                       now: Date) async throws -> [EnsembleForecast] {
        let run = selection.run
        let hours = GEFS.forecastHours(horizonHours: horizonHours)
        var pending = hours.flatMap { hour in GEFS.members.map { Request(member: $0, hour: hour) } }
        let total = pending.count
        guard total > 0, !points.isEmpty else { throw LongRangeError.outOfForecastRange }

        // point -> variable -> step -> member
        let empty = Dictionary(uniqueKeysWithValues: ForecastVariable.allCases.map {
            ($0, [[Int: Double]](repeating: [:], count: hours.count))
        })
        var table = [[ForecastVariable: [[Int: Double]]]](repeating: empty, count: points.count)
        var done = 0
        var received = false

        // Files that failed get one more try at the end.
        for _ in 0..<2 where !pending.isEmpty {
            var failed: [Request] = []
            var failuresInARow = 0
            try await withThrowingTaskGroup(of: Download.self) { group in
                var queue = pending.makeIterator()
                for _ in 0..<concurrency {
                    guard let request = queue.next() else { break }
                    group.addTask { try await self.download(request, run: run, box: box, points: points) }
                }
                while let result = try await group.next() {
                    if let values = result.values {
                        failuresInARow = 0
                        done += 1
                        let step = result.request.hour / GEFS.stepHours - 1
                        for (point, variables) in values.enumerated() {
                            for (variable, value) in variables {
                                table[point][variable]![step][result.request.member] = value
                                received = true
                            }
                        }
                        progress?(done, total)
                    } else {
                        failed.append(result.request)
                        failuresInARow += 1
                        // Don't keep hammering a server that stopped answering.
                        if failuresInARow >= 20 { throw LongRangeError.network }
                    }
                    if let request = queue.next() {
                        group.addTask { try await self.download(request, run: run, box: box, points: points) }
                    }
                }
            }
            pending = failed
        }
        guard received else { throw LongRangeError.network }
        let terrain = try await surfaceHeights(run: run, box: box, points: points)

        return points.enumerated().map { index, point in
            var series: [ForecastVariable: [EnsembleStep]] = [:]
            for variable in ForecastVariable.allCases {
                series[variable] = hours.enumerated().map { step, hour in
                    let valid = run.referenceTime.addingTimeInterval(Double(hour) * 3600)
                    let start = variable.isWindowed ? valid.addingTimeInterval(-Double(GEFS.stepHours) * 3600) : nil
                    return EnsembleStep(validTime: valid, windowStart: start, values: table[index][variable]![step])
                }
            }
            return EnsembleForecast(model: .gfsEnsemble, selection: selection, requested: point, gridPoint: point,
                                    gridSpacingDegrees: GEFS.gridSpacing, expectedMembers: GEFS.members.count,
                                    horizonHours: hours.last!, series: series, retrievedAt: now,
                                    failedRequests: pending.count, modelElevation: terrain[index])
        }
    }

    /// Best effort: without it the temperatures are still usable, only not corrected for height.
    private func surfaceHeights(run: ForecastRun, box: GEFSRegion, points: [Coordinate]) async throws -> [Double?] {
        for _ in 0..<2 {
            try await throttle.waitForTurn()
            do {
                let response = try await http.get(GEFS.terrainURL(run: run, region: box))
                guard response.statusCode == 200, response.data.starts(with: Array("GRIB".utf8)) else { continue }
                return try GEFSNormalizer.surfaceHeights(from: GRIB2Decoder.decode(response.data), run: run, at: points)
            } catch {
                try Task.checkCancellation()
            }
        }
        return Array(repeating: nil, count: points.count)
    }

    private func download(_ request: Request, run: ForecastRun, box: GEFSRegion,
                          points: [Coordinate]) async throws -> Download {
        try await throttle.waitForTurn()
        let url = GEFS.subsetURL(run: run, member: request.member, hour: request.hour, region: box)
        let response: HTTPResponse
        do {
            response = try await http.get(url)
        } catch {
            try Task.checkCancellation()
            return Download(request: request, values: nil)
        }
        if GEFS.isRateLimited(response) || response.statusCode == 403 { throw LongRangeError.rateLimited }
        // An error page is a missing file; a GRIB file we cannot read is a real error and throws below.
        guard response.statusCode == 200, response.data.starts(with: Array("GRIB".utf8)) else {
            return Download(request: request, values: nil)
        }
        let values = try GEFSNormalizer.values(from: GRIB2Decoder.decode(response.data), run: run,
                                               member: request.member, hour: request.hour, at: points)
        return Download(request: request, values: values)
    }
}

// MARK: - Normalisation

/// Turns decoded GRIB2 fields into Pofuduk variables. A field is accepted only when parameter, level,
/// window, run and member all match exactly, so an 850 hPa or skin temperature can never pose as 2 m.
enum GEFSNormalizer {
    static func variable(of field: GRIB2Field) -> ForecastVariable? {
        guard field.discipline == 0 else { return nil }
        let at2m = field.surfaceType == 103 && field.surfaceValue == 2
        let at10m = field.surfaceType == 103 && field.surfaceValue == 10
        let at850 = field.surfaceType == 100 && field.surfaceValue == 85_000
        let atSurface = field.surfaceType == 1
        let atSeaLevel = field.surfaceType == 101
        let instant = field.windowEnd == nil
        // GRIB2 parameters (discipline 0): category/number. 1/195 is NCEP's local "categorical snow".
        switch (field.category, field.number) {
        case (0, 0) where at2m && instant: return .temperature2m
        case (0, 0) where at850 && instant: return .temperature850hPa
        case (0, 4) where at2m && field.statistic == 2: return .temperature2mMax
        case (0, 5) where at2m && field.statistic == 3: return .temperature2mMin
        case (1, 8) where atSurface && field.statistic == 1: return .precipitation
        case (1, 1) where at2m && instant: return .relativeHumidity2m
        case (2, 2) where at10m && instant: return .windU10m
        case (2, 3) where at10m && instant: return .windV10m
        case (3, 1) where atSeaLevel && instant: return .seaLevelPressure
        case (1, 195) where atSurface && field.statistic == 0: return .snowFraction
        case (1, 11) where atSurface && instant: return .snowDepth
        default: return nil
        }
    }

    /// Values at `points` (which must be grid points of the file), in the same order.
    static func values(from fields: [GRIB2Field], run: ForecastRun, member: Int, hour: Int,
                       at points: [Coordinate]) throws -> [[ForecastVariable: Double]] {
        var values = [[ForecastVariable: Double]](repeating: [:], count: points.count)
        let valid = run.referenceTime.addingTimeInterval(Double(hour) * 3600)
        for field in fields {
            guard let variable = variable(of: field) else { continue }
            guard field.referenceTime == run.referenceTime else {
                throw LongRangeError.invalidData("file belongs to another run")
            }
            let fieldMember = field.ensembleType <= 1 ? 0 : field.perturbationNumber
            guard fieldMember == member else { throw LongRangeError.invalidData("file belongs to another member") }
            if variable.isWindowed {
                guard field.windowEnd == valid, field.forecastHour == hour - GEFS.stepHours else {
                    throw LongRangeError.invalidData("unexpected accumulation window")
                }
            } else {
                guard field.forecastHour == hour else { throw LongRangeError.invalidData("unexpected forecast hour") }
            }
            for (i, point) in points.enumerated() {
                guard let index = field.grid.index(of: point) else {
                    throw LongRangeError.invalidData("subset doesn't cover the location")
                }
                guard let raw = field.values[index] else { continue }
                values[i][variable] = try convert(raw, variable)
            }
        }
        return values
    }

    /// Model surface height (geopotential height at the ground, m) at `points`.
    static func surfaceHeights(from fields: [GRIB2Field], run: ForecastRun, at points: [Coordinate]) throws -> [Double?] {
        guard let field = fields.first(where: {
            $0.discipline == 0 && $0.category == 3 && $0.number == 5 && $0.surfaceType == 1
        }), field.referenceTime == run.referenceTime else {
            throw LongRangeError.invalidData("no surface height for this run")
        }
        return try points.map { point in
            guard let index = field.grid.index(of: point) else {
                throw LongRangeError.invalidData("subset doesn't cover the location")
            }
            guard let height = field.values[index] else { return nil }
            guard ElevationCorrection.plausibleMetres.contains(height) else {
                throw LongRangeError.invalidData("height out of range: \(height)")
            }
            return height
        }
    }

    /// GRIB units: temperature in K, precipitation in kg/m² (= mm), humidity in %, wind in m/s, pressure in Pa,
    /// snow type share 0...1, snow depth in m. Implausible values mean a wrong unit or field.
    static func convert(_ raw: Double, _ variable: ForecastVariable) throws -> Double {
        func invalid(_ what: String) -> LongRangeError { .invalidData("\(what): \(raw)") }
        switch variable {
        case .temperature2m, .temperature2mMax, .temperature2mMin, .temperature850hPa:
            guard raw > 150, raw < 350 else { throw invalid("temperature not in kelvin") }
            return raw - 273.15
        case .precipitation:
            guard raw > -0.01, raw < 2000 else { throw invalid("precipitation out of range") }
            return max(0, raw)
        case .relativeHumidity2m, .cloudCover:
            // The model may overshoot 100 % a little. (No cloud cover is read from these files: `variable(of:)`.)
            guard raw > -1, raw < 105 else { throw invalid("percentage out of range") }
            return min(100, max(0, raw))
        case .windU10m, .windV10m:
            guard abs(raw) < 150 else { throw invalid("wind out of range") }
            return raw
        case .seaLevelPressure:
            guard raw > 85_000, raw < 110_000 else { throw invalid("pressure not in pascal") }
            return raw / 100
        case .snowFraction:
            guard raw > -0.01, raw < 1.01 else { throw invalid("snow share out of range") }
            return min(1, max(0, raw))
        case .snowDepth:
            guard raw > -0.001, raw < 15 else { throw invalid("snow depth out of range") }
            return max(0, raw)
        }
    }
}
