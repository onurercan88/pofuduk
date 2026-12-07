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
    static let destinationKey = "pofuduk.trafficDestination"
    /// No place farther away than this (straight line) is shown.
    static let maximumKm = 75.0
    /// Opening the screen again within this time shows the drives again instead of asking Apple Maps once more.
    static let freshSeconds: TimeInterval = 120

    private(set) var rows: [Row] = []
    private(set) var isLoading = false
    private(set) var originName: String?
    /// The rounded start the drives are asked from, for the map.
    private(set) var origin: Coordinate?
    private(set) var note: String?
    /// The place the user chose to drive to (its names are kept on the device) and its drive.
    private(set) var chosen: TripDestination.Saved?
    private(set) var chosenRow: Row?
    /// The chosen district could not be found in Apple Maps again.
    private(set) var chosenIsMissing = false

    @ObservationIgnored var place: () -> Place? = { nil }
    @ObservationIgnored private let service = TrafficETAService()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var baselines: TrafficBaselines
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var loadedFor: Coordinate?
    /// The chosen place with its coordinate, held only while the app runs.
    @ObservationIgnored private var located: TripDestination?

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        self.baselines = defaults.data(forKey: Self.baselinesKey)
            .flatMap { try? JSONDecoder().decode(TrafficBaselines.self, from: $0) } ?? TrafficBaselines()
        self.chosen = defaults.data(forKey: Self.destinationKey)
            .flatMap { try? JSONDecoder().decode(TripDestination.Saved.self, from: $0) }
        // Apple's terms: its drive times are deleted when old, and the coordinate that test builds 45 and 46
        // stored with the chosen place is written over.
        if baselines.prune(now: now()) { saveBaselines() }
        if chosen != nil { saveChosen() }
    }

    /// Sets (or with nil removes) the place the user is driving to and asks for its drive.
    func choose(_ destination: TripDestination?) {
        chosen = destination?.saved
        located = destination
        chosenRow = nil
        chosenIsMissing = false
        if rows.isEmpty, destination != nil { note = nil }
        saveChosen()
        Task { await loadChosen() }
    }

    /// Offered for any precise place (not an IP-based guess): the user can choose where to go from anywhere.
    /// Nearby drives are listed only where there are places to list (for now around İstanbul).
    func isAvailable(for place: Place) -> Bool {
        place.source != .ipApproximate
    }

    /// Asks again unless the same place was loaded a moment ago.
    func loadIfNeeded() async {
        if let loadedAt, let loadedFor, loadedFor == place()?.coordinate, !rows.isEmpty || chosenRow?.entry != nil,
           now().timeIntervalSince(loadedAt) < Self.freshSeconds { return }
        await load()
    }

    func load() async {
        guard !isLoading else { return }
        guard let place = place() else {
            rows = []
            self.origin = nil
            chosenRow = nil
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
        self.origin = origin
        note = nil
        loadedFor = place.coordinate
        rows = destinations(for: place).map { Row(destination: $0) }
        if rows.isEmpty, chosen == nil { note = "Gideceğin yeri aşağıdan il ve ilçe seçerek ekle." }

        for index in rows.indices {
            if Task.isCancelled { return }
            let destination = rows[index].destination
            do {
                rows[index].entry = try await entry(for: destination, from: origin, night: night, now: start)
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
        await loadChosen()
        loadedAt = now()
    }

    /// The drive to the chosen place, if there is one.
    func loadChosen() async {
        guard let chosen, let place = place() else {
            chosenRow = nil
            return
        }
        chosenIsMissing = false
        let found = await locate(chosen)
        // Another place may have been chosen while Apple Maps was answering (here and below).
        guard self.chosen == chosen else { return }
        guard let destination = found else {
            chosenRow = nil
            chosenIsMissing = true
            return
        }
        located = destination
        let start = now()
        let origin = TrafficBaselines.snapped(place.coordinate)
        let night = TrafficTiming.nextNight(after: start, timeZone: place.timeZone)
        var row = Row(destination: destination.destination(from: origin))
        chosenRow = row
        do {
            row.entry = try await entry(for: row.destination, from: origin, night: night, now: start)
        } catch {
            row.errorText = Self.describe(error)
        }
        if self.chosen == chosen { chosenRow = row }
    }

    /// The saved place with its coordinate: from memory, from the app's own lists, or searched for again.
    private func locate(_ saved: TripDestination.Saved) async -> TripDestination? {
        if let located, located.saved == saved { return located }
        if let own = TripDestination.restore(saved) { return own }
        guard let district = saved.district else { return nil }
        let places = await PlaceSearch.search("\(district), \(saved.province)")
        return TripDestination.restore(saved, from: places)
    }

    /// The drive now, the night-time drive it is compared with and, for the far ones, the drive without tolls.
    private func entry(for destination: NearbyDestination, from origin: Coordinate, night: Date,
                       now: Date) async throws -> TrafficEntry {
        let fastest = try await service.estimate(from: origin, to: destination.coordinate, departure: nil)
        let baseline = await baselineSeconds(from: origin, to: destination, night: night, now: now)
        var tollFree: TrafficRouteTime?
        if destination.isFar {
            let estimate = try? await service.estimate(from: origin, to: destination.coordinate, departure: nil,
                                                       avoidingTolls: true)
            tollFree = estimate.map(Self.routeTime)
        }
        return TrafficEntry(destination: destination, fastest: Self.routeTime(fastest),
                            baselineSeconds: baseline, tollFree: tollFree)
    }

    /// "Verilerimi sil".
    func reset() {
        rows = []
        note = nil
        originName = nil
        origin = nil
        loadedAt = nil
        loadedFor = nil
        baselines = TrafficBaselines()
        defaults.removeObject(forKey: Self.baselinesKey)
        chosen = nil
        located = nil
        chosenRow = nil
        chosenIsMissing = false
        defaults.removeObject(forKey: Self.destinationKey)
    }

    private func saveChosen() {
        if let data = chosen.flatMap({ try? JSONEncoder().encode($0) }) {
            defaults.set(data, forKey: Self.destinationKey)
        } else {
            defaults.removeObject(forKey: Self.destinationKey)
        }
    }

    private func saveBaselines() {
        if let data = try? JSONEncoder().encode(baselines) { defaults.set(data, forKey: Self.baselinesKey) }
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
        saveBaselines()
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
