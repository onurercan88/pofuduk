import SwiftUI
import PofudukCore

/// The world drawn flat, for devices that cannot (or players who would rather not) draw 3D. The islands sit where the
/// 3D camera would show them, so the two look alike; the islands are buttons, and the list below always works too.
struct SkyWorldFlatView: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let aspect = Float(size.width / max(1, size.height))
            ZStack {
                LinearGradient(colors: [Color(red: 0.62, green: 0.78, blue: 0.98), Color(red: 0.93, green: 0.90, blue: 1.0)], startPoint: .top, endPoint: .bottom)
                ForEach(SkyWorldLayout.placements, id: \.island) { placement in
                    if let p = SkyCameraPlan.overview.project(placement.position, aspect: aspect) {
                        island(placement.island, at: point(p.x, p.y, size), radius: CGFloat(placement.radius * p.size) * size.height / 2)
                    }
                }
                if let p = SkyCameraPlan.overview.project(SkyVec3(0, 0.9, 0), aspect: aspect) {
                    let radius = CGFloat(SkyWorldLayout.squareRadius * p.size) * size.height / 2
                    let center = point(p.x, p.y, size)
                    Ellipse().fill(Color.white).frame(width: radius * 2.4, height: radius * 0.7).position(x: center.x, y: center.y + radius * 0.7)
                    CharacterFigure(appearance: CharacterAppearance(mood: .happy, theme: .cloudy), time: viewModel.reducesMotion ? CharacterFigure.stillTime : 1,
                                    accessories: viewModel.outfit)
                        .sized(radius * 2)
                        .position(center)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func point(_ x: Float, _ y: Float, _ size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat((x + 1) / 2) * size.width, y: CGFloat((1 - y) / 2) * size.height)
    }

    private func island(_ island: SkyIsland, at center: CGPoint, radius: CGFloat) -> some View {
        let selected = viewModel.selection.selected == island
        let diameter = max(54, radius * 2)
        return Button { viewModel.select(island) } label: {
            VStack(spacing: 2) {
                ZStack {
                    Ellipse().fill(Color(SkyWorldPalette.ground(island)))
                    Ellipse().stroke(selected ? PofudukColor.accent : Color.white.opacity(0.8), lineWidth: selected ? 5 : 2)
                    Image(systemName: SkyWorldPalette.symbol(island))
                        .font(.system(size: diameter * 0.34, weight: .semibold))
                        .foregroundStyle(SkyWorldPalette.accent(island))
                }
                .frame(width: diameter, height: diameter * 0.7)
                Text(island.name)
                    .font(PofudukFont.caption)
                    .foregroundStyle(PofudukColor.ink)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(PofudukColor.surfaceStrong, in: Capsule())
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // the islands float close to each other
        .position(x: center.x, y: center.y + 11)      // the island itself stays where the 3D one is
        .accessibilityLabel(island.name)
        .accessibilityIdentifier("flat-island-\(island.rawValue)")
    }
}
