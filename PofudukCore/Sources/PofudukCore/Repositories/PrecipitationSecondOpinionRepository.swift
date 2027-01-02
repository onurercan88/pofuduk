import Foundation

/// Adds precipitation a second forecast model sees but the primary one misses.
/// Rule: precipitation reported by either source wins; the second source never removes any, and
/// temperatures, wind and everything else stay from the primary forecast. Snow is the one difference of
/// type: where the second source says snow and the primary one has rain or drizzle, it is snow
/// (a thunderstorm stays a thunderstorm).
public enum PrecipitationMerger {
    /// Checked: the hours from the current one to the end of tomorrow, so that tomorrow's parts on the
    /// "Yarın" card and the day as a whole say the same. The hour that has just ended gets missed precipitation too, so
    /// that a "now" from the second source has its hour (`laterPrecipitationRelation`); it counts for nothing else.
    public static func merge(_ primary: WeatherSnapshot, with second: WeatherSnapshot, now: Date,
                             thresholds: WeatherThresholds = .default) -> WeatherSnapshot {
        let engine = WeatherSummaryEngine(thresholds: thresholds)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = primary.place.timeZone
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(24 * 3600)
        let checkedUntil = calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(48 * 3600)
        var result = primary
        var used = false

        let observation = CurrentConditionsObservation(condition: second.current.condition, observedAt: second.current.time)
        var current = CurrentConditionsReconciler.reconcile(primary.current, with: observation, now: now)
        if second.current.condition == .snow, current.condition != .thunderstorm, current.condition != .hail,
           abs(now.timeIntervalSince(second.current.time)) <= CurrentConditionsReconciler.maxObservationAge {
            current.condition = .snow
        }
        if current != primary.current {
            result.current = current
            used = true
        }

        var added: [Date: (mm: Double, probability: Int, condition: WeatherCondition)] = [:]
        for index in result.hourly.indices {
            var hour = result.hourly[index]
            let hasEnded = hour.time < hourStart
            guard hour.time >= hourStart.addingTimeInterval(-3600), hour.time < checkedUntil,
                  let other = second.hourly.first(where: { abs($0.time.timeIntervalSince(hour.time)) < 1 })
            else { continue }
            // Snow: the second source says so, or it is snowing now and this is the current hour.
            let snow = other.condition == .snow || (current.condition == .snow && hour.time == hourStart)
            func nameSnow() {
                guard snow, hour.condition != .snow, hour.condition != .thunderstorm, hour.condition != .hail,
                      hour.condition.isPrecipitation || engine.isWetCandidate(hour) else { return }
                hour.condition = .snow
                result.hourly[index] = hour
                used = true
            }
            guard !engine.isWetCandidate(hour), engine.isWetCandidate(other),
                  other.condition.isPrecipitation || (other.precipitationMm ?? 0) >= thresholds.minimumWetHourMm
            else {
                if !hasEnded { nameSnow() }
                continue
            }
            let extra = max(0, (other.precipitationMm ?? 0) - (hour.precipitationMm ?? 0))
            hour.precipitationProbability = max(hour.precipitationProbability ?? 0, engine.effectiveProbability(other))
            hour.precipitationMm = max(hour.precipitationMm ?? 0, other.precipitationMm ?? 0)
            if !hour.condition.isPrecipitation {
                hour.condition = other.condition.isPrecipitation ? other.condition
                    : ((other.precipitationMm ?? 0) < 0.5 ? .drizzle : .rain)
            }
            result.hourly[index] = hour
            if hasEnded { continue }
            used = true
            nameSnow()

            let day = calendar.startOfDay(for: hour.time)
            let entry = added[day] ?? (0, 0, hour.condition)
            let heavier = CurrentConditionsReconciler.severity(hour.condition) > CurrentConditionsReconciler.severity(entry.condition)
            added[day] = (entry.mm + extra, max(entry.probability, hour.precipitationProbability ?? 0),
                          heavier ? hour.condition : entry.condition)
        }

        for index in result.daily.indices {
            guard let extra = added[calendar.startOfDay(for: result.daily[index].date)] else { continue }
            result.daily[index].precipitationProbability = max(result.daily[index].precipitationProbability ?? 0, extra.probability)
            result.daily[index].precipitationSumMm = (result.daily[index].precipitationSumMm ?? 0) + extra.mm
            if !result.daily[index].condition.isPrecipitation { result.daily[index].condition = extra.condition }
        }

        // The same for the day as a whole, for the days the hourly check reaches (today and tomorrow).
        let checkedDays = [today, tomorrow]
        for index in result.daily.indices {
            let day = result.daily[index]
            guard day.condition.isPrecipitation, day.condition != .snow, day.condition != .thunderstorm,
                  day.condition != .hail,
                  checkedDays.contains(where: { calendar.isDate($0, inSameDayAs: day.date) }),
                  second.daily.contains(where: { calendar.isDate($0.date, inSameDayAs: day.date) && $0.condition == .snow })
            else { continue }
            result.daily[index].condition = .snow
            used = true
        }

        // Only credited (and attributed in the UI) when its data is actually shown.
        guard used else { return primary }
        result.crossCheckSource = second.source
        return result
    }
}

/// Checks an Apple Weather forecast against a second provider for missed precipitation.
/// Best effort: failures, timeouts, demo, stale and fallback forecasts leave the snapshot unchanged.
/// The second forecast is reused for `ttl` per ~1 km cell to limit calls. When a new one cannot be had, the last one counts
/// for up to `maxReuseAge`: rain that only it saw is not gone because it did not answer. In memory only, so not for the
/// widget extension, which makes a new repository for every fetch.
public struct PrecipitationSecondOpinionRepository: WeatherRepository {
    private let base: WeatherRepository
    private let second: WeatherProvider
    private let cache = SecondForecastCache()
    private let now: @Sendable () -> Date
    public var timeout: TimeInterval
    public var ttl: TimeInterval
    public var maxReuseAge: TimeInterval = 3 * 3600

    public init(base: WeatherRepository, second: WeatherProvider, timeout: TimeInterval = 5,
                ttl: TimeInterval = 15 * 60, now: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.second = second
        self.timeout = timeout
        self.ttl = ttl
        self.now = now
    }

    public func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
        let snapshot = try await base.snapshot(for: place, forceRefresh: forceRefresh)
        let date = now()
        guard snapshot.source == .appleWeather, !snapshot.isStale(at: date) else {
            // A newer forecast of the second source came in as the main one: its older answer must not bring rain back.
            if snapshot.source == second.source {
                await cache.forget(CachedWeatherRepository.key(for: place), before: snapshot.retrievedAt)
            }
            return snapshot
        }
        guard let other = await secondForecast(for: place, at: date) else { return snapshot }
        return PrecipitationMerger.merge(snapshot, with: other, now: date)
    }

    private func secondForecast(for place: Place, at date: Date) async -> WeatherSnapshot? {
        let key = CachedWeatherRepository.key(for: place)
        if let cached = await cache.value(for: key, at: date, maxAge: ttl) { return cached }
        // ~1 km is enough for a forecast and shares less location.
        var coarse = place
        coarse.coordinate.latitude = (place.coordinate.latitude * 100).rounded() / 100
        coarse.coordinate.longitude = (place.coordinate.longitude * 100).rounded() / 100
        let provider = second
        let request = coarse
        let timeout = self.timeout
        let fetched = await withTaskGroup(of: WeatherSnapshot?.self) { group -> WeatherSnapshot? in
            group.addTask { try? await provider.fetchSnapshot(for: request) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            if let first { return first }
            // The group waits for a request that does not react to being cancelled: its late answer counts, too.
            return await group.next() ?? nil
        }
        guard let fetched else { return await cache.value(for: key, at: date, maxAge: maxReuseAge) }
        await cache.store(fetched, for: key, at: date)
        return fetched
    }
}

private actor SecondForecastCache {
    private var entries: [String: (snapshot: WeatherSnapshot, storedAt: Date)] = [:]

    func value(for key: String, at date: Date, maxAge: TimeInterval) -> WeatherSnapshot? {
        guard let entry = entries[key], date.timeIntervalSince(entry.storedAt) < maxAge else { return nil }
        return entry.snapshot
    }

    func store(_ snapshot: WeatherSnapshot, for key: String, at date: Date) {
        entries[key] = (snapshot, date)
    }

    func forget(_ key: String, before date: Date) {
        if let entry = entries[key], entry.storedAt < date { entries[key] = nil }
    }
}
