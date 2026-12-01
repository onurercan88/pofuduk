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
    /// Fewer than four windows: today's earlier hours or the end of the run are missing.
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
            let diverges = (maximum.map { $0.standardDeviation >= settings.divergentTemperatureStdDev } ?? false)
                || (precipitation.map { settings.divergentProbability.contains($0.wetProbability) } ?? false)

            return EnsembleDay(
                date: date, dayNumber: offset + 1, windowCount: rain.count, isPartial: rain.count < 24 / GEFS.stepHours,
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
                scenariosDiverge: diverges, maximumByMember: highs)
        }

        let allSteps = forecast.series.values.flatMap { $0 }
        let missing = members.filter { member in !allSteps.contains { $0.values[member] != nil } }
        let incomplete = members.filter { member in
            !missing.contains(member) && allSteps.contains { $0.values[member] == nil }
        }
        return EnsembleReport(
            model: forecast.model, run: forecast.run, newerIncomplete: forecast.selection.newerIncomplete,
            generatedAt: now, timeZoneIdentifier: timeZone.identifier, requested: forecast.requested,
            gridPoint: forecast.gridPoint, gridSpacingDegrees: forecast.gridSpacingDegrees,
            expectedMembers: forecast.expectedMembers, availableMembers: members.count - missing.count,
            missingMembers: missing, incompleteMembers: incomplete, failedRequests: forecast.failedRequests,
            isStale: now.timeIntervalSince(forecast.run.referenceTime) > settings.staleRunAge,
            isCachedFallback: forecast.isCachedFallback, days: days,
            attribution: DefaultForecastModelRegistry().descriptor(forecast.model)?.license.attribution ?? "",
            elevationCorrection: correction)
    }
}
