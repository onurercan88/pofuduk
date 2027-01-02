import Foundation

public struct InterpretationSettings: Equatable, Sendable {
    /// Share (%) of members with ≥1 mm from which a day is "likely" wet, or at least "possible".
    /// The 1 mm share is used because the 0.1 mm one is near 100 % on most days in this model.
    public var likelyProbability = WeatherThresholds.default.likelyPrecipitationProbability
    public var possibleProbability = WeatherThresholds.default.possiblePrecipitationProbability
    /// A 6-hour window is named as a wet time of day from this share (%) of members with ≥1 mm.
    public var windowProbability = 50
    /// Median daily total (mm) from which the amount is moderate / heavy.
    public var moderateAmountMm = 5.0
    public var heavyAmountMm = 20.0
    /// Day-to-day change of the median daily maximum (°C) that counts as sharp.
    public var sharpChange = 4.0
    /// Difference between the start and the end of a period (°C) that counts as a trend.
    public var trendChange = 2.0
    /// 850 hPa change within two days (°C) that counts as a different air mass arriving.
    public var airMassChange = 5.0
    public var largeDayNightDifference = WeatherThresholds.default.notableTemperatureSwing
    /// Change of the mean ≥1 mm share (percentage points) between days 1–3 and 4–7.
    public var rainTrendChange = 25.0
    /// Median daily highest wind speed (km/h) from which the wind counts as moderate, strong, very strong.
    public var moderateWindKmh = 20.0
    public var strongWindKmh = WeatherThresholds.default.strongWindKmh
    public var veryStrongWindKmh = 60.0
    /// Median snow depth on the ground (cm) from which it is told.
    public var notableSnowDepthCm = 1.0
    /// Change of the median daily mean sea level pressure (hPa) within three days that counts as notable.
    public var pressureChange = 6.0
    /// Mean relative humidity (%) from which the air counts as humid, and up to which it counts as dry.
    public var humidHumidity = 85.0
    public var dryHumidity = 40.0
    /// Median cloud cover of the daytime (%) below which a day counts as clear, and above which as cloudy. Observers
    /// count the sky in eighths: up to two of them covered it is mostly clear, from six on mostly cloudy.
    public var clearCloudCover = 30.0
    public var cloudyCloudCover = 70.0

    public init() {}
}

public enum ForecastTrend: String, Codable, Sendable { case rising, falling, steady, variable, unknown }

public enum RainSignal: String, Codable, Sendable { case likely, possible, unlikely, unknown }

/// From the median daily total. Not an intensity: 6-hour data cannot tell how hard it rains.
public enum RainAmount: String, Codable, Sendable { case none, light, moderate, heavy }

/// Snow is read like rain: from the share of members that have it on a day.
public typealias SnowSignal = RainSignal

/// From the median of the members' mean cloud cover of the daytime; `.unknown` when the source gave none.
public enum SkySignal: String, Codable, Sendable { case clear, partlyCloudy, cloudy, unknown }

/// From the median of the members' daily highest 10 m wind speed. Six-hourly values: not a gust.
public enum WindStrength: String, Codable, Sendable { case light, moderate, strong, veryStrong }

/// Eight points of the compass, for the direction the wind comes from.
public enum CompassPoint: String, Codable, Sendable, CaseIterable {
    case north, northEast, east, southEast, south, southWest, west, northWest

    /// 0 = north, 90 = east; each point covers 45 degrees around its centre.
    public init(degrees: Double) {
        let index = Int(((degrees.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45).rounded(.down)) % 8
        self = Self.allCases[index]
    }
}

/// Time of day of a 6-hour window (in Istanbul: 03–09, 09–15, 15–21, 21–03).
public enum ForecastDayPart: String, Codable, Sendable { case morning, midday, evening, night }

public struct DayInterpretation: Codable, Equatable, Sendable {
    public var date: Date
    public var dayNumber: Int
    public var isPartial: Bool
    /// Median of the members' daily 2 m maximum / minimum (°C).
    public var high: Double?
    public var low: Double?
    public var rain: RainSignal
    public var amount: RainAmount?
    public var medianMm: Double?
    /// Set when the median stays below "heavy" but the wettest tenth of members doesn't.
    public var heavyScenarioMm: Double?
    /// Times of day with a clear signal. Empty on a likely day means the timing is unclear.
    public var wetParts: [ForecastDayPart]
    /// No ≥1 mm signal, but most members show a trace.
    public var traceOnly: Bool
    public var temperatureDiverges: Bool
    /// `.unknown` when the model gave no snow for this day.
    public var snow: SnowSignal = .unknown
    /// The median snowfall is most of the median precipitation (as water): snow, not rain with some snow in it.
    public var snowMostly = false
    /// Median depth of the snow on the ground at the end of the day (cm).
    public var snowDepthCm: Double?
    /// Median of the members' daily highest wind speed (km/h) and what that counts as.
    public var windKmh: Double?
    public var wind: WindStrength?
    /// Where the wind mostly comes from, when it has a direction.
    public var windFrom: CompassPoint?
    /// Median of the members' daily mean relative humidity (%) and sea level pressure (hPa).
    public var humidity: Double?
    public var pressure: Double?
    public var sky: SkySignal = .unknown

    /// So cold that precipitation may well be snow; asked when the model gave no snow for the day.
    var isFreezing: Bool { (low ?? .infinity) <= 2 }
}

public struct PeriodInterpretation: Codable, Equatable, Sendable {
    public var period: ForecastPeriod
    /// Partial days are left out, except today.
    public var days: [DayInterpretation]
    public var highs: ClosedRange<Double>?
    public var trend: ForecastTrend
    /// Where 80 % of members put the daily maximum (lowest P10 … highest P90 of the period).
    public var scenarioHighs: ClosedRange<Double>?

    public func days(with rain: RainSignal) -> [DayInterpretation] { days.filter { $0.rain == rain } }
}

public struct TemperatureChange: Codable, Equatable, Sendable {
    public var from: Date
    public var to: Date
    public var toDayNumber: Int
    /// Signed, °C.
    public var degrees: Double
}

/// Things people expect that this data cannot answer. Texts must not make claims about them.
public enum UnavailableTopic: String, Codable, Sendable, CaseIterable {
    case wind, humidity, pressure, snow, climateNormals
}

/// Structured meaning of an `EnsembleReport`; no sentences.
public struct MeteorologicalInterpretation: Codable, Equatable, Sendable {
    public var periods: [PeriodInterpretation]
    /// Over all complete days.
    public var temperatureTrend: ForecastTrend
    /// Typical daily maximum at the start and at the end (°C).
    public var startHigh: Double?
    public var endHigh: Double?
    /// Day-to-day jumps of the daily maximum, days 1–7 only.
    public var sharpChanges: [TemperatureChange]
    /// Changes at 850 hPa, days 1–7 only: about the air mass, never about what is felt.
    public var airMassChanges: [TemperatureChange]
    /// Rain signal of days 4–7 compared with days 1–3.
    public var rainTrend: ForecastTrend
    /// Changes of the sea level pressure within three days, days 1–7 only. Same shape as the temperature changes,
    /// `degrees` being hPa here. Pressure alone says nothing about rain.
    public var pressureChanges: [TemperatureChange] = []
    /// Only what the data really lacks (plus the climate normals, which this report never has).
    public var unavailable: [UnavailableTopic]

    public var days: [DayInterpretation] { periods.flatMap(\.days) }
    public func period(_ period: ForecastPeriod) -> PeriodInterpretation? { periods.first { $0.period == period } }
    public var hasData: Bool { days.contains { $0.high != nil || $0.rain != .unknown } }
}

public struct MeteorologicalInterpretationEngine: Sendable {
    public var settings: InterpretationSettings
    public init(settings: InterpretationSettings = .init()) { self.settings = settings }

    public func interpret(_ report: EnsembleReport) -> MeteorologicalInterpretation {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = report.timeZone
        let usable = report.days.filter { !$0.isPartial || $0.dayNumber == 1 }
        // Today may only have its last hours left, so it never takes part in comparisons.
        let complete = usable.filter { !$0.isPartial }

        let periods = ForecastPeriod.allCases.compactMap { period -> PeriodInterpretation? in
            let days = usable.filter { period.dayNumbers.contains($0.dayNumber) }
            guard !days.isEmpty else { return nil }
            let full = days.filter { !$0.isPartial }
            let highs = full.compactMap { $0.maximumTemperature?.median }
            let low = full.compactMap { $0.maximumTemperature?.p10 }.min()
            let high = full.compactMap { $0.maximumTemperature?.p90 }.max()
            return PeriodInterpretation(
                period: period, days: days.map { day($0, calendar) },
                highs: range(highs), trend: trend(highs),
                scenarioHighs: low.flatMap { low in high.map { low...max(low, $0) } })
        }

        let highs = complete.compactMap { $0.maximumTemperature?.median }
        let ends = endpoints(highs)
        return MeteorologicalInterpretation(
            periods: periods, temperatureTrend: trend(highs), startHigh: ends?.start, endHigh: ends?.end,
            sharpChanges: changes(complete, within: 1, atLeast: settings.sharpChange) { $0.maximumTemperature?.median },
            airMassChanges: changes(complete, within: 2, atLeast: settings.airMassChange) { $0.temperature850?.median },
            rainTrend: rainTrend(complete),
            pressureChanges: changes(complete, within: 3, atLeast: settings.pressureChange) { $0.pressure?.median },
            unavailable: unavailable(usable))
    }

    /// A topic is unavailable when no day has it. Without any day at all everything is.
    private func unavailable(_ days: [EnsembleDay]) -> [UnavailableTopic] {
        var topics: [UnavailableTopic] = []
        if !days.contains(where: { $0.windSpeed != nil }) { topics.append(.wind) }
        if !days.contains(where: { $0.humidity != nil }) { topics.append(.humidity) }
        if !days.contains(where: { $0.pressure != nil }) { topics.append(.pressure) }
        if !days.contains(where: { $0.snow != nil }) { topics.append(.snow) }
        return topics + [.climateNormals]
    }

    private func snowSignal(_ snow: EnsembleSnow?) -> SnowSignal {
        guard let snow else { return .unknown }
        if snow.probability >= settings.likelyProbability { return .likely }
        return snow.probability >= settings.possibleProbability ? .possible : .unlikely
    }

    /// Most of the precipitation of a typical member is snow (70 % or more, as water).
    private func snowMostly(_ day: EnsembleDay) -> Bool {
        // The precipitation of the model the snow comes from: the report's own may be another model's.
        guard let fall = day.snow?.fall.median,
              let total = day.snow?.precipitationMedian ?? day.precipitation?.amount.median, total > 0 else { return false }
        return fall >= 0.7 * total
    }

    private func sky(_ cloudCover: EnsembleStatistics?) -> SkySignal {
        guard let median = cloudCover?.median else { return .unknown }
        if median < settings.clearCloudCover { return .clear }
        return median > settings.cloudyCloudCover ? .cloudy : .partlyCloudy
    }

    private func windStrength(_ kmh: Double) -> WindStrength {
        if kmh >= settings.veryStrongWindKmh { return .veryStrong }
        if kmh >= settings.strongWindKmh { return .strong }
        return kmh >= settings.moderateWindKmh ? .moderate : .light
    }

    func day(_ day: EnsembleDay, _ calendar: Calendar) -> DayInterpretation {
        let rain = day.precipitation
        let signal: RainSignal
        switch rain?.significantProbability {
        case nil: signal = .unknown
        case let p? where p >= settings.likelyProbability: signal = .likely
        case let p? where p >= settings.possibleProbability: signal = .possible
        default: signal = .unlikely
        }
        let median = rain?.amount.median
        let amount: RainAmount? = median.map {
            if $0 >= settings.heavyAmountMm { return .heavy }
            if $0 >= settings.moderateAmountMm { return .moderate }
            return $0 >= 1 ? .light : .none
        }
        let windKmh = day.windSpeed.map { $0.median * 3.6 }
        let parts = day.windows
            .filter { ($0.precipitation?.significantProbability ?? 0) >= settings.windowProbability }
            .map { part(of: $0, calendar) }
        let heavy = rain?.amount.p90.flatMap {
            $0 >= settings.heavyAmountMm && amount != .heavy ? $0 : nil
        }
        return DayInterpretation(
            date: day.date, dayNumber: day.dayNumber, isPartial: day.isPartial,
            high: day.maximumTemperature?.median, low: day.minimumTemperature?.median,
            rain: signal, amount: amount, medianMm: median, heavyScenarioMm: heavy, wetParts: parts,
            traceOnly: signal == .unlikely && (rain?.wetProbability ?? 0) >= settings.likelyProbability,
            temperatureDiverges: (day.maximumTemperature?.standardDeviation ?? 0)
                >= EnsembleAnalysisSettings().divergentTemperatureStdDev,
            snow: snowSignal(day.snow),
            snowMostly: snowMostly(day),
            snowDepthCm: day.snow?.depth.map { $0.median * 100 },
            windKmh: windKmh,
            wind: windKmh.map(windStrength),
            windFrom: day.windFromDegrees.map { CompassPoint(degrees: $0) },
            humidity: day.humidity?.median,
            pressure: day.pressure?.median,
            sky: sky(day.cloudCover))
    }

    private func part(of window: EnsembleWindow, _ calendar: Calendar) -> ForecastDayPart {
        let middle = window.start.addingTimeInterval(window.end.timeIntervalSince(window.start) / 2)
        switch calendar.component(.hour, from: middle) {
        case 3..<9: return .morning
        case 9..<15: return .midday
        case 15..<21: return .evening
        default: return .night
        }
    }

    private func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max() else { return nil }
        return low...high
    }

    /// Average of the first and of the last values (two each when there are enough).
    private func endpoints(_ values: [Double]) -> (start: Double, end: Double)? {
        guard values.count >= 2 else { return nil }
        let count = values.count >= 4 ? 2 : 1
        return (values.prefix(count).reduce(0, +) / Double(count), values.suffix(count).reduce(0, +) / Double(count))
    }

    private func trend(_ values: [Double]) -> ForecastTrend {
        guard let ends = endpoints(values), let range = range(values) else { return .unknown }
        if ends.end - ends.start >= settings.trendChange { return .rising }
        if ends.start - ends.end >= settings.trendChange { return .falling }
        // Start and end agree but the middle doesn't.
        return range.upperBound - range.lowerBound >= settings.trendChange * 2 ? .variable : .steady
    }

    /// Non-overlapping changes of at least `threshold` between days at most `span` apart, in days 1–7.
    private func changes(_ days: [EnsembleDay], within span: Int, atLeast threshold: Double,
                         _ value: (EnsembleDay) -> Double?) -> [TemperatureChange] {
        let days = days.filter { $0.dayNumber <= ForecastPeriod.midRange.dayNumbers.upperBound }
        var result: [TemperatureChange] = []
        var index = 0
        while index < days.count {
            var best: (index: Int, degrees: Double)?
            for next in (index + 1)..<max(index + 1, days.count) where days[next].dayNumber - days[index].dayNumber <= span {
                guard let a = value(days[index]), let b = value(days[next]) else { continue }
                if abs(b - a) >= threshold && abs(b - a) > abs(best?.degrees ?? 0) { best = (next, b - a) }
            }
            if let best {
                result.append(TemperatureChange(from: days[index].date, to: days[best.index].date,
                                                toDayNumber: days[best.index].dayNumber, degrees: best.degrees))
                index = best.index
            } else {
                index += 1
            }
        }
        return result
    }

    private func rainTrend(_ days: [EnsembleDay]) -> ForecastTrend {
        func share(_ period: ForecastPeriod) -> Double? {
            let values = days.filter { period.dayNumbers.contains($0.dayNumber) }
                .compactMap { $0.precipitation.map { Double($0.significantProbability) } }
            return values.count >= 2 ? values.reduce(0, +) / Double(values.count) : nil
        }
        guard let early = share(.detailed), let later = share(.midRange) else { return .unknown }
        // A drop that still leaves rain likely (or the reverse) would read as a contradiction.
        let likely = Double(settings.likelyProbability)
        if later - early >= settings.rainTrendChange && early < likely { return .rising }
        if early - later >= settings.rainTrendChange && later < likely { return .falling }
        return .steady
    }
}
