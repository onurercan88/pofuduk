import XCTest
import SwiftUI
import PofudukCore
@testable import Pofuduk

/// The card about official warnings, in Turkey and abroad, in light and dark. Writes the picture only when POFUDUK_SAMPLE_DIR
/// is set (CI).
@MainActor
final class OfficialWarningCardRenderTests: XCTestCase {
    func testRenderCards() throws {
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: CardSheet(scheme: scheme))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            if let dir = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"], !dir.isEmpty, let png = image.pngData() {
                try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("check-warnings-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
    }
}

private struct CardSheet: View {
    let scheme: ColorScheme

    var body: some View {
        VStack(spacing: 20) {
            ForEach(OfficialWarningSource.allCases, id: \.self) { source in
                MGMStatusCard(availability: .unavailable(reason: source.reason, officialPage: source.page), source: source)
            }
        }
        .padding(20)
        .frame(width: 393)
        .background(PofudukGradient.background(for: .cloudy, scheme: scheme))
        .environment(\.colorScheme, scheme)
    }
}
