import Foundation

/// Spec: IWeatherProvider. Adapter for one external forecast service.
public protocol WeatherProvider: Sendable {
    var source: WeatherDataSource { get }
    /// Maximum number of forecast days this provider/plan returns.
    var maxForecastDays: Int { get }
    func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot
}

/// Spec: IWeatherRepository. Combines providers, cache and fallback.
public protocol WeatherRepository: Sendable {
    func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot
}

extension WeatherRepository {
    /// For opening the app: whoever reads the time on the widget and opens the app expects a newer forecast on both, so one
    /// from the cache that `isWorthRenewing` is replaced if possible. Questions, matches and journeys keep using the cache.
    /// `patience`: seconds after which the one from the cache has to do, for a screen that is still empty.
    public func renewedSnapshot(for place: Place, forceRefresh: Bool = false, at now: Date,
                                patience: TimeInterval? = nil) async throws -> WeatherSnapshot {
        let found = try await snapshot(for: place, forceRefresh: forceRefresh)
        // A stale one means that the providers were asked just now, without success.
        guard !forceRefresh, !found.isStale(at: now), found.isWorthRenewing(at: now) else { return found }
        guard let patience else { return (try? await snapshot(for: place, forceRefresh: true)) ?? found }
        // Not a task group: it would wait for the request, which does not react to being cancelled. An answer that comes too
        // late is in the cache for the next time.
        let (answers, answer) = AsyncStream.makeStream(of: WeatherSnapshot?.self)
        Task { answer.yield(try? await snapshot(for: place, forceRefresh: true)) }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(patience * 1_000_000_000))
            answer.yield(nil)
        }
        for await newer in answers { return newer ?? found }
        return found
    }
}

/// Spec: ILocationProvider.
public protocol LocationProvider: Sendable {
    func currentPlace() async throws -> Place
}

/// Spec: IMGMWarningProvider. Only authorized official sources may implement this.
public protocol MGMWarningProvider: Sendable {
    func warnings() async -> WarningAvailability
}

/// Spec: IWeatherAlertRepository.
public protocol WeatherAlertRepository: Sendable {
    func warnings(for place: Place, at date: Date) async -> WarningAvailability
}

public enum WeatherError: Error, Equatable, Sendable {
    case network
    case invalidResponse
    case rateLimited
    case missingAPIKey
    case outOfForecastRange
    case noData
}
