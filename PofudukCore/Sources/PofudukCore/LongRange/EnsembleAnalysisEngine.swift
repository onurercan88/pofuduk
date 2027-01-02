import Foundation

public struct EnsembleAnalysisSettings: Equatable, Sendable {
    /// A member is "wet" when its total reaches this amount.
    public var wetThresholdMm = 0.1
    public var significantThresholdMm = 1.0
    /// Fewer valid members than this → no statistics at all.
    public var minimumMembers = 10
    /// Fewer valid members than this → no percentiles.
    public var minimumMembersForPercentiles = 20
    /// Scenarios "diverge" at this standard deviation of the daily maximum (°C) …
    public var divergentTemperatureStdDev = 3.0
    /// … or when the chance of precipitation falls in this range (%).
    public var divergentProbability: ClosedRange<Int> = 30...70
    public var staleRunAge: TimeInterval = 18 * 3600
    /// A member has snow on a day from this much snowfall, as water (mm): the precipitation of each window times
    /// the model's share of snow in it. About two millimetres of snow.
    public var snowThresholdMm = 0.2
    /// The members' mean wind of a day counts as having a direction from this speed (m/s); below it the wind
    /// blows from all sides in turn.
    public var steadyWindMetresPerSecond = 1.0

    public init() {}
}

public struct EnsembleStatistics: Codable, Equatable, Sendable {
    public var count: Int
    public var mean: Double
    public var median: Double
    /// Population standard deviation of the members ("spread"). Not an accuracy figure.
    public var standardDeviation: Double
    public var minimum: Double
    public var maximum: Double
    public var p10: Double?
    public var p25: Double?
    public var p50: Double?
    public var p75: Double?
    public var p90: Double?

    public init?(_ values: [Double], settings: EnsembleAnalysisSettings = .init()) {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty, sorted.count >= settings.minimumMembers else { return nil }
        count = sorted.count
        let average = sorted.reduce(0, +) / Double(sorted.count)
        mean = average
        standardDeviation = (sorted.reduce(0) { $0 + ($1 - average) * ($1 - average) } / Double(sorted.count)).squareRoot()
        minimum = sorted[0]
        maximum = sorted[sorted.count - 1]
        median = Self.percentile(sorted, 0.5)
        if sorted.count >= settings.minimumMembersForPercentiles {
            p10 = Self.percentile(sorted, 0.10)
            p25 = Self.percentile(sorted, 0.25)
            p50 = median
            p75 = Self.percentile(sorted, 0.75)
            p90 = Self.percentile(sorted, 0.90)
        }
    }

    /// Linear interpolation between the two closest ranks.
    static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
        let position = fraction * Double(sorted.count - 1)
        let low = Int(position.rounded(.down)), high = Int(position.rounded(.up))
        return sorted[low] + (sorted[high] - sorted[low]) * (position - Double(low))
    }
}

public struct EnsemblePrecipitation: Codable, Equatable, Sendable {
    /// Amount in mm across members.
    public var amount: EnsembleStatistics
    /// Share (%) of valid members reaching the wet threshold. Counted per member, never derived from the mean.
    public var wetProbability: Int
    public var significantProbability: Int
    public var wetMembers: Int
    public var validMembers: Int { amount.count }

    public init?(totals: [Double], settings: EnsembleAnalysisSettings = .init()) {
        let valid = totals.filter(\.isFinite)
        guard let amount = EnsembleStatistics(valid, settings: settings) else { return nil }
        self.amount = amount
        // A hair of tolerance: packed values such as 0.09999999 mean 0.1 mm.
        func count(reaching threshold: Double) -> Int { valid.filter { $0 >= threshold - 1e-6 }.count }
        wetMembers = count(reaching: settings.wetThresholdMm)
        wetProbability = Int((Double(wetMembers) / Double(valid.count) * 100).rounded())
        significantProbability = Int((Double(count(reaching: settings.significantThresholdMm)) / Double(valid.count) * 100).rounded())
    }
}

/// Snow of one day: what falls and what lies on the ground at the end of the day. Nothing of this is an amount
/// of snow measured on a street: the model's grid is about 50 km wide.
public struct EnsembleSnow: Codable, Equatable, Sendable {
    /// Snowfall as water (mm) across members: each window's precipitation times the model's share of snow.
    public var fall: EnsembleStatistics
    /// Share (%) of valid members whose snowfall reaches the threshold. Counted per member.
    public var probability: Int
    public var snowyMembers: Int
    public var validMembers: Int { fall.count }
    /// Snow depth on the ground at the last time of the day (m), if the model gave it for this place.
    public var depth: EnsembleStatistics?
    /// Median precipitation (mm) of the model the snow comes from, for the same day. Snow is compared with this and
    /// not with the report's precipitation, which may come from another model.
    public var precipitationMedian: Double?

    public init?(falls: [Double], depths: [Double], precipitationMedian: Double? = nil,
                 settings: EnsembleAnalysisSettings = .init()) {
        let valid = falls.filter(\.isFinite)
        guard let fall = EnsembleStatistics(valid, settings: settings) else { return nil }
        self.fall = fall
        self.precipitationMedian = precipitationMedian
        // A hair of tolerance, as for rain.
        snowyMembers = valid.filter { $0 >= settings.snowThresholdMm - 1e-6 }.count
        probability = Int((Double(snowyMembers) / Double(valid.count) * 100).rounded())
        depth = EnsembleStatistics(depths, settings: settings)
    }
}

/// A second model next to the model of the rest of the report: it gave the snow of the days (when the main model has
/// none) and the other opinion the two are compared by (`ModelComparison`).
public struct EnsembleSecondModel: Codable, Equatable, Sendable {
    public var model: ForecastModelID
    /// Members that gave data.
    public var members: Int
    public var gridSpacingDegrees: Double
    public var run: ForecastRun
    public var attribution: String
    /// The snow of the report's days comes from this model, not from the main one.
    public var providesSnow: Bool

    public init(model: ForecastModelID, members: Int, gridSpacingDegrees: Double, run: ForecastRun, attribution: String,
                providesSnow: Bool) {
        self.model = model
        self.members = members
        self.gridSpacingDegrees = gridSpacingDegrees
        self.run = run
        self.attribution = attribution
        self.providesSnow = providesSnow
    }
}

public struct EnsembleWindow: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var precipitation: EnsemblePrecipitation?
}

/// Statistics of one local day. A day holds the 6-hour windows that start on it
/// (in Istanbul 03:00 → 03:00 next day).
public struct EnsembleDay: Codable, Equatable, Sendable {
    /// Start of the day in the place's time zone.
    public var date: Date
    /// 1 = the day the report was made.
    public var dayNumber: Int
    public var windowCount: Int
    /// Some of the windows that start on the day are missing: today's earlier hours or those after the end of the run.
    /// A whole day has four; the days the clocks change have three to five.
    public var isPartial: Bool
    /// Daily highest / lowest 2 m temperature per member (°C).
    public var maximumTemperature: EnsembleStatistics?
    public var minimumTemperature: EnsembleStatistics?
    /// Daily mean 850 hPa temperature per member (°C): the air mass, not what is felt.
    public var temperature850: EnsembleStatistics?
    public var precipitation: EnsemblePrecipitation?
    public var windows: [EnsembleWindow]
    /// Members without complete data for this day.
    public var missingMembers: [Int]
    public var scenariosDiverge: Bool
    /// Each member's daily highest 2 m temperature (°C), for the member lines.
    public var maximumByMember: [Int: Double] = [:]
    /// Each member's daily highest 10 m wind speed (m/s) of the 6-hourly values: gusts and peaks between them
    /// are not seen. nil when the model gave no wind.
    public var windSpeed: EnsembleStatistics?
    /// Where the wind comes from (degrees, 0 = north, 90 = east), when the members' mean wind is steady.
    public var windFromDegrees: Double?
    /// Daily mean 2 m relative humidity per member (%).
    public var humidity: EnsembleStatistics?
    /// Daily mean sea level pressure per member (hPa).
    public var pressure: EnsembleStatistics?
    public var snow: EnsembleSnow?
    /// Mean cloud cover of the daytime (06 to 18 local time) per member (%). nil when the source gave none for all of it.
    public var cloudCover: EnsembleStatistics? = nil
}

public enum ForecastPeriod: String, Codable, Sendable, CaseIterable {
    case detailed, midRange, longRange

    public var dayNumbers: ClosedRange<Int> {
        switch self {
        case .detailed: return 1...3
        case .midRange: return 4...7
        case .longRange: return 8...16
        }
    }

    public var title: String {
        switch self {
        case .detailed: return "1–3. gün: ayrıntılı görünüm"
        case .midRange: return "4–7. gün: eğilim"
        case .longRange: return "Uzun Vadeli Hava Eğilimi (8–16. gün)"
        }
    }
}

/// Structured result of the analysis; every text is generated from this.
public struct EnsembleReport: Codable, Equatable, Sendable {
    public var model: ForecastModelID
    public var run: ForecastRun
    public var newerIncomplete: [RunCompleteness]
    public var generatedAt: Date
    public var timeZoneIdentifier: String
    public var requested: Coordinate
    public var gridPoint: Coordinate
    public var gridSpacingDegrees: Double
    public var expectedMembers: Int
    public var availableMembers: Int
    /// Members with no data at all, and members with gaps.
    public var missingMembers: [Int]
    public var incompleteMembers: [Int]
    public var failedRequests: Int
    public var isStale: Bool
    public var isCachedFallback: Bool
    public var days: [EnsembleDay]
    public var attribution: String
    /// Set when the 2 m temperatures were moved to the place's height.
    public var elevationCorrection: ElevationCorrection?
    /// nil = the files we publish; otherwise the backup source the numbers came from.
    public var provenance: ForecastProvenance?
    /// Set when a second model was used: for the snow of the days and/or for the comparison.
    public var secondModel: EnsembleSecondModel?
    /// How far the second model agrees with the main one; nil without a second model or with too few common days.
    public var comparison: ModelComparison?
    /// Further models that were only compared with the main one (no snow): the ones that had data and enough days in
    /// common, each with its comparison in `otherComparisons` (same order).
    public var otherModels: [EnsembleSecondModel] = []
    public var otherComparisons: [ModelComparison] = []

    /// Every comparison of the report: the second model's first, then the others'.
    public var allComparisons: [ModelComparison] { (comparison.map { [$0] } ?? []) + otherComparisons }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? TimeZone(secondsFromGMT: 0)! }

    public func days(in period: ForecastPeriod) -> [EnsembleDay] {
        days.filter { period.dayNumbers.contains($0.dayNumber) }
    }

    /// The day containing `date`, or `outOfForecastRange`: nothing is extrapolated.
    public func day(containing date: Date) throws -> EnsembleDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let day = days.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) else {
            throw LongRangeError.outOfForecastRange
        }
        return day
    }
}

public struct EnsembleAnalysisEngine: Sendable {
    public var settings: EnsembleAnalysisSettings
    public init(settings: EnsembleAnalysisSettings = .init()) { self.settings = settings }

    /// - Parameter placeElevation: the requested place's height; without it temperatures stay at model height.
    public func analyze(_ forecast: EnsembleForecast, timeZone: TimeZone, now: Date,
                        placeElevation: PlaceElevation? = nil) -> EnsembleReport {
        let correction = ElevationCorrection(modelElevation: forecast.modelElevation, place: placeElevation)
        let forecast = correction?.applied(to: forecast) ?? forecast
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        let members = Array(0..<forecast.expectedMembers)

        // Windowed values belong to the day their window starts; instantaneous ones to their own day.
        // What has already ended isn't a forecast any more, so today then counts as a partial day.
        var byDay: [ForecastVariable: [Date: [EnsembleStep]]] = [:]
        for (variable, steps) in forecast.series {
            byDay[variable] = Dictionary(grouping: steps.filter { $0.validTime > now }) {
                calendar.startOfDay(for: $0.windowStart ?? $0.validTime)
            }
        }
        func steps(_ variable: ForecastVariable, _ day: Date) -> [EnsembleStep] {
            (byDay[variable]?[day] ?? []).sorted { $0.validTime < $1.validTime }
        }
        /// How many windows start on a local day: between its midnight and the next one.
        func windowsStarting(on day: Date) -> Int {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return 24 / GEFS.stepHours }
            let step = Double(GEFS.stepHours) * 3600
            func windowsBefore(_ time: Date) -> Int {
                Int((time.timeIntervalSince(forecast.run.referenceTime) / step).rounded(.up))
            }
            return windowsBefore(calendar.startOfDay(for: next)) - windowsBefore(day)
        }
        /// One number per member, only for members that have every step of the day.
        func perMember(_ steps: [EnsembleStep], _ combine: ([Double]) -> Double) -> [Int: Double] {
            guard !steps.isEmpty else { return [:] }
            var result: [Int: Double] = [:]
            for member in members {
                let values = steps.compactMap { $0.values[member] }
                if values.count == steps.count { result[member] = combine(values) }
            }
            return result
        }

        /// Snowfall per member: only members with the precipitation and the snow share of every window.
        func snowfall(_ rain: [EnsembleStep], _ share: [EnsembleStep]) -> [Int: Double] {
            guard !rain.isEmpty, rain.count == share.count else { return [:] }
            var result: [Int: Double] = [:]
            for member in members {
                var total = 0.0
                var complete = true
                for (amount, fraction) in zip(rain, share) {
                    guard amount.validTime == fraction.validTime, let mm = amount.values[member],
                          let part = fraction.values[member] else { complete = false; break }
                    total += mm * part
                }
                if complete { result[member] = total }
            }
            return result
        }
        /// Wind speed (m/s) from the two components, where a member has both.
        func windSpeeds(_ date: Date) -> [EnsembleStep] {
            let east = steps(.windU10m, date), north = steps(.windV10m, date)
            guard !east.isEmpty, east.count == north.count else { return [] }
            return zip(east, north).map { u, v in
                var speeds: [Int: Double] = [:]
                for (member, eastward) in u.values {
                    if let northward = v.values[member] { speeds[member] = (eastward * eastward + northward * northward).squareRoot() }
                }
                return EnsembleStep(validTime: u.validTime, windowStart: nil, values: speeds)
            }
        }
        /// Direction the mean wind of all members and times of the day comes from; nil when it is nearly calm.
        func windFrom(_ date: Date) -> Double? {
            var eastward = 0.0, northward = 0.0, count = 0
            for (u, v) in zip(steps(.windU10m, date), steps(.windV10m, date)) {
                for (member, east) in u.values {
                    if let north = v.values[member] { eastward += east; northward += north; count += 1 }
                }
            }
            guard count > 0 else { return nil }
            eastward /= Double(count)
            northward /= Double(count)
            guard (eastward * eastward + northward * northward).squareRoot() >= settings.steadyWindMetresPerSecond else { return nil }
            // Meteorological convention: the direction the wind blows from.
            let degrees = atan2(-eastward, -northward) * 180 / .pi
            return (degrees + 360).truncatingRemainder(dividingBy: 360)
        }

        /// Cloud cover of the daytime per member, each window weighted by the time it shares with it: in Istanbul 03 to 09
        /// half, 09 to 15 whole, 15 to 21 half. Only members with every window, and only when these fill the daytime.
        func daytimeClouds(_ date: Date) -> [Int: Double] {
            guard let daytime = calendar.daytime(of: date) else { return [:] }
            let shares = (forecast.series[.cloudCover] ?? []).compactMap { step -> (values: [Int: Double], seconds: Double)? in
                guard step.validTime > now, let start = step.windowStart else { return nil }
                let seconds = min(step.validTime, daytime.end).timeIntervalSince(max(start, daytime.start))
                return seconds > 0 ? (step.values, seconds) : nil
            }
            guard !shares.isEmpty, shares.reduce(0, { $0 + $1.seconds }) >= daytime.duration else { return [:] }
            var result: [Int: Double] = [:]
            for member in members {
                let parts = shares.compactMap { share in share.values[member].map { $0 * share.seconds } }
                if parts.count == shares.count { result[member] = parts.reduce(0, +) / daytime.duration }
            }
            return result
        }

        let days: [EnsembleDay] = (byDay[.precipitation]?.keys.sorted() ?? []).compactMap { date in
            guard date >= today, let offset = calendar.dateComponents([.day], from: today, to: date).day,
                  offset < ForecastPeriod.longRange.dayNumbers.upperBound else { return nil }
            let rain = steps(.precipitation, date)
            let totals = perMember(rain) { $0.reduce(0, +) }
            let highs = perMember(steps(.temperature2mMax, date)) { $0.max()! }
            let lows = perMember(steps(.temperature2mMin, date)) { $0.min()! }
            let upper = perMember(steps(.temperature850hPa, date)) { $0.reduce(0, +) / Double($0.count) }

            let precipitation = EnsemblePrecipitation(totals: Array(totals.values), settings: settings)
            let maximum = EnsembleStatistics(Array(highs.values), settings: settings)
            let fall = snowfall(rain, steps(.snowFraction, date))
            let depths = steps(.snowDepth, date).last?.values.values.map { $0 } ?? []
            let gustiest = perMember(windSpeeds(date)) { $0.max()! }
            let humidityMeans = perMember(steps(.relativeHumidity2m, date)) { $0.reduce(0, +) / Double($0.count) }
            let pressureMeans = perMember(steps(.seaLevelPressure, date)) { $0.reduce(0, +) / Double($0.count) }
            let diverges = (maximum.map { $0.standardDeviation >= settings.divergentTemperatureStdDev } ?? false)
                || (precipitation.map { settings.divergentProbability.contains($0.wetProbability) } ?? false)

            return EnsembleDay(
                date: date, dayNumber: offset + 1, windowCount: rain.count, isPartial: rain.count < windowsStarting(on: date),
                maximumTemperature: maximum,
                minimumTemperature: EnsembleStatistics(Array(lows.values), settings: settings),
                temperature850: EnsembleStatistics(Array(upper.values), settings: settings),
                precipitation: precipitation,
                windows: rain.map {
                    EnsembleWindow(start: $0.windowStart ?? $0.validTime, end: $0.validTime,
                                   precipitation: EnsemblePrecipitation(totals: Array($0.values.values), settings: settings))
                },
                // Late in the day no 850 hPa instant may be left; that is not a member's gap.
                missingMembers: members.filter {
                    totals[$0] == nil || highs[$0] == nil || lows[$0] == nil
                        || (upper[$0] == nil && !steps(.temperature850hPa, date).isEmpty)
                },
                scenariosDiverge: diverges, maximumByMember: highs,
                windSpeed: EnsembleStatistics(Array(gustiest.values), settings: settings),
                windFromDegrees: windFrom(date),
                humidity: EnsembleStatistics(Array(humidityMeans.values), settings: settings),
                pressure: EnsembleStatistics(Array(pressureMeans.values), settings: settings),
                snow: EnsembleSnow(falls: Array(fall.values), depths: depths,
                                   precipitationMedian: precipitation?.amount.median, settings: settings),
                cloudCover: EnsembleStatistics(Array(daytimeClouds(date).values), settings: settings))
        }

        // Gaps are judged on the variables every report needs. The newer ones may be missing altogether (files
        // published before them) or at some places only (snow depth over the sea): that is no member's gap. Nor is what
        // was over when the report was made: an answer fetched the day after its run doesn't go back to its start.
        let allSteps = forecast.series.filter { !$0.key.isOptional }.values.flatMap { $0 }
        let missing = members.filter { member in !allSteps.contains { $0.values[member] != nil } }
        let incomplete = members.filter { member in
            !missing.contains(member) && allSteps.contains { $0.validTime > now && $0.values[member] == nil }
        }
        return EnsembleReport(
            model: forecast.model, run: forecast.run, newerIncomplete: forecast.selection.newerIncomplete,
            generatedAt: now, timeZoneIdentifier: timeZone.identifier, requested: forecast.requested,
            gridPoint: forecast.gridPoint, gridSpacingDegrees: forecast.gridSpacingDegrees,
            expectedMembers: forecast.expectedMembers, availableMembers: members.count - missing.count,
            missingMembers: missing, incompleteMembers: incomplete, failedRequests: forecast.failedRequests,
            isStale: now.timeIntervalSince(forecast.run.referenceTime) > settings.staleRunAge,
            isCachedFallback: forecast.isCachedFallback, days: days,
            attribution: forecast.provenance == .openMeteo
                ? OpenMeteoEnsemble.attribution
                : DefaultForecastModelRegistry().descriptor(forecast.model)?.license.attribution ?? "",
            elevationCorrection: correction, provenance: forecast.provenance)
    }
}
