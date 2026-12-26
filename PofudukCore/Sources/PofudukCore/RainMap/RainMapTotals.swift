import Foundation

/// "Toplam yağış" under the rain map: the rain (millimetres) and snow (centimetres) that the hourly forecast of one
/// place adds up to over a window of hours. Same rules and wording as the Android app (`RainMapTotals.kt`).
///
/// It is the place's own forecast (Apple Weather / Open-Meteo), not a reading of the map, which comes from another model:
/// the two can differ a little.
public enum RainMapTotals {
    /// Open-Meteo's own ratio: 7 cm of fresh snow hold 10 mm of water. Real snow varies a lot, so the text says "yaklaşık".
    public static let snowCmPerMm = 0.7

    /// Below this a window counts as dry (the same 0.1 mm that makes an hour wet everywhere else).
    public static let minMm = 0.1

    /// `rainMm` of rain (sleet and mixed hours included), `snowCm` of snow.
    public struct Amount: Equatable, Sendable {
        public var rainMm: Double
        public var snowCm: Double

        public init(rainMm: Double, snowCm: Double) {
            self.rainMm = rainMm
            self.snowCm = snowCm
        }

        public var hasRain: Bool { rainMm >= RainMapTotals.minMm }
        public var hasSnow: Bool { snowCm >= RainMapTotals.minMm * RainMapTotals.snowCmPerMm }
        public var isDry: Bool { !hasRain && !hasSnow }
    }

    /// What falls in the hours that begin in `from` up to, not including, `until`. A snow hour counts as snow (its
    /// water times `snowCmPerMm` is its depth in cm); every other hour with an amount counts as rain, sleet too.
    /// Hours without an amount add nothing.
    public static func total(_ hours: [HourlyForecast], from: Date, until: Date) -> Amount {
        var rain = 0.0
        var snowMm = 0.0
        for hour in hours where hour.time >= from && hour.time < until {
            guard let mm = hour.precipitationMm, mm.isFinite, mm > 0 else { continue }
            if hour.condition == .snow { snowMm += mm } else { rain += mm }
        }
        return Amount(rainMm: rain, snowCm: snowMm * snowCmPerMm)
    }

    /// The hours the totals add up, from the running hour (the first frame) to the end of the shown one: "up to the
    /// hour on the slider" (`wholeMap` false) or all the hours of the map. Nil without frames.
    public static func window(frameStarts: [Date], shownIndex: Int, wholeMap: Bool) -> (from: Date, until: Date)? {
        guard let first = frameStarts.first else { return nil }
        let last = wholeMap ? frameStarts.count - 1 : min(max(shownIndex, 0), frameStarts.count - 1)
        return (first, frameStarts[last].addingTimeInterval(3600))
    }

    /// What is left of a period: a place's forecast has no hours before the running one. Nil when it is over (the
    /// screen stayed open): "no rain expected" would be wrong.
    public static func window(of period: RainMapFrame, now: Date) -> (from: Date, until: Date)? {
        let running = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        return running < period.end ? (max(period.start, running), period.end) : nil
    }

    /// One line per kind of precipitation, rain first: "Yaklaşık 4 mm yağmur", "Yaklaşık 3 cm kar"; one line when dry.
    public static func lines(_ amount: Amount) -> [String] {
        if amount.isDry { return ["Yağış beklenmiyor"] }
        var lines: [String] = []
        if amount.hasRain { lines.append(rainText(amount.rainMm)) }
        if amount.hasSnow { lines.append(snowText(amount.snowCm)) }
        return lines
    }

    /// The lines as one sentence for the screen reader, units spelled out (a voice reads "mm" and "cm" badly).
    public static func spoken(_ amount: Amount) -> String {
        if amount.isDry { return "yağış beklenmiyor" }
        var parts: [String] = []
        if amount.hasRain {
            parts.append(amount.rainMm < 1 ? "1 milimetreden az yağmur" : "yaklaşık \(millimetres(amount.rainMm)) milimetre yağmur")
        }
        if amount.hasSnow {
            parts.append(amount.snowCm < 1 ? "1 santimetreden az kar" : "yaklaşık \(whole(amount.snowCm)) santimetre kar")
        }
        return parts.joined(separator: ", ")
    }

    public static func rainText(_ mm: Double) -> String {
        mm < 1 ? "1 mm'den az yağmur" : "Yaklaşık \(millimetres(mm)) mm yağmur"
    }

    public static func snowText(_ cm: Double) -> String {
        cm < 1 ? "1 cm'den az kar" : "Yaklaşık \(whole(cm)) cm kar"
    }

    /// Rounded to a whole number; a made-up huge value from the network must not crash the conversion.
    private static func whole(_ value: Double) -> Int { Int(min(value, 1_000_000).rounded()) }

    /// Whole numbers from 10 mm on, one decimal below it with a comma and no needless ",0": "2,4", "3", "12".
    private static func millimetres(_ mm: Double) -> String {
        if mm >= 10 { return String(whole(mm)) }
        let tenths = Int((mm * 10).rounded())
        let text = "\(tenths / 10),\(tenths % 10)"
        return text.hasSuffix(",0") ? String(text.dropLast(2)) : text
    }
}
