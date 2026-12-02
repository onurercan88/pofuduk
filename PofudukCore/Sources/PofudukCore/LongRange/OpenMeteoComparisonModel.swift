import Foundation

/// A model that only takes part in the comparison of the long-range report: temperature and precipitation of an
/// ensemble through Open-Meteo's ensemble API (https://open-meteo.com/en/docs/ensemble-api). It has no part in the
/// report's own numbers and brings no snow.
///
/// Like the ECMWF model, its members are not the members of the main report, so nothing is mixed per member: it
/// becomes a forecast of its own, analysed with the same engine, and the report compares its daily highs, lows and
/// rain with the main model's (`ModelComparisonEngine`).
///
/// Checked against real answers of 2026-12-02 (Istanbul): both models give the control under the plain variable name
/// and the others as `name_member01…`, hourly and gap-free to the end of the model, units °C and mm, no negative
/// precipitation. Each has a status file `data/<name>/static/meta.json` with the run (every 12 hours).
public struct OpenMeteoComparisonModel: Sendable {
    public let id: ForecastModelID
    /// The API's name of the model (the name of its data folder, too).
    public let modelName: String
    /// Control (0) + the perturbed members.
    public let memberCount: Int
    public let gridSpacing: Double
    public let maxHorizonHours: Int
    /// Longest answer that is asked for, in days: more than 14 days count as several calls.
    public let maxForecastDays: Int
    /// What the credit of the data owner asks for, and that the values were changed.
    public let attribution: String

    public var members: [Int] { Array(0..<memberCount) }
    public var descriptor: ForecastModelDescriptor {
        DefaultForecastModelRegistry().descriptor(id) ?? .gemEnsemble
    }

    /// The GEM global ensemble of the Canadian Meteorological Centre: 21 members, 0.25°, 16 days. Its 3-hourly steps
    /// are interpolated to hours by Open-Meteo, so its daily extremes may be a little milder than those of models
    /// with hourly values. ECCC's licence asks for "Data Source: Environment and Climate Change Canada" and forbids
    /// implying the provider's endorsement.
    public static let gem = OpenMeteoComparisonModel(
        id: .gemEnsemble, modelName: "cmc_gem_geps", memberCount: 21, gridSpacing: 0.25, maxHorizonHours: 384,
        maxForecastDays: 16,
        attribution: "Data Source: Environment and Climate Change Canada (GEM topluluk tahmini), Open-Meteo.com üzerinden. Kurum bu uygulamayı onaylamaz; değerler Pofuduk tarafından işlenmiştir.")

    /// The global ICON ensemble (ICON-EPS) of the Deutscher Wetterdienst on its own grid: 40 members, about 13 km,
    /// 7.5 days, hourly values. The seamless model and the regridded one of the API have no status file of their own
    /// (the run couldn't be checked) and the seamless one is a blend with other ICON models: only this one is used.
    /// DWD's CC BY 4.0 asks for "Source: Deutscher Wetterdienst" and, for processed data, "Based on data from
    /// Deutscher Wetterdienst".
    public static let icon = OpenMeteoComparisonModel(
        id: .icon, modelName: "dwd_icon_global_eps_native", memberCount: 40, gridSpacing: 0.125, maxHorizonHours: 180,
        maxForecastDays: 8,
        attribution: "Source: Deutscher Wetterdienst (ICON-EPS topluluk tahmini), Open-Meteo.com üzerinden. Based on data from Deutscher Wetterdienst; değerler Pofuduk tarafından işlenmiştir. Kurum bu uygulamayı onaylamaz.")

    public static let all: [OpenMeteoComparisonModel] = [.gem, .icon]

    /// The model with this identifier, for the credit of a report's model.
    public static func model(for id: ForecastModelID) -> OpenMeteoComparisonModel? { all.first { $0.id == id } }

    /// Variable → unit the answer must declare.
    static let units: [(name: String, unit: String)] = [("precipitation", "mm"), ("temperature_2m", "°C")]

    func url(for coordinate: Coordinate, forecastDays: Int,
             base: URL = URL(string: "https://ensemble-api.open-meteo.com/v1/ensemble")!) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
            URLQueryItem(name: "hourly", value: Self.units.map(\.name).joined(separator: ",")),
            URLQueryItem(name: "models", value: modelName),
            URLQueryItem(name: "forecast_days", value: String(min(maxForecastDays, max(1, forecastDays)))),
        ]
        return components.url!
    }

    /// Places that share the cell of this grid share the forecast.
    public func gridPoint(for coordinate: Coordinate) -> Coordinate {
        Coordinate(latitude: (coordinate.latitude / gridSpacing).rounded() * gridSpacing,
                   longitude: (coordinate.longitude / gridSpacing).rounded() * gridSpacing)
    }

    /// - Parameter run: the model run the hours belong to (the answer doesn't say).
    public func forecast(from data: Data, run: ForecastRun, requested: Coordinate, horizonHours: Int,
                         now: Date) throws -> EnsembleForecast {
        typealias Open = OpenMeteoEnsemble
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hourly = root["hourly"] as? [String: Any], let times = hourly["time"] as? [String],
              let latitude = Open.number(root["latitude"]), let longitude = Open.number(root["longitude"]) else {
            throw LongRangeError.invalidData("unreadable ensemble answer")
        }
        guard Open.number(root["utc_offset_seconds"]) == 0 else { throw LongRangeError.invalidData("times are not UTC") }
        let declared = root["hourly_units"] as? [String: Any] ?? [:]
        for (name, unit) in Self.units where (declared[name] as? String) != unit {
            throw LongRangeError.invalidData("unit of \(name): \(String(describing: declared[name]))")
        }
        let index = try Open.hourIndex(times)

        var table: [String: [Int: [Double?]]] = [:]
        for (name, _) in Self.units {
            for member in members {
                let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
                if let raw = hourly[key] as? [Any], raw.count == times.count {
                    table[name, default: [:]][member] = raw.map { Open.number($0) }
                }
            }
        }
        guard !(table["precipitation"] ?? [:]).isEmpty, !(table["temperature_2m"] ?? [:]).isEmpty else {
            throw LongRangeError.invalidData("no precipitation or temperature in the answer")
        }

        func at(_ name: String, _ member: Int, _ time: Date) -> Double? {
            guard let i = index[time], let values = table[name]?[member] else { return nil }
            return values[i]
        }
        /// The values of the last `count` hours up to and including `end` (6: the hours of a window; 7 adds the
        /// start, for the extremes), or nil if any is missing.
        func window(_ name: String, _ member: Int, end: Date, count: Int = GEFS.stepHours) -> [Double]? {
            let values = (0..<count).map { at(name, member, end.addingTimeInterval(-Double($0) * 3600)) }
            return values.contains { $0 == nil } ? nil : values.compactMap { $0 }
        }

        let hours = Array(stride(from: GEFS.stepHours, through: min(horizonHours, maxHorizonHours), by: GEFS.stepHours))
        var result: [ForecastVariable: [EnsembleStep]] = [:]
        for variable in ForecastVariable.allCases { result[variable] = [] }
        for hour in hours {
            let end = run.referenceTime.addingTimeInterval(Double(hour) * 3600)
            let start = end.addingTimeInterval(-Double(GEFS.stepHours) * 3600)
            var rains: [Int: Double] = [:], highs: [Int: Double] = [:], lows: [Int: Double] = [:]
            for member in members {
                // The extremes of the window, like the main model's: seven hours, to include the start.
                if let temperatures = window("temperature_2m", member, end: end, count: GEFS.stepHours + 1) {
                    highs[member] = temperatures.max()!
                    lows[member] = temperatures.min()!
                }
                if let rain = window("precipitation", member, end: end) { rains[member] = Open.amount(rain.reduce(0, +)) }
            }
            let steps: [(ForecastVariable, [Int: Double])] = [
                (.precipitation, rains), (.temperature2mMax, highs), (.temperature2mMin, lows),
            ]
            for (variable, values) in steps {
                for (member, value) in values where !variable.plausibleRange.contains(value) {
                    throw LongRangeError.invalidData("\(variable.rawValue) of member \(member) out of range: \(value)")
                }
                result[variable]!.append(EnsembleStep(validTime: end, windowStart: variable.isWindowed ? start : nil, values: values))
            }
        }
        guard (result[.precipitation] ?? []).contains(where: { !$0.values.isEmpty }) else {
            throw LongRangeError.invalidData("the answer has no hours of this run")
        }
        var forecast = EnsembleForecast(
            model: id, selection: RunSelection(run: run), requested: requested,
            gridPoint: Coordinate(latitude: latitude, longitude: longitude), gridSpacingDegrees: gridSpacing,
            expectedMembers: members.count, horizonHours: hours.last ?? horizonHours, series: result, retrievedAt: now,
            modelElevation: Open.number(root["elevation"]))
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// A comparison model behind the same interface as the others. Used next to the main forecast, never instead of it.
public struct OpenMeteoComparisonProvider: EnsembleForecastProvider {
    public let model: OpenMeteoComparisonModel
    public var descriptor: ForecastModelDescriptor { model.descriptor }

    private let http: HTTPClient
    private let apiBase: URL

    public init(model: OpenMeteoComparisonModel, http: HTTPClient,
                apiBase: URL = URL(string: "https://ensemble-api.open-meteo.com")!) {
        self.model = model
        self.http = http
        self.apiBase = apiBase
    }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { model.gridPoint(for: coordinate) }

    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        RunSelection(run: try await currentRun())
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let horizon = min(horizonHours, model.maxHorizonHours)
        let days = OpenMeteoEnsemble.forecastDays(run: selection.run, horizonHours: horizon, now: now)
        let response = try await http.get(model.url(for: coordinate, forecastDays: days,
                                                    base: apiBase.appendingPathComponent("v1/ensemble")))
        try OpenMeteoStatus.check(response)
        let forecast = try model.forecast(from: response.data, run: selection.run, requested: coordinate,
                                          horizonHours: horizon, now: now)
        // As for the other sources: the answer has no run time, so a run that changed meanwhile is not trusted.
        guard try await currentRun() == selection.run else { throw LongRangeError.network }
        return forecast
    }

    private func currentRun() async throws -> ForecastRun {
        try await OpenMeteoStatus.currentRun(http: http, apiBase: apiBase, model: model.modelName)
    }
}
