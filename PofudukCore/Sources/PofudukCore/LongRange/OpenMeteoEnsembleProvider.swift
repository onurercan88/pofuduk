import Foundation

/// The backup source behind the same interface as the published files: Open-Meteo's ensemble API with the GFS
/// members (see `OpenMeteoEnsemble`). `LongRangeForecastService` only uses it when it is given one, and only when
/// the published data is missing, can't be read, is old or does not cover the place.
public struct OpenMeteoEnsembleProvider: EnsembleForecastProvider {
    public var descriptor: ForecastModelDescriptor { .gfsEnsemble }

    private let http: HTTPClient
    private let apiBase: URL

    public init(http: HTTPClient, apiBase: URL = URL(string: "https://ensemble-api.open-meteo.com")!) {
        self.http = http
        self.apiBase = apiBase
    }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        let status = try await OpenMeteoStatus.current(http: http, apiBase: apiBase, model: OpenMeteoEnsemble.modelName)
        return RunSelection(run: status.run, lastHour: horizonHours < GEFS.maxHorizonHours
            ? nil : OpenMeteoEnsemble.lastHour(run: status.run, dataEnd: status.dataEnd))
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let days = OpenMeteoEnsemble.forecastDays(run: selection.run, horizonHours: selection.lastHour ?? horizonHours, now: now)
        let response = try await http.get(OpenMeteoEnsemble.url(for: coordinate, forecastDays: days, base: forecastURL))
        try OpenMeteoStatus.check(response)
        let forecast = try OpenMeteoEnsemble.forecast(from: response.data, run: selection.run, requested: coordinate,
                                                      horizonHours: horizonHours, lastHour: selection.lastHour, now: now)
        // The answer has no run time, so it is taken to belong to the run of the status file. If a newer run (or the
        // rest of this one) arrived between the two requests, the hours belong to that: better no data than data under
        // the wrong run.
        let after = try await latestRun(horizonHours: horizonHours, now: now)
        guard after.run == selection.run, after.lastHour == selection.lastHour else { throw LongRangeError.network }
        return forecast
    }

    private var forecastURL: URL { apiBase.appendingPathComponent("v1/ensemble") }
}

/// What Open-Meteo says about a model besides its numbers, shared by the sources built on its ensemble API.
enum OpenMeteoStatus {
    /// When the newest run of the model started, from the model's status file: the answer of a forecast request
    /// doesn't say. Runs start every six hours.
    static func currentRun(http: HTTPClient, apiBase: URL, model: String) async throws -> ForecastRun {
        try await current(http: http, apiBase: apiBase, model: model).run
    }

    /// That run, and the end of the time its data cover (that hour excluded; nil when the file doesn't say).
    static func current(http: HTTPClient, apiBase: URL, model: String) async throws -> (run: ForecastRun, dataEnd: Date?) {
        let url = apiBase.appendingPathComponent("data/\(model)/static/meta.json")
        let response = try await http.get(url)
        try check(response)
        guard let root = (try? JSONSerialization.jsonObject(with: response.data)) as? [String: Any],
              let seconds = OpenMeteoEnsemble.number(root["last_run_initialisation_time"]),
              seconds > 0, seconds.truncatingRemainder(dividingBy: Double(GEFS.stepHours) * 3600) == 0 else {
            throw LongRangeError.invalidData("unreadable status file")
        }
        return (ForecastRun(referenceTime: Date(timeIntervalSince1970: seconds)),
                OpenMeteoEnsemble.number(root["data_end_time"]).map { Date(timeIntervalSince1970: $0) })
    }

    static func check(_ response: HTTPResponse) throws {
        if response.statusCode == 429 { throw LongRangeError.rateLimited }
        guard response.statusCode == 200 else { throw LongRangeError.network }
    }
}
