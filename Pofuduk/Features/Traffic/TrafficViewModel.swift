import Foundation
import MapKit
import Observation
import PofudukCore

/// "Yol Durumu": drive times from the current place to a few nearby and farther districts, from Apple Maps.
/// Each drive is asked now (the fastest route), the night-time drive comes from a cache (it changes little from
/// day to day) and gives the "normalden … uzun" comment, and the far drives are also asked without toll roads.
@MainActor
@Observable
final class TrafficViewModel {
    struct Row: Identifiable {
        let destination: NearbyDestination
        var entry: TrafficEntry?
        var errorText: String?

        var id: String { destination.id }
    }

    static let baselinesKey = "pofuduk.trafficBaselines"
    /// No place farther away than this (straight line) is shown.
    static let maximumKm = 75.0
    /// Opening the screen again within this time shows the drives again instead of asking Apple Maps once more.
    static let freshSeconds: TimeInterval = 120

    private(set) var rows: [Row] = []
    private(set) var isLoading = false
    private(set) var originName: String?
    private(set) var note: String?

    @ObservationIgnored var place: () -> Place? = { nil }
    @ObservationIgnored private let service = TrafficETAService()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var baselines: TrafficBaselines
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var loadedFor: Coordinate?

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        self.baselines = defaults.data(forKey: Self.baselinesKey)
            .flatMap { try? JSONDecoder().decode(TrafficBaselines.self, from: $0) } ?? TrafficBaselines()
    }

    /// The screen is offered only where there is something to show: a precise place (not an IP-based guess)
    /// with districts around it (for now İstanbul's).
    func isAvailable(for place: Place) -> Bool {
        place.source != .ipApproximate && !destinations(for: place).isEmpty
    }

    /// Asks again unless the same place was loaded a moment ago.
    func loadIfNeeded() async {
        if let loadedAt, let loadedFor, loadedFor == place()?.coordinate, !rows.isEmpty,
           now().timeIntervalSince(loadedAt) < Self.freshSeconds { return }
        await load()
    }

    func load() async {
        guard !isLoading else { return }
        guard let place = place() else {
            rows = []
            note = "Önce ana ekranda bir konum bul."
            return
        }
        isLoading = true
        defer { isLoading = false }
        let start = now()
        // Drives are asked from the start rounded to about 500 m: the baselines fit them and the exact position stays here.
        let origin = TrafficBaselines.snapped(place.coordinate)
        let night = TrafficTiming.nextNight(after: start, timeZone: place.timeZone)
        originName = place.displayName
        note = nil
        loadedFor = place.coordinate
        rows = destinations(for: place).map { Row(destination: $0) }
        if rows.isEmpty { note = "Bu konumun çevresinde gösterilecek yer bulunamadı." }

        for index in rows.indices {
            if Task.isCancelled { return }
            let destination = rows[index].destination
            do {
                let fastest = try await service.estimate(from: origin, to: destination.coordinate, departure: nil)
                let baseline = await baselineSeconds(from: origin, to: destination, night: night, now: start)
                var tollFree: TrafficRouteTime?
                if destination.isFar {
                    let estimate = try? await service.estimate(from: origin, to: destination.coordinate, departure: nil,
                                                               avoidingTolls: true)
                    tollFree = estimate.map(Self.routeTime)
                }
                rows[index].entry = TrafficEntry(destination: destination, fastest: Self.routeTime(fastest),
                                                 baselineSeconds: baseline, tollFree: tollFree)
            } catch {
                if Task.isCancelled { return }
                rows[index].errorText = Self.describe(error)
                if (error as? MKError)?.code == .loadingThrottled {
                    note = "Apple Haritalar istekleri sınırladı; birkaç dakika sonra tekrar dene."
                    break
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        loadedAt = now()
    }

    /// "Verilerimi sil".
    func reset() {
        rows = []
        note = nil
        originName = nil
        loadedAt = nil
        loadedFor = nil
        baselines = TrafficBaselines()
        defaults.removeObject(forKey: Self.baselinesKey)
    }

    private func destinations(for place: Place) -> [NearbyDestination] {
        // The GPS point can be several km from the district's centre, so the own district is left out by name.
        let ownNames = [place.district, place.name, place.province].compactMap { $0 }
        return NearbyDestinations.pick(from: place.coordinate, excluding: ownNames, maximumKm: Self.maximumKm)
    }

    /// The night-time drive from the cache, or asked once and kept. Nil when it cannot be asked (no comment then).
    private func baselineSeconds(from origin: Coordinate, to destination: NearbyDestination, night: Date,
                                 now: Date) async -> Double? {
        let key = TrafficBaselines.key(origin: origin, destinationID: destination.id)
        if let cached = baselines.seconds(for: key, now: now) { return cached }
        guard let estimate = try? await service.estimate(from: origin, to: destination.coordinate, departure: night)
        else { return nil }
        baselines.store(estimate.seconds, for: key, now: now)
        if let data = try? JSONEncoder().encode(baselines) { defaults.set(data, forKey: Self.baselinesKey) }
        return estimate.seconds
    }

    private static func routeTime(_ estimate: TrafficETAService.Estimate) -> TrafficRouteTime {
        TrafficRouteTime(seconds: estimate.seconds, distanceKm: estimate.distanceMeters / 1000)
    }

    private static func describe(_ error: Error) -> String {
        if let mapError = error as? MKError {
            switch mapError.code {
            case .loadingThrottled: return "Apple Haritalar isteği sınırladı"
            case .directionsNotFound: return "Bu yer için rota bulunamadı"
            case .serverFailure: return "Apple Haritalar şu an yanıt vermedi"
            default: break
            }
        }
        return "Süre alınamadı"
    }
}
