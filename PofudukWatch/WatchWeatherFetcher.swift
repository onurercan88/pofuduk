import CoreLocation
import Foundation
import PofudukCore
import WeatherKit

/// The watch asks for the forecast itself: its own location (When In Use, ~1 km, one fix), then the same stack as the
/// iPhone (Apple Weather first, Open-Meteo as fallback and for the precipitation check), then the same short summary.
/// Rules copied from the iPhone: location is explained before the system asks, never asked in the background (the
/// last place is used), kept only as a ~1 km place; no demo data, nothing leaves the device except the forecast request.
@MainActor
final class WatchWeatherFetcher {
    enum Outcome {
        case glance(WatchGlance)
        case problem(WatchFetchProblem)
    }

    private enum PlaceOutcome {
        case place(Place)
        case problem(WatchFetchProblem)
    }

    private let location: CoreLocationProvider
    private let repository: WeatherRepository
    private let cache: WeatherCacheStore
    private let preferenceStore: LocationPreferenceStore
    private let resolver = LocationResolver()
    private var preference: LocationPreference
    private var attribution: WatchAppleAttribution?

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Weather")
        let cache = FileWeatherCacheStore(directory: caches)
        self.cache = cache
        self.location = CoreLocationProvider()
        self.repository = LiveWeatherRepository.make(http: URLSessionHTTPClient(), cache: cache, weatherAPI: nil)
        let store = UserDefaultsLocationPreferenceStore()
        self.preferenceStore = store
        self.preference = store.load()
    }

    /// - Parameters:
    ///   - askPermission: the user pressed "Konuma izin ver": the system's prompt may be shown now.
    ///   - background: no location request; the last place is refreshed (best effort, like the iPhone's background refresh).
    func fetch(askPermission: Bool, background: Bool, now: Date) async -> Outcome {
        let place: Place
        switch await resolvePlace(askPermission: askPermission, background: background, now: now) {
        case .place(let found): place = found
        case .problem(let problem): return .problem(problem)
        }
        do {
            let snapshot = try await repository.snapshot(for: place, forceRefresh: background)
            let usesApple = snapshot.source == .appleWeather || snapshot.crossCheckSource == .appleWeather
            let credit = usesApple ? await appleAttribution() : nil
            return .glance(WatchGlanceBuilder.make(snapshot: snapshot, now: Date(), attribution: credit))
        } catch {
            return .problem(.forecastUnavailable)
        }
    }

    /// "Verilerimi sil": the forecast cache and the last place are forgotten.
    func reset() async {
        await cache.removeAll()
        preferenceStore.clear()
        preference = LocationPreference()
        attribution = nil
    }

    // MARK: - Place

    private func resolvePlace(askPermission: Bool, background: Bool, now: Date) async -> PlaceOutcome {
        if background {
            guard let last = preference.lastPlace else { return .problem(.locationUnavailable) }
            return .place(last)
        }
        var resolution = await resolveNow(now: now)
        if case .needsPermissionExplanation = resolution {
            guard askPermission else { return .problem(.needsPermission) }
            _ = await location.requestWhenInUse()
            resolution = await resolveNow(now: now)
        }
        switch resolution {
        case .resolved(let place):
            // A last-known fallback must not refresh its own timestamp (it would never expire).
            if place.source != .lastKnown {
                preference.lastPlace = LocationPreference.coarsened(place)
                preference.lastPlaceAt = now
                preferenceStore.save(preference)
            }
            return .place(place)
        case .needsPermissionExplanation:
            return .problem(.needsPermission)
        case .needsUserChoice(let issue):
            return .problem(WatchFetchProblem(issue: issue))
        }
    }

    private func resolveNow(now: Date) async -> LocationResolution {
        let device = location
        return await resolver.resolve(preference: preference, permission: device.permission,
                                      gps: { try await device.currentPlace() }, ip: nil, now: now)
    }

    // MARK: - Apple Weather mark

    /// Mark + legal page, straight from WeatherKit (the watch has its own entitlement). Fetched once per launch.
    private func appleAttribution() async -> WatchAppleAttribution? {
        if let attribution { return attribution }
        guard let found = try? await WeatherService.shared.attribution else { return nil }
        let result = WatchAppleAttribution(serviceName: found.serviceName, markLightURL: found.combinedMarkLightURL,
                                           markDarkURL: found.combinedMarkDarkURL, legalPageURL: found.legalPageURL)
        attribution = result
        return result
    }
}
