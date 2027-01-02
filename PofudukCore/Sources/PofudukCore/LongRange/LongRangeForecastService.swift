import Foundation

// Everything the long-range screen shows, built here so it can be tested without the app.

/// One chart column. Temperatures are missing for partial days: a few remaining hours aren't a day's high.
public struct LongRangeChartDay: Equatable, Sendable, Identifiable {
    public var dayNumber: Int
    public var date: Date
    public var isPartial: Bool
    /// Median of the members' daily highest / lowest 2 m temperature.
    public var high: Double?
    public var low: Double?
    /// P10–P90 of the daily highest temperature.
    public var highRange: ClosedRange<Double>?
    public var highMean: Double?
    /// Standard deviation of the daily highest temperature (SPR).
    public var highSpread: Double?
    public var upperAir: Double?
    /// Share (%) of members with at least 1 mm: the figure the report talks about.
    public var rainChance: Int?
    public var rainMedianMm: Double?
    /// Median and P10–P90 of the members' strongest 10 m wind of the day, in km/h. Missing for partial days: a few
    /// remaining hours don't make the day's strongest wind.
    public var wind: Double?
    public var windRange: ClosedRange<Double>?
    /// Median and P10–P90 of the members' daily mean sea level pressure (hPa).
    public var pressure: Double?
    public var pressureRange: ClosedRange<Double>?
    /// Median and P10–P90 of the members' daily mean 2 m relative humidity (%). Missing for partial days: the few
    /// remaining hours (often the damp night) aren't the day's mean.
    public var humidity: Double?
    public var humidityRange: ClosedRange<Double>?
    /// Share (%) of members with snowfall that day; nil when the source gave no snow information at all.
    public var snowChance: Int?
    /// Median and P10–P90 of the snow depth on the ground at the end of the day (cm), when the model gave a depth.
    public var snowDepthCm: Double?
    public var snowDepthRange: ClosedRange<Double>?
    public var memberHighs: [Int: Double]
    public var id: Int { dayNumber }

    init(_ day: EnsembleDay) {
        dayNumber = day.dayNumber
        date = day.date
        isPartial = day.isPartial
        let highs = day.isPartial ? nil : day.maximumTemperature
        high = highs?.median
        low = day.isPartial ? nil : day.minimumTemperature?.median
        if let bottom = highs?.p10, let top = highs?.p90, bottom <= top { highRange = bottom...top }
        highMean = highs?.mean
        highSpread = highs?.standardDeviation
        upperAir = day.temperature850?.median
        rainChance = day.precipitation?.significantProbability
        rainMedianMm = day.precipitation?.amount.median
        let metresPerSecondToKmh = 3.6
        let winds = day.isPartial ? nil : day.windSpeed
        wind = winds.map { $0.median * metresPerSecondToKmh }
        windRange = Self.range(winds, factor: metresPerSecondToKmh)
        pressure = day.pressure?.median
        pressureRange = Self.range(day.pressure)
        let humidities = day.isPartial ? nil : day.humidity
        humidity = humidities?.median
        humidityRange = Self.range(humidities)
        let centimetresPerMetre = 100.0
        snowChance = day.snow?.probability
        snowDepthCm = day.snow?.depth.map { $0.median * centimetresPerMetre }
        snowDepthRange = Self.range(day.snow?.depth, factor: centimetresPerMetre)
        memberHighs = day.isPartial ? [:] : day.maximumByMember
    }

    /// P10–P90 of the members, scaled; nil with too few members for percentiles.
    private static func range(_ statistics: EnsembleStatistics?, factor: Double = 1) -> ClosedRange<Double>? {
        guard let bottom = statistics?.p10, let top = statistics?.p90, bottom <= top else { return nil }
        return (bottom * factor)...(top * factor)
    }
}

public struct LongRangeAnalysis: Equatable, Sendable {
    public var placeName: String
    public var report: EnsembleReport
    public var confidence: ForecastConfidence
    public var summary: LongRangeSummary
    public var days: [LongRangeChartDay]
    /// Sample data: the screen must say so and must not credit a real source.
    public var isDemo: Bool

    public var memberNumbers: [Int] { Set(days.flatMap { $0.memberHighs.keys }).sorted() }

    /// The line under the scenario agreement. The agreement is that of the main model's own scenarios; once the two
    /// models are compared the line says where.
    public var agreementNote: String {
        report.allComparisons.isEmpty
            ? "Tek bir modelin senaryoları karşılaştırılıyor; farklı modeller henüz karşılaştırılmıyor."
            : "Burada yalnız NOAA'nın kendi senaryolarının birbirine uyumu gösteriliyor. İki modelin karşılaştırması aşağıdaki ayrıntılarda."
    }

    /// "P00 (kontrol)", "P07".
    public static func memberName(_ number: Int) -> String {
        number == 0 ? "P00 (kontrol)" : String(format: "P%02d", number)
    }
}

/// A model the report rests on or was compared with, and the start of the model run its numbers belong to: the
/// models run at different hours and one may be a day behind another.
public struct LongRangeModelRun: Equatable, Sendable, Identifiable {
    public var model: ForecastModelID
    public var members: Int
    public var run: Date
    /// Older than the age from which the report warns about old data (18 hours).
    public var isOld: Bool
    public var id: ForecastModelID { model }

    /// The name on the screen.
    public var name: String {
        switch model {
        case .gfsEnsemble: return "NOAA GEFS"
        case .ecmwfEnsemble: return "ECMWF"
        case .gemEnsemble: return "Kanada GEM"
        case .icon: return "Alman ICON"
        case .wetterzentrale: return "Wetterzentrale"
        }
    }
}

extension LongRangeAnalysis {
    /// The main model first, then the second one and the others as they were compared.
    public var modelRuns: [LongRangeModelRun] {
        let warnAge = EnsembleAnalysisSettings().staleRunAge
        func entry(_ model: ForecastModelID, _ members: Int, _ run: ForecastRun) -> LongRangeModelRun {
            LongRangeModelRun(model: model, members: members, run: run.referenceTime,
                              isOld: report.generatedAt.timeIntervalSince(run.referenceTime) > warnAge)
        }
        var runs = [entry(report.model, report.availableMembers, report.run)]
        if let second = report.secondModel { runs.append(entry(second.model, second.members, second.run)) }
        runs += report.otherModels.map { entry($0.model, $0.members, $0.run) }
        return runs
    }
}

public protocol LongRangeForecasting: Sendable {
    func analysis(for place: Place) async throws -> LongRangeAnalysis
}

public struct LongRangeForecastService: LongRangeForecasting {
    public static let demoNotice = "Örnek veri — gerçek tahmin değil."
    /// Data of a run older than this isn't shown, however it was obtained (old copy on the device, published data
    /// nobody renewed). A report carries a warning from 18 hours (`EnsembleAnalysisSettings.staleRunAge`); after
    /// three days its first days are over and little of it is left.
    public static let maximumRunAge: TimeInterval = 72 * 3600

    private let repository: CachedEnsembleForecastRepository
    private let elevations: CachedElevationProvider?
    /// Second source, used only when the published data is missing, unreadable or old, or does not cover the place (see
    /// `newestForecast`).
    private let backup: CachedEnsembleForecastRepository?
    /// Third source: a second model for the snow of reports whose own data has none, and for the comparison (see
    /// `addingSecondModel`).
    private let secondModel: CachedEnsembleForecastRepository?
    /// Further models for the comparison only (see `addingComparisonModels`).
    private let comparisonModels: [CachedEnsembleForecastRepository]
    private let isDemo: Bool
    private let now: @Sendable () -> Date

    public init(repository: CachedEnsembleForecastRepository, elevations: CachedElevationProvider?,
                isDemo: Bool = false, backup: CachedEnsembleForecastRepository? = nil,
                secondModel: CachedEnsembleForecastRepository? = nil,
                comparisonModels: [CachedEnsembleForecastRepository] = [],
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.repository = repository
        self.elevations = elevations
        self.isDemo = isDemo
        self.backup = backup
        self.secondModel = secondModel
        self.comparisonModels = comparisonModels
        self.now = now
    }

    /// The published GEFS files plus the place's height. `directory` keeps both for the next opening and offline.
    /// - Parameter openMeteoBackup: also read Open-Meteo's ensemble API when the published data fails, is old or does not
    ///   cover the place (it ends a little beyond Turkey). Off unless asked for: Open-Meteo's free service is for
    ///   non-commercial use only.
    /// - Parameter openMeteoECMWF: also read Open-Meteo's ECMWF ensemble: its snow when the report has none of its own
    ///   (the backup source never has), and its temperatures and rain for the comparison. Same condition as above.
    /// - Parameter comparisonModels: also read these models of Open-Meteo's ensemble API, only to compare them with the
    ///   main one (temperatures and rain). Same condition as above.
    public static func published(http: HTTPClient, directory: URL?, openMeteoBackup: Bool = false,
                                 openMeteoECMWF: Bool = false,
                                 comparisonModels: [OpenMeteoComparisonModel] = []) -> LongRangeForecastService {
        LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: PublishedEnsembleProvider(http: http), directory: directory),
            elevations: CachedElevationProvider(base: OpenMeteoElevationProvider(http: http), directory: directory),
            // Their own folders: the same run number must not meet another source's copy of that run.
            backup: openMeteoBackup
                ? CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http),
                                                   directory: directory?.appendingPathComponent("open-meteo"))
                : nil,
            // Not "open-meteo-snow" of build 20: its copies have no temperatures, and a copy is kept per run.
            secondModel: openMeteoECMWF
                ? CachedEnsembleForecastRepository(provider: OpenMeteoECMWFProvider(http: http),
                                                   directory: directory?.appendingPathComponent("open-meteo-ecmwf"))
                : nil,
            comparisonModels: comparisonModels.map { model in
                CachedEnsembleForecastRepository(provider: OpenMeteoComparisonProvider(model: model, http: http),
                                                 directory: directory?.appendingPathComponent("open-meteo-\(model.modelName)"))
            })
    }

    /// Demo mode, previews and UI tests: synthetic data, no network.
    /// - Parameter snowy: a cold sample with two snowy spells, for the snow screens.
    public static func demo(now: @escaping @Sendable () -> Date, snowy: Bool = false) -> LongRangeForecastService {
        LongRangeForecastService(repository: CachedEnsembleForecastRepository(provider: DemoEnsembleProvider(snowy: snowy)),
                                 elevations: nil, isDemo: true, now: now)
    }

    public func analysis(for place: Place) async throws -> LongRangeAnalysis {
        let date = now()
        let forecast = try await newestForecast(for: place, at: date)
        guard date.timeIntervalSince(forecast.run.referenceTime) <= Self.maximumRunAge else { throw LongRangeError.tooOld }
        // Best effort: without a height the report says the temperatures are uncorrected. The backup source has
        // moved its temperatures to the place's height itself, so no second correction is made for it.
        var elevation: PlaceElevation?
        if forecast.provenance == nil { elevation = try? await elevations?.elevation(at: place.coordinate) }
        // The further models are asked for while the second one is (each is up to three requests).
        async let others = comparisonForecasts(for: place, at: date)
        let withSecond = await addingSecondModel(to: EnsembleAnalysisEngine().analyze(forecast, timeZone: place.timeZone, now: date,
                                                                                      placeElevation: elevation),
                                                 for: place, at: date)
        let report = addingComparisonModels(await others, to: withSecond, for: place, at: date)
        let engine = LongRangeWeatherSummaryEngine()
        var summary = engine.summarize(report, placeName: place.displayName, warningSource: OfficialWarningSource(for: place))
        if isDemo {
            summary.sections = summary.sections.map { section in
                var section = section
                if section.kind == .sources { section.sentences = [Self.demoNotice] }
                if section.kind == .reliability { section.sentences.removeAll { $0.contains("NOAA") } }
                return section
            }
        }
        return LongRangeAnalysis(placeName: place.displayName, report: report,
                                 confidence: engine.confidenceEngine.assess(report), summary: summary,
                                 days: report.days.map(LongRangeChartDay.init), isDemo: isDemo)
    }

    /// The published data. The backup takes over when that can't be had at all, also for a place it doesn't cover (it
    /// ends a little beyond Turkey, the backup is global), and replaces it when it is old (or only an old copy on the
    /// device) and the backup has a newer run; otherwise the published data stays, even when it is old.
    private func newestForecast(for place: Place, at date: Date) async throws -> EnsembleForecast {
        let horizon = GEFS.maxHorizonHours
        let published: EnsembleForecast
        do {
            published = try await repository.ensembleForecast(for: place.coordinate, horizonHours: horizon, now: date)
        } catch {
            guard let backup else { throw error }
            do {
                return try await backup.ensembleForecast(for: place.coordinate, horizonHours: horizon, now: date)
            } catch let backupError {
                // Abroad only the backup has data, so what went wrong there is the reason: trying again can help.
                throw (error as? LongRangeError) == .outOfCoverage ? backupError : error
            }
        }
        let isOld = date.timeIntervalSince(published.run.referenceTime) > EnsembleAnalysisSettings().staleRunAge
        if let backup, isOld || published.isCachedFallback,
           let other = try? await backup.ensembleForecast(for: place.coordinate, horizonHours: horizon, now: date),
           other.run.referenceTime > published.run.referenceTime {
            return other
        }
        return published
    }

    /// A second model older than this isn't put next to a newer report: its snow and its opinion would be a day old
    /// while everything around it is not. Runs start every six hours and arrive a few hours late.
    static let maximumSecondModelRunAge: TimeInterval = 36 * 3600

    /// What the second model adds to a report: its snow for the days where the report has none (a day it only half
    /// covers would understate the chance, so days take it over only where the windows are the same), and the
    /// comparison of its temperatures and rain with the report's. Best effort: without the model, with an old run or
    /// with nothing in common the report stays as it was; it then says it has no snow information and no comparison.
    private func addingSecondModel(to report: EnsembleReport, for place: Place, at date: Date) async -> EnsembleReport {
        guard let secondModel,
              let forecast = try? await secondModel.ensembleForecast(for: place.coordinate, horizonHours: GEFS.maxHorizonHours, now: date),
              date.timeIntervalSince(forecast.run.referenceTime) <= Self.maximumSecondModelRunAge else { return report }
        let other = EnsembleAnalysisEngine().analyze(forecast, timeZone: place.timeZone, now: date)
        var report = report
        var providesSnow = false
        if !report.days.contains(where: { $0.snow != nil }) {
            report.days = report.days.map { day in
                guard let match = other.days.first(where: { $0.date == day.date }), match.windowCount == day.windowCount,
                      let snow = match.snow else { return day }
                var day = day
                day.snow = snow
                return day
            }
            providesSnow = report.days.contains { $0.snow != nil }
        }
        report.comparison = ModelComparisonEngine().compare(main: report, second: other)
        guard providesSnow || report.comparison != nil else { return report }
        report.secondModel = EnsembleSecondModel(model: forecast.model, members: other.availableMembers,
                                                 gridSpacingDegrees: forecast.gridSpacingDegrees, run: forecast.run,
                                                 attribution: OpenMeteoECMWF.attribution, providesSnow: providesSnow)
        return report
    }

    /// The newest forecast of each further model, in the order they were given; a model that fails, or whose run is
    /// too old, is left out (best effort: the report simply has no comparison with it).
    private func comparisonForecasts(for place: Place, at date: Date) async -> [EnsembleForecast] {
        guard !comparisonModels.isEmpty else { return [] }
        let coordinate = place.coordinate
        let found = await withTaskGroup(of: (Int, EnsembleForecast?).self) { group in
            for (index, repository) in comparisonModels.enumerated() {
                group.addTask {
                    (index, try? await repository.ensembleForecast(for: coordinate, horizonHours: GEFS.maxHorizonHours, now: date))
                }
            }
            var collected: [Int: EnsembleForecast] = [:]
            for await (index, forecast) in group {
                if let forecast, date.timeIntervalSince(forecast.run.referenceTime) <= Self.maximumSecondModelRunAge {
                    collected[index] = forecast
                }
            }
            return collected
        }
        return found.keys.sorted().compactMap { found[$0] }
    }

    /// The comparison of each further model's temperatures and rain with the report's. A model with too few whole days
    /// in common is not mentioned at all.
    private func addingComparisonModels(_ forecasts: [EnsembleForecast], to report: EnsembleReport, for place: Place,
                                        at date: Date) -> EnsembleReport {
        var report = report
        for forecast in forecasts {
            let other = EnsembleAnalysisEngine().analyze(forecast, timeZone: place.timeZone, now: date)
            guard let comparison = ModelComparisonEngine().compare(main: report, second: other) else { continue }
            report.otherModels.append(EnsembleSecondModel(
                model: forecast.model, members: other.availableMembers, gridSpacingDegrees: forecast.gridSpacingDegrees,
                run: forecast.run, attribution: OpenMeteoComparisonModel.model(for: forecast.model)?.attribution ?? "",
                providesSnow: false))
            report.otherComparisons.append(comparison)
        }
        return report
    }

    /// "Delete my data".
    public func removeAll() async {
        await repository.removeAll()
        await backup?.removeAll()
        await secondModel?.removeAll()
        for model in comparisonModels { await model.removeAll() }
        await elevations?.removeAll()
    }
}

/// Synthetic ensemble for demo mode. Never real weather.
public struct DemoEnsembleProvider: EnsembleForecastProvider {
    public var descriptor: ForecastModelDescriptor { .gfsEnsemble }
    private let snowy: Bool

    public init(snowy: Bool = false) { self.snowy = snowy }

    public func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    public func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        let cycle = 6.0 * 3600
        let start = ((now.timeIntervalSince1970 - cycle) / cycle).rounded(.down) * cycle
        return RunSelection(run: ForecastRun(referenceTime: Date(timeIntervalSince1970: start)))
    }

    public func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                         now: Date) async throws -> EnsembleForecast {
        let members = 31
        var series: [ForecastVariable: [EnsembleStep]] = [:]
        for variable in ForecastVariable.allCases {
            series[variable] = GEFS.forecastHours(horizonHours: horizonHours).map { hour in
                let valid = selection.run.referenceTime.addingTimeInterval(Double(hour) * 3600)
                let start = variable.isWindowed ? valid.addingTimeInterval(-Double(GEFS.stepHours) * 3600) : nil
                let values = (0..<members).map { ($0, Self.value(variable, day: Double(hour) / 24, member: $0, snowy: snowy)) }
                return EnsembleStep(validTime: valid, windowStart: start, values: Dictionary(uniqueKeysWithValues: values))
            }
        }
        let point = gridPoint(for: coordinate)
        return EnsembleForecast(model: .gfsEnsemble, selection: selection, requested: coordinate, gridPoint: point,
                                gridSpacingDegrees: 0.5, expectedMembers: members, horizonHours: horizonHours,
                                series: series, retrievedAt: now)
    }

    /// Slowly cooling days whose members drift apart, with a wet spell on the third and fourth day.
    /// The snowy sample is near freezing and gets colder, with a second wet spell on days 8 and 9; members at or below
    /// 0.5 °C have snow, and the depth on the ground grows from the third day.
    private static func value(_ variable: ForecastVariable, day: Double, member: Int, snowy: Bool) -> Double {
        let spread = sin(Double(member) * 1.7) * min(4, 0.35 * day)
        let temperature = snowy ? 1 - 0.25 * day + spread : 14 - 0.3 * day + spread
        let hasSnow = snowy && temperature <= 0.5
        switch variable {
        case .temperature2m: return temperature
        case .temperature2mMax: return temperature + 2
        case .temperature2mMin: return temperature - 4
        case .temperature850hPa: return temperature - 10
        case .precipitation:
            if day > 2 && day <= 4 { return member % 6 == 0 ? 0 : 1.6 }
            if snowy && day > 7 && day <= 9 { return member % 5 == 0 ? 0 : 2.2 }
            return day > 8 && member % 3 == 0 ? 0.8 : 0
        // The new variables are plain and mild; only the snowy sample has snow. Nothing here is a forecast.
        case .relativeHumidity2m: return 70 + sin(Double(member) * 1.3) * 8
        case .windU10m: return 2 + sin(Double(member) * 0.9) * min(3, 0.3 * day)
        case .windV10m: return -1.5
        case .seaLevelPressure: return 1015 - 0.4 * day
        case .snowFraction: return hasSnow ? 1 : 0
        case .snowDepth: return hasSnow ? min(0.3, 0.03 * max(0, day - 2)) : 0
        // From clear to overcast and back in about five days, so that the far days show every kind of sky.
        case .cloudCover: return min(100, max(0, 50 + 60 * sin(1.2 * day) + 8 * sin(Double(member) * 1.1)))
        }
    }
}

extension LongRangeError {
    public var turkishMessage: String {
        switch self {
        case .outOfCoverage:
            return "Bu konum için uzun vadeli veri yok. Şimdilik yalnız Türkiye ve yakın çevresi kapsanıyor."
        case .network: return "Tahmin verisine ulaşamadım. İnternet bağlantını kontrol edip tekrar dene."
        case .rateLimited: return "Veri kaynağı geçici olarak sınırlama uyguluyor. Biraz sonra tekrar dene."
        case .noCompleteRun: return "Henüz tamamlanmış bir tahmin yok. Biraz sonra tekrar dene."
        case .invalidData: return "Tahmin verisini okuyamadım. Daha sonra tekrar dene."
        case .outOfForecastRange: return "Bu tarih tahmin süresinin dışında."
        case .tooOld:
            return "Elimdeki tahmin verisi çok eski olduğu için göstermiyorum. İnternete bağlanıp tekrar dene."
        }
    }
}

extension ForecastAgreement {
    /// About the scenarios of one model; it says nothing about being right.
    public var turkishName: String {
        switch self {
        case .high: return "Senaryolar büyük ölçüde uyumlu"
        case .partial: return "Senaryolar arasında kısmi farklılık var"
        case .low: return "Senaryolar arasında önemli farklılık var"
        case .insufficient: return "Veri yetersiz"
        }
    }
}
