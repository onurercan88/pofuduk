import Foundation

/// Open-Meteo's ensemble API (https://open-meteo.com/en/docs/ensemble-api) as a second source for the same NOAA
/// GEFS members, for when the published data is missing or old, and for places it does not cover. Free use is for
/// non-commercial purposes only, under CC BY 4.0, which is why nothing here is switched on by default.
///
/// What the API gives differs from our own files, and the differences are handled here:
/// - hourly values, interpolated from the model's 3 and 6 hourly steps; our steps are the 6-hour windows ending
///   at `run + 6 h, 12 h, …`, so windows are rebuilt from the hours (sum for rain, extremes for temperature);
/// - no snow: in the real answer of 2026-12-01 its snowfall is 8 to 10 % of the precipitation at +4 to +8 °C
///   (Istanbul), which would make nearly every member "snowy". The series stay empty, so the report says it has no
///   snow information instead of inventing some. Snow comes from another model instead (`OpenMeteoECMWF`);
/// - wind as speed in km/h and direction instead of components;
/// - cloud cover in %, which our own files don't have: the mean of each window, and only an extra (`extras`);
/// - temperatures already moved to the height of a 90 m terrain model, so no second height correction is made;
/// - no 850 hPa temperature in this request: the series is left empty, never made up;
/// - no run time in the answer: the caller supplies it;
/// - a run of 00:00 arrives in two deliveries, which don't join smoothly (`lastHour`, `joinHours`).
public enum OpenMeteoEnsemble {
    /// The API's name of the GFS ensemble at 0.5°: 31 members, up to 35 days.
    public static let modelName = "ncep_gefs05"
    public static let attribution = "Veri: Open-Meteo.com (CC BY 4.0). Model: NOAA/NCEP GEFS."
    /// Not delivered by this source: left empty in every step (850 hPa temperature, snow).
    static let unavailable: Set<ForecastVariable> = [.temperature850hPa, .snowFraction, .snowDepth]

    /// Variable → unit the answer must declare. Anything else means a different unit system.
    static let units: [(name: String, unit: String)] = [
        ("temperature_2m", "°C"), ("precipitation", "mm"), ("wind_speed_10m", "km/h"), ("wind_direction_10m", "°"),
        ("relative_humidity_2m", "%"), ("pressure_msl", "hPa"),
    ]

    /// Asked for as well, but no report depends on it: the cloud cover only gives the far days their sky
    /// (`DayTendency`). Missing, in another unit or with holes, it is left out and the report is the same as without it.
    static let extraUnits: [(name: String, unit: String)] = [("cloud_cover", "%")]
    static let extras: Set<ForecastVariable> = [.cloudCover]

    /// The API interpolates the model's 3 hourly steps to hours, and next to a peak the hours can dip a little below
    /// zero: real answers of 2026-12-02 had windows of -0.03 mm (GEFS) and, in the ECMWF answer, six hours in a row
    /// of -0.1 mm, its resolution (-0.6 mm). That is no wrong unit, so a sum this close to zero counts as dry; anything
    /// further below is still refused.
    static let interpolationNoiseMm = 1.0

    static func amount(_ sum: Double) -> Double {
        sum < 0 && sum >= -interpolationNoiseMm ? 0 : sum
    }

    /// Two decimals of a degree are about a kilometre: the model cell is 50 km wide, the height correction wants a place.
    static func url(for coordinate: Coordinate, forecastDays: Int,
                    base: URL = URL(string: "https://ensemble-api.open-meteo.com/v1/ensemble")!) -> URL {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", coordinate.longitude)),
            URLQueryItem(name: "hourly", value: (units + extraUnits).map(\.name).joined(separator: ",")),
            URLQueryItem(name: "models", value: modelName),
            URLQueryItem(name: "forecast_days", value: String(min(35, max(1, forecastDays)))),
        ]
        return components.url!
    }

    /// Days of data from today 00:00 UTC needed to cover `horizonHours` after `run`, that hour itself included: a day
    /// ends at 23:00, so a run of 00:00 needs one day more than its hours fill. Without it the last window was missing,
    /// and with it the 16th day of every report made from the 00:00 run.
    static func forecastDays(run: ForecastRun, horizonHours: Int, now: Date) -> Int {
        let start = Calendar.utc.startOfDay(for: now)
        let end = run.referenceTime.addingTimeInterval(Double(horizonHours) * 3600)
        return max(1, Int((end.timeIntervalSince(start) / 86_400).rounded(.down)) + 1)
    }

    // MARK: - The run of 00:00

    /// The last hour a report can need: its 16th day ends 16 days after a day that began at most
    /// `LongRangeForecastService.maximumRunAge` after the run, and its last window up to one step later. Counted from
    /// the run and not from now, because a copy is kept per run and still read the next day.
    static let farthestHour = GEFS.maxHorizonHours + Int(LongRangeForecastService.maximumRunAge / 3600) + GEFS.stepHours

    /// How far to read `run`, when Open-Meteo has it beyond the regular 384 hours; nil = the regular horizon.
    ///
    /// Only the run of 00:00 goes on (to 35 days), and it comes in two deliveries: 384 hours in the morning, the rest
    /// almost a day later (2026-12-30: at 03:50 UTC for the run of the 29th). From then until the next run the status
    /// file names yesterday's 00:00 run again, and 384 hours after that the 16th day isn't over anywhere in Europe.
    /// Until the second delivery the later hours of an answer are those of an older run, so the end of the data in the
    /// status file decides: run + 387 h after the first delivery, + 843 h after the second.
    ///
    /// After the second one the first 384 hours of the answer are no longer this run's: the runs since then have
    /// replaced them, last the one of 18:00 (2026-12-30). The status file doesn't say so, and the report gives the run it
    /// names: 18 hours too early.
    static func lastHour(run: ForecastRun, dataEnd: Date?) -> Int? {
        guard let dataEnd, Calendar.utc.component(.hour, from: run.referenceTime) == 0 else { return nil }
        // The end itself is not covered any more.
        let covered = Int((dataEnd.timeIntervalSince(run.referenceTime) / 3600).rounded(.up)) - 1
        let last = min(covered, farthestHour) / GEFS.stepHours * GEFS.stepHours
        return last > GEFS.maxHorizonHours ? last : nil
    }

    /// The ends of the first two windows of the second delivery. It brings the hours 390, 396, 402, …, and the API
    /// fills the three-hourly steps between them, but not the first ones: at 387 and 393 h the temperature of another
    /// run stays, with other members (real answer of 2026-12-30: single members jump by 7 °C and back). With those hours
    /// the highs of the day were 1.4 °C too high and the lows 1.5 °C too low (Istanbul), so these two windows take
    /// their temperatures from the delivered hours only, and their cloud cover, so that no member mixes two runs.
    /// Rain needs nothing: both halves of a window are replaced.
    static let joinHours = (GEFS.maxHorizonHours + 1)...(GEFS.maxHorizonHours + 2 * GEFS.stepHours)

    // MARK: - Reading the answer

    /// - Parameter run: the model run the hours belong to (the answer doesn't say).
    /// - Parameter lastHour: read on to this hour of the run, as far as the answer has whole windows (`lastHour(run:dataEnd:)`).
    public static func forecast(from data: Data, run: ForecastRun, requested: Coordinate, horizonHours: Int,
                                lastHour: Int? = nil, now: Date) throws -> EnsembleForecast {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hourly = root["hourly"] as? [String: Any], let times = hourly["time"] as? [String],
              let latitude = number(root["latitude"]), let longitude = number(root["longitude"]) else {
            throw LongRangeError.invalidData("unreadable ensemble answer")
        }
        guard number(root["utc_offset_seconds"]) == 0 else { throw LongRangeError.invalidData("times are not UTC") }
        let declared = root["hourly_units"] as? [String: Any] ?? [:]
        for (name, unit) in units where (declared[name] as? String) != unit {
            throw LongRangeError.invalidData("unit of \(name): \(String(describing: declared[name]))")
        }
        let index = try hourIndex(times)
        let members = GEFS.members

        /// One number per hour for a member; nil for an hour without a number.
        func series(_ name: String, member: Int) -> [Double?]? {
            let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
            guard let raw = hourly[key] as? [Any], raw.count == times.count else { return nil }
            return raw.map { number($0) }
        }
        var table: [String: [Int: [Double?]]] = [:]
        for (name, _) in units + extraUnits.filter({ declared[$0.name] as? String == $0.unit }) {
            for member in members { if let values = series(name, member: member) { table[name, default: [:]][member] = values } }
        }
        guard !(table["temperature_2m"] ?? [:]).isEmpty else { throw LongRangeError.invalidData("no temperature in the answer") }

        var hours = GEFS.forecastHours(horizonHours: horizonHours)
        if let lastHour, hours.last == GEFS.maxHorizonHours {
            hours += stride(from: GEFS.maxHorizonHours + GEFS.stepHours, through: lastHour, by: GEFS.stepHours)
        }
        func at(_ name: String, _ member: Int, _ time: Date) -> Double? {
            guard let i = index[time], let values = table[name]?[member] else { return nil }
            return values[i]
        }
        /// The values of the hours (end - span, end], or nil if any is missing.
        func window(_ name: String, _ member: Int, end: Date, count: Int) -> [Double]? {
            let values = (0..<count).map { at(name, member, end.addingTimeInterval(-Double($0) * 3600)) }
            return values.contains { $0 == nil } ? nil : values.compactMap { $0 }
        }
        /// The values of a window that ends at `hour` of the run: its hours as above, at the join only the delivered ones.
        func windowValues(_ name: String, _ member: Int, hour: Int, end: Date, count: Int) -> [Double]? {
            guard joinHours.contains(hour) else { return window(name, member, end: end, count: count) }
            guard let last = at(name, member, end) else { return nil }
            guard joinHours.contains(hour - GEFS.stepHours) else { return [last] }
            return at(name, member, end.addingTimeInterval(-Double(GEFS.stepHours) * 3600)).map { [$0, last] }
        }

        var lastRead = hours.last ?? horizonHours
        var result: [ForecastVariable: [EnsembleStep]] = [:]
        for variable in ForecastVariable.allCases { result[variable] = [] }
        for hour in hours {
            let end = run.referenceTime.addingTimeInterval(Double(hour) * 3600)
            let start = end.addingTimeInterval(-Double(GEFS.stepHours) * 3600)
            var instant: [ForecastVariable: [Int: Double]] = [:]
            var windowed: [ForecastVariable: [Int: Double]] = [:]
            for member in members {
                // Windows: six hourly values ending at the step.
                if let rain = window("precipitation", member, end: end, count: 6) {
                    windowed[.precipitation, default: [:]][member] = amount(rain.reduce(0, +))
                }
                // The extremes: seven hours, to include the start.
                if let temperatures = windowValues("temperature_2m", member, hour: hour, end: end, count: 7) {
                    windowed[.temperature2mMax, default: [:]][member] = temperatures.max()!
                    windowed[.temperature2mMin, default: [:]][member] = temperatures.min()!
                }
                if let clouds = windowValues("cloud_cover", member, hour: hour, end: end, count: 6) {
                    windowed[.cloudCover, default: [:]][member] = min(100, max(0, clouds.reduce(0, +) / Double(clouds.count)))
                }
                if let value = at("temperature_2m", member, end) { instant[.temperature2m, default: [:]][member] = value }
                if let value = at("relative_humidity_2m", member, end) {
                    instant[.relativeHumidity2m, default: [:]][member] = min(100, max(0, value))
                }
                if let value = at("pressure_msl", member, end) { instant[.seaLevelPressure, default: [:]][member] = value }
                if let speed = at("wind_speed_10m", member, end), let direction = at("wind_direction_10m", member, end) {
                    // The direction the wind comes from; components point where it blows to, in m/s.
                    let ms = speed / 3.6, radians = direction * .pi / 180
                    instant[.windU10m, default: [:]][member] = -ms * sin(radians)
                    instant[.windV10m, default: [:]][member] = -ms * cos(radians)
                }
            }
            // Beyond the regular horizon nothing is listed as missing: the first window that isn't whole ends the series
            // (an extra may be missing there too).
            if hour > GEFS.maxHorizonHours, ForecastVariable.allCases.contains(where: { variable in
                guard !unavailable.contains(variable), !extras.contains(variable) else { return false }
                let count = (variable.isWindowed ? windowed[variable] : instant[variable])?.count ?? 0
                return count == 0 || count < result[variable]?.last?.values.count ?? 0
            }) {
                lastRead = hour - GEFS.stepHours
                break
            }
            // The instants at 384 h are still another run's than the hours from here on, with other members, and in
            // Turkey and Europe they are on the day after the join: its strongest wind was that of two scenarios
            // (Istanbul, 2026-12-30: 20 instead of 14 km/h). The windows that end there are whole and stay.
            if hour == GEFS.maxHorizonHours + GEFS.stepHours {
                for variable in ForecastVariable.allCases where !variable.isWindowed { _ = result[variable]!.popLast() }
            }
            for variable in ForecastVariable.allCases where !unavailable.contains(variable) {
                let values = variable.isWindowed ? windowed[variable] : instant[variable]
                for (member, value) in values ?? [:] where !variable.plausibleRange.contains(value) {
                    throw LongRangeError.invalidData("\(variable.rawValue) of member \(member) out of range: \(value)")
                }
                result[variable]!.append(EnsembleStep(validTime: end, windowStart: variable.isWindowed ? start : nil,
                                                      values: values ?? [:]))
            }
        }
        guard (result[.temperature2m] ?? []).contains(where: { !$0.values.isEmpty }) else {
            throw LongRangeError.invalidData("the answer has no hours of this run")
        }
        let point = Coordinate(latitude: latitude, longitude: longitude)
        var forecast = EnsembleForecast(
            model: .gfsEnsemble, selection: RunSelection(run: run, lastHour: lastHour), requested: requested, gridPoint: point,
            gridSpacingDegrees: GEFS.gridSpacing, expectedMembers: members.count, horizonHours: lastRead,
            series: result, retrievedAt: now, modelElevation: number(root["elevation"]))
        forecast.provenance = .openMeteo
        return forecast
    }

    /// JSON numbers come as Int or Double, depending on the platform; null and anything else is no number.
    static func number(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return nil
    }

    /// "2026-12-01T06:00" → date, for every hour of the answer; consecutive hours only.
    static func hourIndex(_ times: [String]) throws -> [Date: Int] {
        var index: [Date: Int] = [:]
        var previous: Date?
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        for (i, text) in times.enumerated() {
            guard let date = formatter.date(from: text) else { throw LongRangeError.invalidData("time \(text)") }
            if let previous, date.timeIntervalSince(previous) != 3600 { throw LongRangeError.invalidData("hours are not consecutive") }
            index[date] = i
            previous = date
        }
        return index
    }
}
