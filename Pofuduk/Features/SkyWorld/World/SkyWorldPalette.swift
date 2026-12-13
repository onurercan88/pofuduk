import SwiftUI
import UIKit
import PofudukCore

/// Soft pastel colours of the Sky World (3D parts as `UIColor`, screens as `Color`).
enum SkyWorldPalette {
    static func ui(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    static let skyTop = ui(0.55, 0.72, 0.97)
    static let skyHorizon = ui(0.95, 0.90, 1.0)
    static let cloudWhite = ui(0.99, 0.98, 1.0)
    static let cloudPink = ui(1.0, 0.90, 0.95)
    static let cheek = ui(1.0, 0.62, 0.70)
    static let eye = ui(0.16, 0.17, 0.32)
    static let mouth = ui(0.55, 0.22, 0.32)
    static let rock = ui(0.66, 0.60, 0.72)
    static let rockDark = ui(0.52, 0.47, 0.60)
    static let gold = ui(1.0, 0.82, 0.30)
    static let sunOrange = ui(1.0, 0.64, 0.22)

    /// Top surface colour of an island.
    static func ground(_ island: SkyIsland) -> UIColor {
        switch island {
        case .sun: return ui(0.99, 0.84, 0.45)
        case .rainforest: return ui(0.50, 0.80, 0.55)
        case .snow: return ui(0.93, 0.97, 1.0)
        case .storm: return ui(0.62, 0.55, 0.80)
        case .rainbow: return ui(0.95, 0.78, 0.93)
        }
    }

    /// Pofuduk's shadow: pale on the square's white cloud, the ground a shade darker on an island.
    static func shadow(on island: SkyIsland?) -> UIColor {
        guard let island else { return ui(0.74, 0.76, 0.90) }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        ground(island).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return ui(red * 0.8, green * 0.8, blue * 0.8)
    }

    /// The colour a screen uses for an island (list rows, cards, flat view).
    static func accent(_ island: SkyIsland) -> Color {
        switch island {
        case .sun: return Color(red: 0.97, green: 0.62, blue: 0.10)
        case .rainforest: return Color(red: 0.16, green: 0.58, blue: 0.36)
        case .snow: return Color(red: 0.12, green: 0.52, blue: 0.80)
        case .storm: return Color(red: 0.45, green: 0.32, blue: 0.80)
        case .rainbow: return Color(red: 0.84, green: 0.30, blue: 0.62)
        }
    }

    static func symbol(_ island: SkyIsland) -> String {
        switch island {
        case .sun: return "sun.max.fill"
        case .rainforest: return "cloud.rain.fill"
        case .snow: return "snowflake"
        case .storm: return "cloud.bolt.fill"
        case .rainbow: return "rainbow"
        }
    }

    static let rainbowBands: [UIColor] = [
        ui(0.96, 0.36, 0.40), ui(1.0, 0.62, 0.30), ui(1.0, 0.86, 0.35), ui(0.45, 0.80, 0.50),
        ui(0.35, 0.65, 0.95), ui(0.50, 0.45, 0.88), ui(0.78, 0.50, 0.90)
    ]
}
