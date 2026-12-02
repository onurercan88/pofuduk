import Foundation

/// One day as two models see it. Temperatures are the medians of the members' daily highest and lowest 2 m
/// temperature (°C); rain is the share (%) of members with 1 mm or more. A value is nil where a model has none.
public struct ModelComparisonDay: Codable, Equatable, Sendable {
    public var dayNumber: Int
    public var date: Date
    public var mainHigh: Double?
    public var secondHigh: Double?
    public var mainLow: Double?
    public var secondLow: Double?
    public var mainRainChance: Int?
    public var secondRainChance: Int?

    /// Second model minus main model (°C).
    public var highDifference: Double? { pair(mainHigh, secondHigh).map { $1 - $0 } }
    public var lowDifference: Double? { pair(mainLow, secondLow).map { $1 - $0 } }

    private func pair(_ first: Double?, _ second: Double?) -> (Double, Double)? {
        guard let first, let second else { return nil }
        return (first, second)
    }
}

public struct ModelComparison: Codable, Equatable, Sendable {
    public var main: ForecastModelID
    public var second: ForecastModelID
    /// Whole days both models cover with the same windows, in order.
    public var days: [ModelComparisonDay]
}

public enum ModelAgreement: String, Codable, Equatable, Sendable { case agree, differ, disagree }

public struct ModelComparisonSettings: Equatable, Sendable {
    /// Highs this close (°C, the mean over a period) count as the same forecast …
    public var agreeingDifference = 2.0
    /// … this far apart, as a different one; in between the models differ a little.
    public var differingDifference = 4.0
    /// A model sees rain as likely from this chance (%), as unlikely below the next one: as in the interpretation.
    public var likelyRain = WeatherThresholds.default.likelyPrecipitationProbability
    public var unlikelyRain = WeatherThresholds.default.possiblePrecipitationProbability
    /// Fewer common days than this are no comparison.
    public var minimumDays = 3

    public init() {}
}

/// Compares the reports of two models of the same place and time. It says nothing about which one is right.
public struct ModelComparisonEngine: Sendable {
    public var settings: ModelComparisonSettings
    public init(settings: ModelComparisonSettings = .init()) { self.settings = settings }

    /// The days both reports have as whole days with the same windows: a day one model only half covers would make
    /// the two look different for no reason. nil when fewer than `minimumDays` are left or the models are the same.
    public func compare(main: EnsembleReport, second: EnsembleReport) -> ModelComparison? {
        guard main.model != second.model else { return nil }
        let others = Dictionary(second.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        var days: [ModelComparisonDay] = []
        for day in main.days where !day.isPartial {
            guard let other = others[day.date], !other.isPartial, other.windowCount == day.windowCount else { continue }
            let entry = ModelComparisonDay(
                dayNumber: day.dayNumber, date: day.date,
                mainHigh: day.maximumTemperature?.median, secondHigh: other.maximumTemperature?.median,
                mainLow: day.minimumTemperature?.median, secondLow: other.minimumTemperature?.median,
                mainRainChance: day.precipitation?.significantProbability,
                secondRainChance: other.precipitation?.significantProbability)
            if entry.highDifference != nil || entry.lowDifference != nil
                || (entry.mainRainChance != nil && entry.secondRainChance != nil) {
                days.append(entry)
            }
        }
        guard days.count >= settings.minimumDays else { return nil }
        return ModelComparison(main: main.model, second: second.model, days: days)
    }

    /// From the mean absolute difference of the highs (°C) over some days.
    public func agreement(meanDifference: Double) -> ModelAgreement {
        if meanDifference <= settings.agreeingDifference { return .agree }
        return meanDifference <= settings.differingDifference ? .differ : .disagree
    }

    /// One model sees rain as likely and the other as unlikely.
    public func rainClash(_ day: ModelComparisonDay) -> Bool {
        guard let main = day.mainRainChance, let second = day.secondRainChance else { return false }
        return (main >= settings.likelyRain && second < settings.unlikelyRain)
            || (second >= settings.likelyRain && main < settings.unlikelyRain)
    }
}
