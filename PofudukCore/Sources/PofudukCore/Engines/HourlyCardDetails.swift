import Foundation

/// The figures under the hours on the home screen: today's range, and humidity, wind and UV right now.
/// Rounded like everywhere else, so the card never differs from what Pofuduk says.
public struct HourlyCardDetails: Equatable, Sendable {
    /// "En düşük 8°" and "En yüksek 14°"; empty when the forecast does not say.
    public let range: [String]
    /// "Nem %72", "Rüzgâr 14 km/sa" and, when the source gives it, "UV 2".
    public let air: [String]
    /// The same in words for VoiceOver.
    public let accessibilityLabel: String

    public init(current: CurrentWeather, low: Double?, high: Double?) {
        let wind = Int(current.windSpeedKmh.rounded())
        let uv = current.uvIndex.map { Int($0.rounded()) }
        var figures = ["Nem %\(current.humidity)", "Rüzgâr \(wind) km/sa"]
        var said = "Nem yüzde \(current.humidity), rüzgâr saatte \(wind) kilometre"
        if let uv {
            figures.append("UV \(uv)")
            said += ", UV indeksi \(uv)"
        }
        air = figures
        if let low, let high {
            range = ["En düşük \(TurkishFormatting.shortTemperature(low))", "En yüksek \(TurkishFormatting.shortTemperature(high))"]
            accessibilityLabel = "En düşük \(TurkishFormatting.temperature(low)), en yüksek \(TurkishFormatting.temperature(high)). \(said)."
        } else {
            range = []
            accessibilityLabel = "\(said)."
        }
    }
}
