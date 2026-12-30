import XCTest
import SwiftUI
import PofudukCore
@testable import Pofuduk

/// Pofuduk in the scarves of a few clubs, on the light and the dark page of "Maç Günü". Writes the picture only when
/// POFUDUK_SAMPLE_DIR is set (CI).
@MainActor
final class ClubScarfRenderTests: XCTestCase {
    func testRenderScarves() throws {
        // Yellow, white, dark and one-colour clubs, one with three colours, and no colours at all.
        let scarves = [["#FFED00", "#00205B"], ["#A90432", "#FDB912"], ["#000000", "#FFFFFF"], ["#FFFFFF"], ["#0B1560"],
                       ["#A50044", "#004D98", "#EDBB00"], []].map { ClubScarf(colors: $0.compactMap(ClubColor.init(hex:))) }
        XCTAssertEqual(scarves.compactMap { $0 }.count, 6)
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: ScarfSheet(scarves: scarves, scheme: scheme))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            if let dir = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"], !dir.isEmpty, let png = image.pngData() {
                try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("club-scarves-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
    }
}

private struct ScarfSheet: View {
    let scarves: [ClubScarf?]
    let scheme: ColorScheme

    var body: some View {
        HStack(spacing: 24) {
            ForEach(scarves.indices, id: \.self) { index in
                CharacterFigure(appearance: CharacterAppearance(mood: .happy, theme: .cloudy), time: CharacterFigure.stillTime,
                                clubScarf: scarves[index])
                    .frame(width: 200, height: 200)
            }
        }
        .padding(24)
        .background(PofudukGradient.background(for: .cloudy, scheme: scheme))
    }
}
