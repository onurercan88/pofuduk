import Foundation
@testable import PofudukCore

/// Real NOMADS GRIB-filter responses (NOAA GEFS, 2026-11-30, 3×3 points around 41.0 N 29.0 E),
/// and a small builder for synthetic GRIB2 messages.
enum LongRangeFixtures {
    static let istanbul = Coordinate(latitude: 41.01, longitude: 28.98)
    static let istanbulZone = TimeZone(identifier: "Europe/Istanbul")!

    static func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        Calendar.utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// gep01, run 00Z, f012: TMP 850 hPa, TMP 2 m, APCP 6–12 h.
    static let member1Hour12 = Data(base64Encoded: "R1JJQgAAAAIAAAAAAAAAvAAAABUBAAcAAgIBAQfqCx4AAAAABAAAAEgDAAAAAAkAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAMAAAADAAAAAP////8CafsgAbLgIDACeT1gAcIiYAAHoSAAB6EgQAAAACUEAAAAAQAABABrAAAAAQAAAAxkAAABTAj/AAAAAAADAR4AAAAVBQAAAAkAAEUmcVoAAAABBQAAAAAGBv8AAAALB4ymYYwDGDc3NzdHUklCAAAAAgAAAAAAAADBAAAAFQEABwACAgEBB+oLHgAAAAAEAAAASAMAAAAACQAAAAAGAAAAAAAAAAAAAAAAAAAAAAAAAwAAAAMAAAAA/////wJp+yABsuAgMAJ5PWABwiJgAAehIAAHoSBAAAAAJQQAAAABAAAEAGsAAAABAAAADGcAAAAAAv8AAAAAAAMBHgAAABUFAAAACQAARtg/JQAAAAIJAAAAAAYG/wAAABAHyCjAC2lKrWDpfQA3Nzc3R1JJQgAAAAIAAAAAAAAA0gAAABUBAAcAAgIBAQfqCx4AAAAABAAAAEgDAAAAAAkAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAMAAAADAAAAAP////8CafsgAbLgIDACeT1gAcIiYAAHoSAAB6EgQAAAAD0EAAAACwEIBABrAAAAAQAAAAYBAAAAAAD/AAAAAAADAR4H6gseDAAAAQAAAAABAgEAAAAG/wAAAAAAAAAVBQAAAAkAAD+AAAAAAAABAwAAAAAGBv8AAAAJByCUU4A3Nzc3")!

    /// Control, run 06Z, f024: TMP 850 hPa, TMP/TMAX/TMIN 2 m, APCP 18–24 h.
    static let controlHour24 = Data(base64Encoded: "R1JJQgAAAAIAAAAAAAAAvAAAABUBAAcAAgIBAQfqCx4GAAAAAwAAAEgDAAAAAAkAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAMAAAADAAAAAP////8CafsgAbLgIDACeT1gAcIiYAAHoSAAB6EgQAAAACUEAAAAAQAABABrAAAAAQAAABhkAAABTAj/AAAAAAABAB4AAAAVBQAAAAkAAEUmN7oAAAABBQAAAAAGBv8AAAALB4zmhTBjADc3NzdHUklCAAAAAgAAAAAAAADBAAAAFQEABwACAgEBB+oLHgYAAAADAAAASAMAAAAACQAAAAAGAAAAAAAAAAAAAAAAAAAAAAAAAwAAAAMAAAAA/////wJp+yABsuAgMAJ5PWABwiJgAAehIAAHoSBAAAAAJQQAAAABAAAEAGsAAAABAAAAGGcAAAAAAv8AAAAAAAEAHgAAABUFAAAACQAARteswwAAAAIJAAAAAAYG/wAAABAH9S2AFxyLsrXQ8IA3Nzc3R1JJQgAAAAIAAAAAAAAA2QAAABUBAAcAAgIBAQfqCx4GAAAAAwAAAEgDAAAAAAkAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAMAAAADAAAAAP////8CafsgAbLgIDACeT1gAcIiYAAHoSAAB6EgQAAAAD0EAAAACwAEBABrAAAAAQAAABJnAAAAAAL/AAAAAAABAB4H6gwBBgAAAQAAAAACAgEAAAAG/wAAAAAAAAAVBQAAAAkAAEbX+w8AAAACCQAAAAAGBv8AAAAQB+4sABUb20Zzr+qANzc3N0dSSUIAAAACAAAAAAAAANkAAAAVAQAHAAICAQEH6gseBgAAAAMAAABIAwAAAAAJAAAAAAYAAAAAAAAAAAAAAAAAAAAAAAADAAAAAwAAAAD/////Amn7IAGy4CAwAnk9YAHCImAAB6EgAAehIEAAAAA9BAAAAAsABQQAawAAAAEAAAASZwAAAAAC/wAAAAAAAQAeB+oMAQYAAAEAAAAAAwIBAAAABv8AAAAAAAAAFQUAAAAJAABG14IFAAAAAgkAAAAABgb/AAAAEAf5rsAXXQPSs836ADc3NzdHUklCAAAAAgAAAAAAAADWAAAAFQEABwACAgEBB+oLHgYAAAADAAAASAMAAAAACQAAAAAGAAAAAAAAAAAAAAAAAAAAAAAAAwAAAAMAAAAA/////wJp+yABsuAgMAJ5PWABwiJgAAehIAAHoSBAAAAAPQQAAAALAQgEAGsAAAABAAAAEgEAAAAAAP8AAAAAAAEAHgfqDAEGAAABAAAAAAECAQAAAAb/AAAAAAAAABUFAAAACQAAQoX//wAAAAIHAAAAAAYG/wAAAA0HPlSiQAdo0Bg3Nzc3")!

    /// Real response: gec00, run 2026-11-30 12Z, f000, surface height at 37.0 N, 30.0 / 30.5 / 31.0 E.
    static let surfaceHeightSample = Data(base64Encoded: "R1JJQgAAAAIAAAAAAAAAuwAAABUBAAcAAgIBAQfqCx4MAAAAAwAAAEgDAAAAAAMAAAAABgAAAAAAAAAAAAAAAAAAAAAAAAMAAAABAAAAAP////8CNJNAAcnDgDACNJNAAdkFwAAHoSAAB6EgQAAAACUEAAAAAQMFBABrAAAAAQAAAAABAAAAAAD/AAAAAAABAB4AAAAVBQAAAAMAAEavV1cABAACDQAAAAAGBv8AAAAKB/izDkAANzc3Nw==")!

    // MARK: - Synthetic GRIB2

    struct Quantity {
        var category: Int
        var number: Int
        var surfaceType: Int
        var surfaceValue: Int
        /// nil = instantaneous (4.1); otherwise 4.11 with this statistic.
        var statistic: Int?

        static let surfaceHeight = Quantity(category: 3, number: 5, surfaceType: 1, surfaceValue: 0)
        static let temperature2m = Quantity(category: 0, number: 0, surfaceType: 103, surfaceValue: 2)
        static let temperature850 = Quantity(category: 0, number: 0, surfaceType: 100, surfaceValue: 85_000)
        static let skinTemperature = Quantity(category: 0, number: 0, surfaceType: 1, surfaceValue: 0)
        static let maximum2m = Quantity(category: 0, number: 4, surfaceType: 103, surfaceValue: 2, statistic: 2)
        static let minimum2m = Quantity(category: 0, number: 5, surfaceType: 103, surfaceValue: 2, statistic: 3)
        static let precipitation = Quantity(category: 1, number: 8, surfaceType: 1, surfaceValue: 0, statistic: 1)
        static let humidity2m = Quantity(category: 1, number: 1, surfaceType: 103, surfaceValue: 2)
        static let humidity850 = Quantity(category: 1, number: 1, surfaceType: 100, surfaceValue: 85_000)
        static let windU10m = Quantity(category: 2, number: 2, surfaceType: 103, surfaceValue: 10)
        static let windV10m = Quantity(category: 2, number: 3, surfaceType: 103, surfaceValue: 10)
        static let windU850 = Quantity(category: 2, number: 2, surfaceType: 100, surfaceValue: 85_000)
        static let seaLevelPressure = Quantity(category: 3, number: 1, surfaceType: 101, surfaceValue: 0)
        static let surfacePressure = Quantity(category: 3, number: 0, surfaceType: 1, surfaceValue: 0)
        /// NCEP's local "categorical snow", averaged over the window (statistic 0).
        static let snowShare = Quantity(category: 1, number: 195, surfaceType: 1, surfaceValue: 0, statistic: 0)
        static let snowDepth = Quantity(category: 1, number: 11, surfaceType: 1, surfaceValue: 0)
    }

    /// One message on a single row of points starting at 41.0 N, 29.0 E, spacing 0.5°.
    static func message(_ quantity: Quantity, run: Date, member: Int, hour: Int, values: [Double?]) -> Data {
        func int(_ value: Int, _ bytes: Int) -> [UInt8] {
            (0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        func time(_ date: Date) -> [UInt8] {
            let c = Calendar.utc.dateComponents([.year, .month, .day, .hour], from: date)
            return int(c.year!, 2) + [UInt8(c.month!), UInt8(c.day!), UInt8(c.hour!), 0, 0]
        }
        func section(_ number: UInt8, _ body: [UInt8]) -> [UInt8] { int(body.count + 5, 4) + [number] + body }

        let identification = section(1, int(7, 2) + int(2, 2) + [2, 1, 1] + time(run) + [0, 1])
        var grid: [UInt8] = [0] + int(values.count, 4) + [0, 0] + int(0, 2)
        grid += [6] + [UInt8](repeating: 0, count: 15)
        grid += int(values.count, 4) + int(1, 4) + int(0, 4) + int(0xFFFF_FFFF, 4)
        grid += int(41_000_000, 4) + int(29_000_000, 4) + [48] + int(41_000_000, 4)
        grid += int(29_000_000 + (values.count - 1) * 500_000, 4) + int(500_000, 4) + int(500_000, 4) + [64]

        let windowed = quantity.statistic != nil
        var product: [UInt8] = int(0, 2) + int(windowed ? 11 : 1, 2)
        product += [UInt8(quantity.category), UInt8(quantity.number), 4, 0, 0, 0, 0, 0, 1]
        product += int(windowed ? hour - 6 : hour, 4)
        product += [UInt8(quantity.surfaceType), 0] + int(quantity.surfaceValue, 4) + [255, 0] + int(0xFFFF_FFFF, 4)
        product += [member == 0 ? 1 : 3, UInt8(member), 30]
        if let statistic = quantity.statistic {
            product += time(run.addingTimeInterval(Double(hour) * 3600)) + [1] + int(0, 4)
            product += [UInt8(statistic), 2, 1] + int(6, 4) + [255] + int(0, 4)
        }

        // Simple packing with two decimals and 16 bits.
        let present = values.compactMap { $0 }
        let reference = Float(((present.min() ?? 0) * 100).rounded())
        let packed = present.map { Int(($0 * 100).rounded()) - Int(reference) }
        let packing = section(5, int(present.count, 4) + int(0, 2) + int(Int(reference.bitPattern), 4)
            + int(0, 2) + int(2, 2) + [16, 0])
        var bitmapBody: [UInt8] = [255]
        if present.count != values.count {
            var bits = [UInt8](repeating: 0, count: (values.count + 7) / 8)
            for (i, value) in values.enumerated() where value != nil { bits[i / 8] |= 0x80 >> UInt8(i % 8) }
            bitmapBody = [0] + bits
        }
        let body = identification + section(3, grid) + section(4, product) + packing
            + section(6, bitmapBody) + section(7, packed.flatMap { int($0, 2) })
        let total = 16 + body.count + 4
        return Data(Array("GRIB".utf8) + [0, 0, 0, 2] + int(total, 8) + body + Array("7777".utf8))
    }

    /// What the filter returns for one member and hour; temperatures given in kelvin, as GRIB does.
    /// With several points, each one further east is 1 K warmer.
    /// `extras` adds what the filter returns since wind, humidity, pressure and snow were requested (units as in GRIB:
    /// Pa, m/s, %, m), including the 850 hPa wind and humidity messages that come along and must be ignored.
    static func response(run: Date, member: Int, hour: Int, kelvin: Double = 283.15, precipitation: Double = 0,
                         points: Int = 1, extras: Bool = false) -> Data {
        func row(_ quantity: Quantity, _ value: Double, step: Double) -> Data {
            message(quantity, run: run, member: member, hour: hour,
                    values: (0..<points).map { value + Double($0) * step })
        }
        let base = row(.temperature850, kelvin - 12, step: 1) + row(.temperature2m, kelvin, step: 1)
            + row(.maximum2m, kelvin + 1, step: 1) + row(.minimum2m, kelvin - 1, step: 1)
            + row(.precipitation, precipitation, step: 0)
        guard extras else { return base }
        return base + row(.humidity2m, 80, step: 1) + row(.humidity850, 60, step: 0) + row(.windU10m, 3, step: 0)
            + row(.windV10m, -4, step: 0) + row(.windU850, 20, step: 0) + row(.seaLevelPressure, 101_300, step: 10)
            + row(.surfacePressure, 99_000, step: 0) + row(.snowShare, 0.25, step: 0) + row(.snowDepth, 0.05, step: 0)
    }

    /// The surface-height file of a run. Heights must lie within 655 m of each other (16-bit test packing).
    static func terrain(run: Date, heights: [Double]) -> HTTPResponse {
        HTTPResponse(data: message(.surfaceHeight, run: run, member: 0, hour: 0, values: heights), statusCode: 200)
    }

    // MARK: - Normalised forecasts

    /// A forecast whose values come from `value(variable, stepIndex, member)`; nil = missing.
    static func forecast(run: Date = utc(2026, 11, 30), days: Int = 4, members: Int = 31,
                         value: (ForecastVariable, Int, Int) -> Double?) -> EnsembleForecast {
        var series: [ForecastVariable: [EnsembleStep]] = [:]
        for variable in ForecastVariable.allCases {
            series[variable] = (0..<days * 4).map { index in
                let end = run.addingTimeInterval(Double(index + 1) * 6 * 3600)
                var values: [Int: Double] = [:]
                for member in 0..<members { values[member] = value(variable, index, member) }
                return EnsembleStep(validTime: end, windowStart: variable.isWindowed ? end.addingTimeInterval(-6 * 3600) : nil,
                                    values: values)
            }
        }
        return EnsembleForecast(model: .gfsEnsemble, selection: RunSelection(run: ForecastRun(referenceTime: run)),
                                requested: istanbul, gridPoint: Coordinate(latitude: 41, longitude: 29),
                                gridSpacingDegrees: 0.5, expectedMembers: members, horizonHours: days * 24,
                                series: series, retrievedAt: run.addingTimeInterval(6 * 3600))
    }
}

/// Answers by URL and remembers what was asked.
final class RoutedHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URL] = []
    var route: @Sendable (URL) throws -> HTTPResponse

    init(_ route: @escaping @Sendable (URL) throws -> HTTPResponse) { self.route = route }

    var requests: [URL] { lock.withLock { log } }

    func get(_ url: URL) async throws -> HTTPResponse {
        lock.withLock { log.append(url) }
        return try route(url)
    }
}
