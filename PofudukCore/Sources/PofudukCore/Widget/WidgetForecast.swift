import Foundation

/// The one forecast the home screen widget shows from: everything on it is worked out from this value and the clock.
/// Demo data never becomes one (only `sample`, which is never stored).
public struct WidgetForecast: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    /// Older than this → Pofuduk sleeps. Longer than the 6 hours of `CachedWeatherRepository`, which judge an old
    /// reading: the widget shows the forecast made for this very hour, with the day and time it is from.
    public static let maxAge: TimeInterval = 12 * 3600

    public let schemaVersion: Int
    public let snapshot: WeatherSnapshot

    private init(unchecked snapshot: WeatherSnapshot) {
        schemaVersion = Self.currentSchemaVersion
        self.snapshot = snapshot
    }

    /// Keeps what the widget can show within `maxAge`, and the place only to ~1 km. nil for demo data and without hours.
    public init?(_ snapshot: WeatherSnapshot) {
        guard snapshot.source != .demo else { return nil }
        let from = snapshot.retrievedAt.addingTimeInterval(-3600)
        let to = snapshot.retrievedAt.addingTimeInterval(40 * 3600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = snapshot.place.timeZone
        let today = calendar.startOfDay(for: snapshot.retrievedAt)

        var kept = snapshot
        kept.place = LocationPreference.coarsened(snapshot.place)
        kept.hourly = snapshot.hourly.filter { $0.time >= from && $0.time < to }
        kept.daily = Array(snapshot.daily.filter { $0.date >= today }.prefix(3))
        guard !kept.hourly.isEmpty else { return nil }
        self.init(unchecked: kept)
    }

    /// From here on there is nothing to show: too old, or no stored hour left.
    public var expiredFrom: Date {
        let tooOld = snapshot.retrievedAt.addingTimeInterval(Self.maxAge)
        guard let last = snapshot.hourly.last else { return snapshot.retrievedAt }
        return min(tooOld, last.time.addingTimeInterval(3600))
    }

    // MARK: - Sample

    /// Labelled sample for the widget gallery and for pictures. Show it only at `sampleMoment`; never store it.
    public static func sample(now: Date) -> WidgetForecast {
        WidgetForecast(unchecked: MockWeatherData.snapshot(.rainyAfternoon, now: sampleMoment(now: now)))
    }

    /// 11.00 today in Istanbul.
    public static func sampleMoment(now: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        return calendar.date(bySettingHour: 11, minute: 0, second: 0, of: now) ?? now
    }

    // MARK: - Storage

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// nil for corrupt data and for the format of another app version.
    public static func decode(_ data: Data) -> WidgetForecast? {
        guard let forecast = try? JSONDecoder().decode(WidgetForecast.self, from: data),
              forecast.schemaVersion == currentSchemaVersion else { return nil }
        return forecast
    }

    /// Another place always replaces; the same place only with a newer forecast: an offline copy from the cache lacks
    /// the rain that `PrecipitationSecondOpinionRepository` added. The same forecast replaces when it has that second
    /// opinion and the stored one has none. The same place = the same ~1 km square, whatever its name and source (without
    /// a connection the district can be missing). A stored one from the future (the clock was set back) shows nothing and
    /// must not block the real one.
    public static func shouldReplace(stored: WidgetForecast?, new: WidgetForecast, now: Date = Date()) -> Bool {
        guard let stored, stored.snapshot.place.coordinate == new.snapshot.place.coordinate else { return true }
        if new.snapshot.retrievedAt > stored.snapshot.retrievedAt || stored.isFromFuture(at: now) { return true }
        return new.snapshot.retrievedAt == stored.snapshot.retrievedAt
            && new.snapshot.crossCheckSource != nil && stored.snapshot.crossCheckSource == nil
    }

    /// What to store when the app shows `new`; nil = nothing changes. Where the stored weather stays, it still takes over
    /// how the app names the place now (name, district, "Son bilinen konum").
    public static func toStore(stored: WidgetForecast?, new: WidgetForecast, now: Date = Date()) -> WidgetForecast? {
        guard let stored, !shouldReplace(stored: stored, new: new, now: now) else { return new }
        guard stored.snapshot.place != new.snapshot.place else { return nil }
        var kept = stored.snapshot
        kept.place = new.snapshot.place
        return WidgetForecast(unchecked: kept)
    }

    /// For a fetch the widget made by itself for `asked`: it may come back after the app stored another place, or after
    /// "Verilerimi sil", and must undo neither.
    public static func ownFetchMayReplace(asked: Place, stored: WidgetForecast?, new: WidgetForecast,
                                          now: Date = Date()) -> Bool {
        guard let stored, stored.snapshot.place == LocationPreference.coarsened(asked) else { return false }
        return shouldReplace(stored: stored, new: new, now: now)
    }

    /// More than 10 minutes ahead of the clock: the clock was set back. A few minutes are ordinary drift.
    func isFromFuture(at now: Date) -> Bool { now.timeIntervalSince(snapshot.retrievedAt) < -600 }
}

/// When the widget asks for a new forecast.
public enum WidgetRefresh {
    /// "About every 2 hours": a little less, because Android's hourly worker drifts.
    public static let interval: TimeInterval = 110 * 60
    /// After a failed fetch.
    public static let retryInterval: TimeInterval = 30 * 60
    /// Never sooner than this, whatever the stored forecast says.
    public static let minimumGap: TimeInterval = 15 * 60

    public static func isDue(stored: WidgetForecast?, place: Place, now: Date) -> Bool {
        guard let stored,
              stored.snapshot.place.coordinate == LocationPreference.coarsened(place).coordinate else { return true }
        let age = now.timeIntervalSince(stored.snapshot.retrievedAt)
        return age >= interval || age < 0
    }

    /// When the iPhone should ask the widget for a new timeline; nil = not before the app stores a forecast.
    public static func nextReload(stored: WidgetForecast?, now: Date, fetchFailed: Bool) -> Date? {
        guard let stored else { return nil }
        if fetchFailed { return now.addingTimeInterval(retryInterval) }
        return max(stored.snapshot.retrievedAt.addingTimeInterval(interval), now.addingTimeInterval(minimumGap))
    }
}
