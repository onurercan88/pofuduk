import XCTest
import SwiftUI
import UIKit
import PofudukCore
@testable import Pofuduk

/// Text contrast on cards, computed exactly (WCAG 2.x, 4.5:1 for small text). Covers the long-range screen,
/// where the UI audit's contrast check can't be used (see HomeUITests).
@MainActor
final class ContrastTests: XCTestCase {
    private struct RGBA {
        var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat

        func over(_ below: RGBA) -> RGBA {
            RGBA(r: r * a + below.r * (1 - a), g: g * a + below.g * (1 - a), b: b * a + below.b * (1 - a), a: 1)
        }

        var luminance: CGFloat {
            func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
    }

    private func resolve(_ color: Color, _ style: UIUserInterfaceStyle) -> RGBA {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGBA(r: r, g: g, b: b, a: a)
    }

    private func ratio(_ first: RGBA, _ second: RGBA) -> CGFloat {
        (max(first.luminance, second.luminance) + 0.05) / (min(first.luminance, second.luminance) + 0.05)
    }

    /// The quiz: its day look (light and dark) and the night look of the final question.
    func testQuizColoursMeetContrast() {
        let texts = [("ink", PofudukColor.ink), ("inkSecondary", PofudukColor.inkSecondary), ("accent", PofudukColor.accent),
                     ("success", QuizColor.success), ("warning", QuizColor.warning), ("danger", QuizColor.danger)]
        let looks: [(WeatherTheme, ColorScheme, UIUserInterfaceStyle)] =
            [(.cloudy, .light, .light), (.cloudy, .dark, .dark), (.night, .dark, .dark)]
        for (theme, scheme, style) in looks {
            for background in PofudukGradient.colors(for: theme, scheme: scheme) {
                for (surfaceName, surface) in [("card", PofudukColor.surface), ("strong card", PofudukColor.surfaceStrong)] {
                    let card = resolve(surface, style).over(resolve(background, style))
                    for (name, color) in texts {
                        XCTAssertGreaterThanOrEqual(ratio(resolve(color, style), card), 4.5,
                                                    "\(name) on \(surfaceName), \(theme) \(scheme)")
                    }
                }
                // The question number and the points sit on the background itself.
                XCTAssertGreaterThanOrEqual(ratio(resolve(PofudukColor.ink, style), resolve(background, style)), 4.5)
            }
            // Every filled button in the app, not only the quiz's.
            XCTAssertGreaterThanOrEqual(ratio(resolve(PofudukColor.inkInverse, style), resolve(PofudukColor.accent, style)),
                                        4.5, "main button, \(scheme)")
        }
    }

    func testCardTextMeetsContrastOnTheLongRangeScreen() {
        // Guards the test itself: the two looks must really resolve to different colours.
        XCTAssertNotEqual(resolve(PofudukColor.ink, .light).r, resolve(PofudukColor.ink, .dark).r)

        let texts = [("ink", PofudukColor.ink), ("inkSecondary", PofudukColor.inkSecondary), ("accent", PofudukColor.accent)]
        for (scheme, style) in [(ColorScheme.light, UIUserInterfaceStyle.light), (.dark, .dark)] {
            for background in PofudukGradient.colors(for: .cloudy, scheme: scheme) {
                let card = resolve(PofudukColor.surface, style).over(resolve(background, style))
                for (name, color) in texts {
                    XCTAssertGreaterThanOrEqual(ratio(resolve(color, style), card), 4.5, "\(name), \(scheme)")
                }
            }
        }
    }
}
