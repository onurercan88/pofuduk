import Foundation

public struct ConfidenceSettings: Equatable, Sendable {
    /// Mean spread (standard deviation, °C) of the daily maximum below which scenarios "agree" …
    public var agreeingSpread = 1.5
    /// … and from which they differ strongly.
    public var divergingSpread = EnsembleAnalysisSettings().divergentTemperatureStdDev
    /// A day is split on rain when the ≥1 mm share (%) falls in this range.
    public var splitProbability = EnsembleAnalysisSettings().divergentProbability
    /// With fewer members than this share of the expected ones, agreement is rated one step lower.
    public var minimumMemberShare = 0.8
    public var minimumMembers = EnsembleAnalysisSettings().minimumMembers

    public init() {}
}

/// How much the scenarios agree. Deliberately not a percentage: it isn't a measured accuracy.
public enum ForecastAgreement: Int, Codable, Sendable, Comparable {
    case high, partial, low, insufficient

    public static func < (a: ForecastAgreement, b: ForecastAgreement) -> Bool { a.rawValue < b.rawValue }
}

public struct PeriodConfidence: Codable, Equatable, Sendable {
    public var period: ForecastPeriod
    public var agreement: ForecastAgreement
    public var temperatureSpread: Double?
    public var splitRainDays: Int
    public var ratedDays: Int
}

public enum ConfidenceCaveat: Codable, Equatable, Sendable {
    case staleData
    /// A newer fetch failed; the last successful copy is shown.
    case cachedData
    /// Members that are missing or have gaps.
    case incompleteMembers(Int)
    /// A newer run is partly published and was passed over.
    case newerRunIncomplete
    /// The numbers come from the backup source, not from the files we publish.
    case backupSource
}

public struct ForecastConfidence: Codable, Equatable, Sendable {
    public var periods: [PeriodConfidence]
    public var caveats: [ConfidenceCaveat]
    /// Agreement between different models: stays `insufficient` while there is only one.
    public var modelAgreement: ForecastAgreement

    public func agreement(_ period: ForecastPeriod) -> ForecastAgreement? {
        periods.first { $0.period == period }?.agreement
    }
}

public struct ForecastConfidenceEngine: Sendable {
    public var settings: ConfidenceSettings
    public init(settings: ConfidenceSettings = .init()) { self.settings = settings }

    public func assess(_ report: EnsembleReport) -> ForecastConfidence {
        var caveats: [ConfidenceCaveat] = []
        if report.isStale { caveats.append(.staleData) }
        if report.isCachedFallback { caveats.append(.cachedData) }
        if report.provenance == .openMeteo { caveats.append(.backupSource) }
        let gaps = report.missingMembers.count + report.incompleteMembers.count
        if gaps > 0 { caveats.append(.incompleteMembers(gaps)) }
        if report.newerIncomplete.contains(where: { $0.availableFiles > 0 }) { caveats.append(.newerRunIncomplete) }

        let oldData = report.isStale || report.isCachedFallback
        let fewMembers = Double(report.availableMembers) < Double(report.expectedMembers) * settings.minimumMemberShare

        let periods = ForecastPeriod.allCases.compactMap { period -> PeriodConfidence? in
            let days = report.days(in: period).filter { !$0.isPartial || $0.dayNumber == 1 }
            guard !days.isEmpty else { return nil }
            let rated = days.filter { $0.maximumTemperature != nil && $0.precipitation != nil }
            let spreads = rated.compactMap { $0.maximumTemperature?.standardDeviation }
            let spread = spreads.isEmpty ? nil : spreads.reduce(0, +) / Double(spreads.count)
            let split = rated.filter { settings.splitProbability.contains($0.precipitation!.significantProbability) }.count

            var agreement: ForecastAgreement = .insufficient
            if let spread, report.availableMembers >= settings.minimumMembers {
                let temperature: ForecastAgreement = spread < settings.agreeingSpread ? .high
                    : (spread < settings.divergingSpread ? .partial : .low)
                let share = Double(split) / Double(rated.count)
                let rain: ForecastAgreement = share <= 1.0 / 3 ? .high : (share <= 2.0 / 3 ? .partial : .low)
                agreement = max(temperature, rain)
                // Far ahead, close scenarios are still not a firm forecast.
                if period == .longRange { agreement = max(agreement, .partial) }
                if oldData || fewMembers { agreement = min(.low, lower(agreement)) }
            }
            return PeriodConfidence(period: period, agreement: agreement, temperatureSpread: spread,
                                    splitRainDays: split, ratedDays: rated.count)
        }
        return ForecastConfidence(periods: periods, caveats: caveats, modelAgreement: .insufficient)
    }

    private func lower(_ agreement: ForecastAgreement) -> ForecastAgreement {
        ForecastAgreement(rawValue: agreement.rawValue + 1) ?? .insufficient
    }
}
