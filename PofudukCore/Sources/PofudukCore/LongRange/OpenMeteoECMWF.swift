import Foundation

/// The second model of the long-range report: the ECMWF IFS ensemble (0.25°, control + 50 members, about 15 days)
/// through Open-Meteo's ensemble API (https://open-meteo.com/en/docs/ensemble-api), CC BY 4.0, free for
/// non-commercial use. It gives the report its snow and a second opinion on temperature and rain.
///
/// Why snow from here: the GEFS answer of the same API has no snow worth using (see `OpenMeteoEnsemble`). The IFS
/// snowfall follows the temperature: in a real answer of 2026-12-02 (7 days; Erzurum and Istanbul) 95 to 98 % of the
/// precipitation colder than 0 °C was snow, 87 % at 0 to 2 °C in Istanbul and almost none from +4 °C. That is one week
/// at two places, compared with nothing observed; the report says where its snow comes from.
///
/// The members of this model are not the members of the main report, so nothing is mixed per member: this source
/// becomes a forecast of its own (daily highs and lows, precipitation, the share of it that is snow, snow depth),
/// analysed with the same engine. The report takes over only its daily snow statistics and compares its highs, lows
/// and rain with those of the main model (`ModelComparisonEngine`).
public enum OpenMeteoECMWF {
    /// The API's name of the ECMWF IFS ensemble at 0.25°.
    public static let modelName = "ecmwf_ifs025"
    /// Control (0) + 50 perturbed members.
    public static let members = Array(0...50)
    public static let gridSpacing = 0.25
    /// The newest runs reach 360 hours; later hours come back empty.
    public static let maxHorizonHours = 360
    /// CC BY 4.0: the creator, the licence and that the values were changed.
    public static let attribution = "İkinci model: © ECMWF (www.ecmwf.int) IFS topluluk tahmini, CC BY 4.0; Open-Meteo.com üzerinden. ECMWF bu uygulamayı onaylamaz; değerler Pofuduk tarafından işlenmiştir."

    /// Variable → unit the answer must declare. The snowfall is snow, not water: 7 cm of snow are 10 mm of water.
    static let units: [(name: String, unit: String)] = [
        ("precipitation", "mm"), ("snowfall", "cm"), ("snow_depth", "m"), ("temperature_2m", "°C"),
    ]
    static let millimetresOfWaterPerCentimetreOfSnow = 10.0 / 7.0

    static func url(for coordinate: Coordinate, forecastDays: Int,
                    base: URL = URL(string: "https://ensemble-api.open-meteo.com/v1/ensemble")!) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
            URLQueryItem(name: "hourly", value: units.map(\.name).joined(separator: ",")),
            URLQueryItem(name: "models", value: modelName),
            URLQueryItem(name: "forecast_days", value: String(min(16, max(1, forecastDays)))),
        ]
        return components.url!
    }

    public static func gridPoint(for coordinate: Coordinate) -> Coordinate {
        Coordinate(latitude: (coordinate.latitude / gridSpacing).rounded() * gridSpacing,
                   longitude: (coordinate.longitude / gridSpacing).rounded() * gridSpacing)
    }

    /// - Parameter run: the model run the hours belong to (the answer doesn't say).
    public static func forecast(from data: Data, run: ForecastRun, requested: Coordinate, horizonHours: Int,
                                now: Date) throws -> EnsembleForecast {
        typealias Open = OpenMeteoEnsemble
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hourly = root["hourly"] as? [String: Any], let times = hourly["time"] as? [String],
              let latitude = Open.number(root["latitude"]), let longitude = Open.number(root["longitude"]) else {
            throw LongRangeError.invalidData("unreadable ensemble answer")
        }
        guard Open.number(root["utc_offset_seconds"]) == 0 else { throw LongRangeError.invalidData("times are not UTC") }
        let declared = root["hourly_units"] as? [String: Any] ?? [:]
        for (name, unit) in units where (declared[name] as? String) != unit {
            throw LongRangeError.invalidData("unit of \(name): \(String(describing: declared[name]))")
        }
        let index = try Open.hourIndex(times)

        var table: [String: [Int: [Double?]]] = [:]
        for (name, _) in units {
            for member in members {
                let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
                if let raw = hourly[key] as? [Any], raw.count == times.count {
                    table[name, default: [:]][member] = raw.map { Open.number($0) }
                }
            }
        }
        guard !(table["precipitation"] ?? [:]).isEmpty, !(table["snowfall"] ?? [:]).isEmpty,
              !(table["temperature_2m"] ?? [:]).isEmpty else {
            throw LongRangeError.invalidData("no snow or temperature in the answer")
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
            var rains: [Int: Double] = [:], shares: [Int: Double] = [:], depths: [Int: Double] = [:]
            var highs: [Int: Double] = [:], lows: [Int: Double] = [:]
            for member in members {
                // The extremes of the window, like the main model's: seven hours, to include the start.
                if let temperatures = window("temperature_2m", member, end: end, count: GEFS.stepHours + 1) {
                    highs[member] = temperatures.max()!
                    lows[member] = temperatures.min()!
                }
                // Snow counts only with the precipitation and the snowfall of every hour of the window.
                guard let rain = window("precipitation", member, end: end), let snow = window("snowfall", member, end: end) else {
                    continue
                }
                let water = Open.amount(rain.reduce(0, +))
                let snowWater = Open.amount(snow.reduce(0, +)) * millimetresOfWaterPerCentimetreOfSnow
                rains[member] = water
                // The snow of the window can't be more than what fell; the model's own rounding may say so.
                shares[member] = water > 0 ? min(1, max(0, snowWater / water)) : 0
                if let depth = at("snow_depth", member, end) { depths[member] = depth < 0 && depth > -0.01 ? 0 : depth }
            }
            let steps: [(ForecastVariable, [Int: Double])] = [
                (.precipitation, rains), (.snowFraction, shares), (.snowDepth, depths),
                (.temperature2mMax, highs), (.temperature2mMin, lows),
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
            model: .ecmwfEnsemble, selection: RunSelection(run: run), requested: requested,
            gridPoint: Coordinate(latitude: latitude, longitude: longitude), gridSpacingDegrees: gridSpacing,
            expectedMembers: members.count, horizonHours: hours.last ?? horizonHours, series: result, retrievedAt: now,
            modelElevation: Open.number(root["elevation"]))
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// The snow source behind the same interface as the others. Used next to the main forecast, never instead of it.
public struct OpenMeteoECMWFProvider: EnsembleForecastProvider {
    public var descriptor: ForecastModelDescriptor { .ecmwfEnsemble }

    private let http: HTTPClient
    private let apiBase: URL

    public init(http: HTTPClient, apiBase: URL = URL(string: "https://ensemble-api.open-meteo.com")!) {
        self.http = http
        self.apiBase = apiBase
    }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { OpenMeteoECMWF.gridPoint(for: coordinate) }

    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        RunSelection(run: try await currentRun())
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let horizon = min(horizonHours, OpenMeteoECMWF.maxHorizonHours)
        let days = OpenMeteoEnsemble.forecastDays(run: selection.run, horizonHours: horizon, now: now)
        let response = try await http.get(OpenMeteoECMWF.url(for: coordinate, forecastDays: days,
                                                             base: apiBase.appendingPathComponent("v1/ensemble")))
        try OpenMeteoStatus.check(response)
        let forecast = try OpenMeteoECMWF.forecast(from: response.data, run: selection.run, requested: coordinate,
                                                  horizonHours: horizon, now: now)
        // As for the main source: the answer has no run time, so a run that changed meanwhile is not trusted.
        guard try await currentRun() == selection.run else { throw LongRangeError.network }
        return forecast
    }

    private func currentRun() async throws -> ForecastRun {
        try await OpenMeteoStatus.currentRun(http: http, apiBase: apiBase, model: OpenMeteoECMWF.modelName)
    }
}
