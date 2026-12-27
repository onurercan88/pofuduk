import SwiftUI
import PofudukCore

/// The palette the shared character files (`Pofuduk/Character`) use. Dark values of the iPhone's `Theme.swift`:
/// the watch is always dark, so no light/dark pairs and no UIKit.
enum PofudukColor {
    static let inkSecondary = Color(red: 0.78, green: 0.80, blue: 0.90)
    static let accent = Color(red: 0.67, green: 0.64, blue: 1.0)
    /// On his bubbles, which are white here too.
    static let accentOnWhite = Color(red: 0.36, green: 0.32, blue: 0.82)
    static let highlight = Color(red: 0.98, green: 0.80, blue: 0.35)

    // Character palette (same as the iPhone's)
    static let cloudTop = Color(red: 1.0, green: 1.0, blue: 1.0)
    static let cloudBottom = Color(red: 0.86, green: 0.88, blue: 1.0)
    static let cloudShade = Color(red: 0.74, green: 0.76, blue: 0.96)
    static let eye = Color(red: 0.16, green: 0.17, blue: 0.32)
    static let cheek = Color(red: 1.0, green: 0.62, blue: 0.70)
    static let mouth = Color(red: 0.55, green: 0.22, blue: 0.32)
}

enum WatchBackground {
    /// The iPhone's dark-mode background colours per weather look.
    static func gradient(for theme: WeatherTheme) -> LinearGradient {
        let colors: [Color]
        switch theme {
        case .sunny: colors = [rgb(0.16, 0.18, 0.38), rgb(0.36, 0.26, 0.42)]
        case .rainy: colors = [rgb(0.10, 0.14, 0.26), rgb(0.18, 0.24, 0.38)]
        case .stormy: colors = [rgb(0.08, 0.08, 0.16), rgb(0.22, 0.18, 0.32)]
        case .snowy: colors = [rgb(0.14, 0.18, 0.30), rgb(0.26, 0.30, 0.44)]
        case .cloudy: colors = [rgb(0.14, 0.15, 0.24), rgb(0.24, 0.25, 0.36)]
        case .windy: colors = [rgb(0.10, 0.18, 0.26), rgb(0.20, 0.30, 0.38)]
        case .night: colors = [rgb(0.06, 0.07, 0.18), rgb(0.18, 0.16, 0.36)]
        }
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
}
