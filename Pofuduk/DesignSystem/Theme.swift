import SwiftUI
import PofudukCore

/// Pofuduk design tokens. All colours adapt to light/dark mode.
enum PofudukColor {
    static let ink = Color(light: .init(red: 0.17, green: 0.19, blue: 0.33), dark: .init(red: 0.95, green: 0.95, blue: 1.0))
    /// Text on `ink`- and `accent`-filled surfaces (always high contrast). A `.borderedProminent` button needs it on its
    /// label: its own white is 2.2:1 on the pale accent of the dark look.
    static let inkInverse = Color(light: .white, dark: .init(red: 0.10, green: 0.11, blue: 0.20))
    static let inkSecondary = Color(light: .init(red: 0.36, green: 0.38, blue: 0.52), dark: .init(red: 0.78, green: 0.80, blue: 0.90))
    /// Card surfaces. Used instead of system materials so they follow the night-theme palette switch
    /// (materials kept a light look under the override and failed the contrast audit).
    static let surface = Color(light: .white.opacity(0.72), dark: .init(red: 0.16, green: 0.17, blue: 0.27).opacity(0.82))
    static let surfaceStrong = Color(light: .white.opacity(0.94), dark: .init(red: 0.13, green: 0.14, blue: 0.23).opacity(0.96))
    static let surfaceStroke = Color(light: .white.opacity(0.9), dark: .white.opacity(0.12))
    /// The accent on shapes that stay white in the dark look too, where `accent` turns pale. ≈ 5.9:1 on white (WCAG AA
    /// for small text); found by the accessibility audit.
    static let accentOnWhite = Color(red: 0.36, green: 0.32, blue: 0.82)
    static let accent = Color(light: accentOnWhite, dark: .init(red: 0.67, green: 0.64, blue: 1.0))
    private static let highlightLight = Color(red: 1.0, green: 0.86, blue: 0.45)
    private static let highlightDark = Color(red: 0.98, green: 0.80, blue: 0.35)
    static let highlight = Color(light: highlightLight, dark: highlightDark)
    /// Behind the word Pofuduk is saying. Fainter in the dark look: the pale `ink` on it has to stay readable, on
    /// `surface` too.
    static let spokenWord = Color(light: highlightLight.opacity(0.55), dark: highlightDark.opacity(0.35))

    // Weather symbols: dark enough to read on the light cards, light enough on the dark ones.
    static let iconCloud = Color(light: .init(red: 0.50, green: 0.55, blue: 0.71), dark: .init(red: 0.86, green: 0.88, blue: 0.96))
    static let iconRain = Color(light: .init(red: 0.14, green: 0.43, blue: 0.89), dark: .init(red: 0.45, green: 0.70, blue: 1.0))
    static let iconSnow = Color(light: .init(red: 0.03, green: 0.52, blue: 0.80), dark: .init(red: 0.62, green: 0.89, blue: 1.0))
    static let iconSun = Color(light: .init(red: 0.93, green: 0.57, blue: 0.0), dark: .init(red: 1.0, green: 0.81, blue: 0.25))

    // Character palette
    static let cloudTop = Color(red: 1.0, green: 1.0, blue: 1.0)
    static let cloudBottom = Color(red: 0.86, green: 0.88, blue: 1.0)
    static let cloudShade = Color(red: 0.74, green: 0.76, blue: 0.96)
    static let eye = Color(red: 0.16, green: 0.17, blue: 0.32)
    static let cheek = Color(red: 1.0, green: 0.62, blue: 0.70)
    static let mouth = Color(red: 0.55, green: 0.22, blue: 0.32)

    static func warning(_ level: WarningLevel) -> Color {
        switch level {
        case .green: return .green
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        }
    }
}

enum PofudukGradient {
    static func background(for theme: WeatherTheme, scheme: ColorScheme) -> LinearGradient {
        LinearGradient(colors: colors(for: theme, scheme: scheme), startPoint: .top, endPoint: .bottom)
    }

    /// Top and bottom colour of the background (used by the contrast tests too).
    static func colors(for theme: WeatherTheme, scheme: ColorScheme) -> [Color] {
        let dark = scheme == .dark
        let colors: [Color]
        switch theme {
        case .sunny:
            colors = dark ? [rgb(0.16, 0.18, 0.38), rgb(0.36, 0.26, 0.42)] : [rgb(1.0, 0.89, 0.70), rgb(0.80, 0.88, 1.0)]
        case .rainy:
            colors = dark ? [rgb(0.10, 0.14, 0.26), rgb(0.18, 0.24, 0.38)] : [rgb(0.74, 0.82, 0.95), rgb(0.86, 0.88, 0.97)]
        case .stormy:
            colors = dark ? [rgb(0.08, 0.08, 0.16), rgb(0.22, 0.18, 0.32)] : [rgb(0.58, 0.61, 0.75), rgb(0.76, 0.74, 0.86)]
        case .snowy:
            colors = dark ? [rgb(0.14, 0.18, 0.30), rgb(0.26, 0.30, 0.44)] : [rgb(0.88, 0.94, 1.0), rgb(0.97, 0.97, 1.0)]
        case .cloudy:
            colors = dark ? [rgb(0.14, 0.15, 0.24), rgb(0.24, 0.25, 0.36)] : [rgb(0.84, 0.86, 0.94), rgb(0.94, 0.92, 0.97)]
        case .windy:
            colors = dark ? [rgb(0.10, 0.18, 0.26), rgb(0.20, 0.30, 0.38)] : [rgb(0.76, 0.92, 0.94), rgb(0.88, 0.90, 1.0)]
        case .night:
            colors = [rgb(0.06, 0.07, 0.18), rgb(0.18, 0.16, 0.36)]
        }
        return colors
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
}

enum PofudukFont {
    static let title = Font.system(.title2, design: .rounded).weight(.bold)
    static let headline = Font.system(.headline, design: .rounded)
    static let body = Font.system(.body, design: .rounded)
    static let caption = Font.system(.caption, design: .rounded).weight(.medium)
}

extension Color {
    init(light: Color, dark: Color) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}

extension String {
    /// Turkish-aware first-letter capitalisation ("ılık" → "Ilık", "iyi" → "İyi").
    var sentenceCased: String {
        guard let first else { return self }
        return String(first).uppercased(with: Locale(identifier: "tr_TR")) + dropFirst()
    }
}

extension WeatherCondition {
    func symbolName(isDay: Bool = true) -> String {
        switch self {
        case .clear: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .heavyRain: return "cloud.heavyrain.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .sleet: return "cloud.sleet.fill"
        case .hail: return "cloud.hail.fill"
        case .windy: return "wind"
        }
    }

    /// Colours of the symbol's layers: the cloud first, then what hangs on it (drops, flakes, sun, moon).
    func iconColors(isDay: Bool = true) -> (Color, Color, Color) {
        let cloud = PofudukColor.iconCloud
        switch self {
        case .clear: return isDay ? (PofudukColor.iconSun, PofudukColor.iconSun, PofudukColor.iconSun)
            : (PofudukColor.accent, PofudukColor.iconSun, PofudukColor.iconSun)
        case .partlyCloudy: return (cloud, isDay ? PofudukColor.iconSun : PofudukColor.accent, cloud)
        case .cloudy, .fog, .windy: return (cloud, cloud, cloud)
        case .drizzle, .rain, .heavyRain, .thunderstorm: return (cloud, PofudukColor.iconRain, PofudukColor.iconRain)
        case .snow, .sleet, .hail: return (cloud, PofudukColor.iconSnow, PofudukColor.iconSnow)
        }
    }
}

/// A weather symbol that can be read on the light cards. Apple's multicolour symbols paint clouds and snow
/// white, which disappears on white (phone screenshot: "Yarın · Karlı" with next to nothing beside it).
struct WeatherIcon: View {
    let condition: WeatherCondition
    var isDay = true

    var body: some View {
        let colors = condition.iconColors(isDay: isDay)
        Image(systemName: condition.symbolName(isDay: isDay))
            .symbolRenderingMode(.palette)
            .foregroundStyle(colors.0, colors.1, colors.2)
    }
}
