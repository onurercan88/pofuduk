import Foundation

/// Normalised forecast variables. Units are fixed per variable: temperatures in °C, precipitation in mm,
/// wind in m/s, pressure in hPa, humidity and cloud cover in %, snow depth in m.
public enum ForecastVariable: String, Codable, Sendable, CaseIterable {
    /// Instantaneous 2 m air temperature (°C): daily-life temperature.
    case temperature2m
    /// Highest / lowest 2 m temperature inside a window (°C).
    case temperature2mMax, temperature2mMin
    /// Instantaneous temperature at 850 hPa (°C). Describes the air mass only; never a surface or felt temperature.
    case temperature850hPa
    /// Amount accumulated inside a window (mm). An amount, not a probability.
    case precipitation
    /// Instantaneous 2 m relative humidity (%).
    case relativeHumidity2m
    /// Instantaneous 10 m wind components (m/s): towards the east and towards the north. Speed and direction
    /// come from the pair; the model gives no gusts.
    case windU10m, windV10m
    /// Instantaneous mean sea level pressure (hPa).
    case seaLevelPressure
    /// Share of a window in which the model's precipitation type is snow (0...1), the model's window average.
    /// It says what kind of precipitation falls, not how much.
    case snowFraction
    /// Instantaneous snow depth on the ground (m). A value of the model's land surface on a coarse grid.
    case snowDepth
    /// Mean cloud cover of the whole sky inside a window (%, 0...100).
    case cloudCover

    /// Windowed variables cover a period; the others are values at one instant.
    public var isWindowed: Bool {
        switch self {
        case .temperature2mMax, .temperature2mMin, .precipitation, .snowFraction, .cloudCover: return true
        case .temperature2m, .temperature850hPa, .relativeHumidity2m, .windU10m, .windV10m, .seaLevelPressure,
             .snowDepth: return false
        }
    }

    /// Added after the first published files: a file without them is still read, they are just missing.
    public var isOptional: Bool {
        switch self {
        case .temperature2m, .temperature2mMax, .temperature2mMin, .temperature850hPa, .precipitation: return false
        case .relativeHumidity2m, .windU10m, .windV10m, .seaLevelPressure, .snowFraction, .snowDepth, .cloudCover: return true
        }
    }

    /// A value outside this range means a wrong unit or field.
    public var plausibleRange: ClosedRange<Double> {
        switch self {
        case .temperature2m, .temperature2mMax, .temperature2mMin, .temperature850hPa: return -120...80
        case .precipitation: return 0...2000
        case .relativeHumidity2m, .cloudCover: return 0...100
        case .windU10m, .windV10m: return -150...150
        case .seaLevelPressure: return 850...1100
        case .snowFraction: return 0...1
        case .snowDepth: return 0...15
        }
    }
}

public enum ForecastModelID: String, Codable, Sendable, CaseIterable {
    case gfsEnsemble, ecmwfEnsemble, icon, gemEnsemble, wetterzentrale
}

extension ForecastModelID {
    /// How the report's sentences name the model.
    public var turkishName: String {
        switch self {
        case .gfsEnsemble: return "NOAA"
        case .ecmwfEnsemble: return "ECMWF"
        case .icon: return "Alman ICON"
        case .gemEnsemble: return "Kanada GEM"
        case .wetterzentrale: return "Wetterzentrale"
        }
    }
}

/// One model cycle, identified by its UTC reference time.
public struct ForecastRun: Codable, Hashable, Sendable {
    public var referenceTime: Date
    public init(referenceTime: Date) { self.referenceTime = referenceTime }

    /// From "2026113006"; nil for anything that isn't a real date and hour.
    public init?(identifier: String) {
        guard identifier.count == 10, identifier.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        func number(_ from: Int, _ length: Int) -> Int { Int(identifier.dropFirst(from).prefix(length))! }
        let parts = DateComponents(year: number(0, 4), month: number(4, 2), day: number(6, 2), hour: number(8, 2))
        guard let date = Calendar.utc.date(from: parts) else { return nil }
        referenceTime = date
        guard self.identifier == identifier else { return nil }
    }

    /// "2026113006"
    public var identifier: String { dayStamp + hourStamp }
    public var dayStamp: String { String(format: "%04d%02d%02d", components.year!, components.month!, components.day!) }
    public var hourStamp: String { String(format: "%02d", components.hour!) }

    private var components: DateComponents {
        Calendar.utc.dateComponents([.year, .month, .day, .hour], from: referenceTime)
    }
}

extension Calendar {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
}

/// How much of a run was published when it was checked.
public struct RunCompleteness: Codable, Equatable, Sendable {
    public var run: ForecastRun
    public var availableFiles: Int
    public var expectedFiles: Int

    public var isComplete: Bool { expectedFiles > 0 && availableFiles == expectedFiles }

    public init(run: ForecastRun, availableFiles: Int, expectedFiles: Int) {
        self.run = run
        self.availableFiles = availableFiles
        self.expectedFiles = expectedFiles
    }
}

/// The newest complete run, plus the newer ones that were passed over.
public struct RunSelection: Codable, Equatable, Sendable {
    public var run: ForecastRun
    public var newerIncomplete: [RunCompleteness]
    /// The last hour after the start of the run that a report can use, when the source has the run beyond the regular
    /// horizon (`OpenMeteoEnsemble.lastHour`); nil everywhere else.
    public var lastHour: Int?
    public init(run: ForecastRun, newerIncomplete: [RunCompleteness] = [], lastHour: Int? = nil) {
        self.run = run
        self.newerIncomplete = newerIncomplete
        self.lastHour = lastHour
    }
}

public struct EnsembleStep: Codable, Equatable, Sendable {
    /// The instant of the value, or the end of its window.
    public var validTime: Date
    /// Set for windowed variables only.
    public var windowStart: Date?
    /// Member number (0 = control) → value. A member without data is absent, never zero.
    public var values: [Int: Double]

    public init(validTime: Date, windowStart: Date? = nil, values: [Int: Double]) {
        self.validTime = validTime
        self.windowStart = windowStart
        self.values = values
    }
}

/// Where the numbers of a forecast came from, beyond the model. nil = the files the data job publishes (NOAA GEFS
/// as downloaded and checked by us).
public enum ForecastProvenance: String, Codable, Sendable {
    /// Open-Meteo's ensemble API, which serves the same GEFS members (derived hourly values, its own height
    /// correction). Used only when the published data is missing or old, or does not cover the place.
    case openMeteo
}

/// Normalised ensemble data for one grid point of one run.
public struct EnsembleForecast: Codable, Equatable, Sendable {
    public var model: ForecastModelID
    public var selection: RunSelection
    public var requested: Coordinate
    /// The model grid point the values belong to (not the user's exact position).
    public var gridPoint: Coordinate
    public var gridSpacingDegrees: Double
    public var expectedMembers: Int
    public var horizonHours: Int
    /// Every requested step is listed, even when no member delivered it.
    public var series: [ForecastVariable: [EnsembleStep]]
    public var retrievedAt: Date
    public var failedRequests: Int
    /// Height (m) of the model's smoothed surface at the grid point; nil when it couldn't be read.
    public var modelElevation: Double?
    /// True when a newer fetch failed and this is the last successful copy.
    public var isCachedFallback = false
    public var provenance: ForecastProvenance?

    public var run: ForecastRun { selection.run }

    public init(model: ForecastModelID, selection: RunSelection, requested: Coordinate, gridPoint: Coordinate,
                gridSpacingDegrees: Double, expectedMembers: Int, horizonHours: Int,
                series: [ForecastVariable: [EnsembleStep]], retrievedAt: Date, failedRequests: Int = 0,
                modelElevation: Double? = nil) {
        self.model = model
        self.selection = selection
        self.requested = requested
        self.gridPoint = gridPoint
        self.gridSpacingDegrees = gridSpacingDegrees
        self.expectedMembers = expectedMembers
        self.horizonHours = horizonHours
        self.series = series
        self.retrievedAt = retrievedAt
        self.failedRequests = failedRequests
        self.modelElevation = modelElevation
    }
}

public enum LongRangeError: Error, Equatable, Sendable {
    case noCompleteRun([RunCompleteness])
    case rateLimited
    case network
    case invalidData(String)
    case outOfForecastRange
    /// No published data for this location. Shown only without a backup source, which covers every place.
    case outOfCoverage
    /// The newest data there is has passed `LongRangeForecastService.maximumRunAge`: its first days are over, so it
    /// is no longer shown as a forecast.
    case tooOld
}
