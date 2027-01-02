import Foundation

/// Reopening a report must not download thousands of files again: one entry per grid cell, parameters,
/// horizon and run. Only the (cheap) run check goes to the network when the run hasn't changed.
public actor CachedEnsembleForecastRepository: ForecastRepository {
    private let provider: EnsembleForecastProvider
    private let directory: URL?
    /// What a copy holds, as part of its name: a copy made before this last changed is not read any more.
    private static let contents = "t2m-tmax-tmin-t850-apcp-rh-wind-msl-snow-cloud"
    private var memory: [String: EnsembleForecast] = [:]
    private var inFlight: [String: Task<EnsembleForecast, Error>] = [:]

    /// - Parameter directory: where JSON copies survive restarts; nil keeps them in memory only.
    public init(provider: EnsembleForecastProvider, directory: URL? = nil) {
        self.provider = provider
        self.directory = directory
    }

    public func ensembleForecast(for coordinate: Coordinate, horizonHours: Int, now: Date) async throws -> EnsembleForecast {
        let cell = provider.gridPoint(for: coordinate)
        let position = String(format: "%.2f_%.2f", cell.latitude, cell.longitude)
        let prefix = "\(provider.descriptor.id.rawValue)_\(Self.contents)_\(position)_\(horizonHours)_"
        do {
            let selection = try await provider.latestRun(horizonHours: horizonHours, now: now)
            // A run that has grown since (`RunSelection.lastHour`) is another entry: the first copy ends too early.
            let key = prefix + selection.run.identifier + (selection.lastHour.map { "-\($0)" } ?? "")
            if var cached = load(key) {
                cached.requested = coordinate
                cached.selection = selection
                return cached
            }
            let task = inFlight[key] ?? Task { [provider] in
                try await provider.forecast(for: coordinate, selection: selection, horizonHours: horizonHours, now: now)
            }
            inFlight[key] = task
            defer { inFlight[key] = nil }
            var forecast = try await task.value
            forecast.requested = coordinate
            // A download with gaps isn't kept, so the next request tries again.
            if forecast.failedRequests == 0 { store(forecast, key: key, replacing: prefix) }
            return forecast
        } catch let error as LongRangeError where error == .network || error == .rateLimited {
            return try fallback(prefix, for: coordinate, or: error)
        } catch is WeatherError {
            return try fallback(prefix, for: coordinate, or: .network)
        }
    }

    /// "Delete my data": forgets every stored forecast.
    public func removeAll() {
        memory = [:]
        for file in files(provider.descriptor.id.rawValue + "_") { try? FileManager.default.removeItem(at: file) }
    }

    /// Last successful data, flagged; the report also shows its run time and age.
    private func fallback(_ prefix: String, for coordinate: Coordinate, or error: LongRangeError) throws -> EnsembleForecast {
        guard var cached = newest(prefix) else { throw error }
        cached.requested = coordinate
        cached.isCachedFallback = true
        // What was true about newer runs when this copy was made may not be true now.
        cached.selection.newerIncomplete = []
        return cached
    }

    private func load(_ key: String) -> EnsembleForecast? {
        if let hit = memory[key] { return hit }
        guard let file = directory?.appendingPathComponent(key + ".json"), let data = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(EnsembleForecast.self, from: data) else { return nil }
        memory[key] = value
        return value
    }

    private func newest(_ prefix: String) -> EnsembleForecast? {
        var keys = Set(memory.keys.filter { $0.hasPrefix(prefix) })
        for file in files(prefix) { keys.insert(file.deletingPathExtension().lastPathComponent) }
        // Keys end in the run identifier (yyyymmddhh), at most followed by its last hour, so they sort by run.
        return keys.sorted(by: >).lazy.compactMap { self.load($0) }.first
    }

    private func store(_ forecast: EnsembleForecast, key: String, replacing prefix: String) {
        for old in memory.keys where old.hasPrefix(prefix) { memory[old] = nil }
        memory[key] = forecast
        guard let directory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The older copies of this place, and those of any place from before `contents` last changed.
        let model = provider.descriptor.id.rawValue + "_"
        for file in files(model) where file.lastPathComponent.hasPrefix(prefix)
            || !file.lastPathComponent.hasPrefix(model + Self.contents + "_") {
            try? FileManager.default.removeItem(at: file)
        }
        if let data = try? JSONEncoder().encode(forecast) {
            try? data.write(to: directory.appendingPathComponent(key + ".json"), options: .atomic)
        }
    }

    private func files(_ prefix: String) -> [URL] {
        guard let directory,
              let all = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return all.filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "json" }
    }
}
