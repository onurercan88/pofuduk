import Foundation

// Contracts for long-range data sources, and the registry of what may actually be used.
// Spec names drop the `I` prefix, as elsewhere in the package.

public enum ForecastModelKind: String, Codable, Sendable {
    case ensemble, deterministic, referenceOnly
}

public enum ForecastAccessStatus: String, Codable, Sendable {
    /// Implemented and fetching real data.
    case available
    /// Published openly, but files are too large or packed to process on the phone.
    case requiresServerProcessing
    /// Only studied for method; no data or graphics are taken.
    case referenceOnly
}

public struct DataLicense: Codable, Equatable, Sendable {
    public var name: String
    public var attribution: String
    public var url: String
    /// True only when an open licence or written permission allowing reuse in the app was checked.
    public var reuseVerified: Bool

    public init(name: String, attribution: String, url: String, reuseVerified: Bool) {
        self.name = name
        self.attribution = attribution
        self.url = url
        self.reuseVerified = reuseVerified
    }
}

public struct ForecastModelDescriptor: Codable, Equatable, Sendable {
    public var id: ForecastModelID
    public var name: String
    public var kind: ForecastModelKind
    public var source: String
    public var gridSpacingDegrees: Double?
    /// Only what Pofuduk can really deliver from this source today.
    public var variables: [ForecastVariable]
    public var memberCount: Int?
    public var maxHorizonHours: Int?
    public var license: DataLicense
    public var status: ForecastAccessStatus
}

public protocol ForecastProvider: Sendable {
    var descriptor: ForecastModelDescriptor { get }
}

public protocol EnsembleForecastProvider: ForecastProvider {
    /// Newest run that has every file needed up to `horizonHours`.
    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection
    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int, now: Date) async throws -> EnsembleForecast
    /// Grid point a coordinate maps to (used as the cache key).
    func gridPoint(for coordinate: Coordinate) -> Coordinate
}

public protocol ForecastRunResolver: Sendable {
    func resolve(horizonHours: Int, now: Date) async throws -> RunSelection
}

public protocol ForecastRepository: Sendable {
    func ensembleForecast(for coordinate: Coordinate, horizonHours: Int, now: Date) async throws -> EnsembleForecast
}

public protocol DataLicenseValidator: Sendable {
    func mayUse(_ model: ForecastModelDescriptor) -> Bool
}

public struct DefaultDataLicenseValidator: DataLicenseValidator {
    public init() {}
    public func mayUse(_ model: ForecastModelDescriptor) -> Bool {
        model.license.reuseVerified && !model.license.attribution.isEmpty && model.kind != .referenceOnly
    }
}

public protocol ForecastModelRegistry: Sendable {
    var models: [ForecastModelDescriptor] { get }
}

extension ForecastModelRegistry {
    public func descriptor(_ id: ForecastModelID) -> ForecastModelDescriptor? { models.first { $0.id == id } }

    /// Models whose data can be shown: implemented and licensed.
    public func usableModels(_ validator: DataLicenseValidator = DefaultDataLicenseValidator()) -> [ForecastModelDescriptor] {
        models.filter { $0.status == .available && validator.mayUse($0) }
    }
}

public struct DefaultForecastModelRegistry: ForecastModelRegistry {
    public init() {}
    public var models: [ForecastModelDescriptor] {
        [.gfsEnsemble, .ecmwfEnsemble, .icon, .gemEnsemble, .wetterzentrale]
    }
}

/// Findings and terms: LONG_RANGE_FORECAST.md (checked 2026-11-30).
extension ForecastModelDescriptor {
    public static let gfsEnsemble = ForecastModelDescriptor(
        id: .gfsEnsemble, name: "GFS Ensemble (GEFS)", kind: .ensemble, source: "NOAA/NCEP NOMADS",
        gridSpacingDegrees: 0.5,
        // The cloud cover comes from Open-Meteo only (`OpenMeteoEnsemble`): it is not read from NOAA's files.
        variables: ForecastVariable.allCases.filter { $0 != .cloudCover }, memberCount: 31, maxHorizonHours: 384,
        license: DataLicense(name: "NOAA/NWS kamu malı",
                             attribution: "Veri: NOAA/NCEP GEFS. NOAA bu uygulamayı onaylamaz; değerler Pofuduk tarafından işlenmiştir.",
                             url: "https://www.weather.gov/disclaimer", reuseVerified: true),
        status: .available)

    public static let ecmwfEnsemble = ForecastModelDescriptor(
        id: .ecmwfEnsemble, name: "ECMWF IFS Ensemble", kind: .ensemble, source: "ECMWF Open Data",
        gridSpacingDegrees: 0.25, variables: [], memberCount: 50, maxHorizonHours: 360,
        license: DataLicense(name: "CC BY 4.0",
                             attribution: "© European Centre for Medium-Range Weather Forecasts (ECMWF), www.ecmwf.int, CC BY 4.0",
                             url: "https://www.ecmwf.int/en/forecasts/datasets/open-data", reuseVerified: true),
        status: .requiresServerProcessing)

    /// The global ICON ensemble (ICON-EPS), reached through Open-Meteo (`OpenMeteoComparisonModel.icon`).
    public static let icon = ForecastModelDescriptor(
        id: .icon, name: "ICON-EPS (global)", kind: .ensemble, source: "DWD Open Data",
        gridSpacingDegrees: 0.125, variables: [], memberCount: 40, maxHorizonHours: 180,
        license: DataLicense(name: "CC BY 4.0", attribution: "Source: Deutscher Wetterdienst",
                             url: "https://www.dwd.de/EN/service/legal_notice/legal_notice_node.html", reuseVerified: true),
        status: .requiresServerProcessing)

    /// Reached through Open-Meteo (`OpenMeteoGEM`). Licence and usage policy were summarised by a helper on
    /// 2026-12-02 (free, commercial use allowed, attribution, no endorsement): the owner still compares them with the
    /// licence page before release, so this stays "not verified".
    public static let gemEnsemble = ForecastModelDescriptor(
        id: .gemEnsemble, name: "GEM Ensemble (GEPS)", kind: .ensemble, source: "Environment and Climate Change Canada",
        gridSpacingDegrees: 0.25, variables: [], memberCount: 21, maxHorizonHours: 384,
        license: DataLicense(name: "ECCC Data Services End-use Licence",
                             attribution: "Data Source: Environment and Climate Change Canada",
                             url: "https://eccc-msc.github.io/open-data/en/licence/", reuseVerified: false),
        status: .requiresServerProcessing)

    public static let wetterzentrale = ForecastModelDescriptor(
        id: .wetterzentrale, name: "Wetterzentrale", kind: .referenceOnly, source: "wetterzentrale.de",
        gridSpacingDegrees: nil, variables: [], memberCount: nil, maxHorizonHours: nil,
        license: DataLicense(name: "CC BY-NC 4.0 (yazılı izin yok)", attribution: "www.wetterzentrale.de",
                             url: "https://www.wetterzentrale.de/de/contact.php", reuseVerified: false),
        status: .referenceOnly)
}
