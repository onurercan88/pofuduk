import Foundation
import PofudukCore

/// The widget's own fetch for the place of the stored forecast: the same stack as the app (Apple Weather, otherwise
/// Open-Meteo). It never asks for the location.
actor WidgetFetcher {
    static let shared = WidgetFetcher()

    private var running: (place: Place, task: Task<Bool, Never>)?

    /// false when there is no newer forecast. The small and the medium widget each ask: the second one joins the first.
    func refresh(_ place: Place) async -> Bool {
        if let running, running.place == place { return await running.task.value }
        // Asked right after the other size was served.
        guard WidgetRefresh.isDue(stored: SharedForecast.read(), place: place, now: Date()) else { return true }
        let task = Task { await Self.fetch(place) }
        running = (place, task)
        let succeeded = await task.value
        if running?.task == task { running = nil }
        return succeeded
    }

    private static func fetch(_ place: Place) async -> Bool {
        // Little time in an extension: one short attempt.
        let repository = LiveWeatherRepository.make(http: URLSessionHTTPClient(timeout: 8, retry: false),
                                                    cache: InMemoryWeatherCacheStore(), weatherAPI: nil)
        guard let snapshot = try? await repository.snapshot(for: place, forceRefresh: true),
              let new = WidgetForecast(snapshot) else { return false }
        // Read again: the app may have stored another place meanwhile, or "Verilerimi sil" emptied it.
        if WidgetForecast.ownFetchMayReplace(asked: place, stored: SharedForecast.read(), new: new) {
            SharedForecast.write(new)
        }
        return true
    }
}
