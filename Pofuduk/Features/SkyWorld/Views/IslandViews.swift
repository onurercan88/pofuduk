import SwiftUI
import PofudukCore

/// The five islands as a list: always there, so the world works without 3D, without a finger on the islands, and with VoiceOver.
struct IslandListView: View {
    let viewModel: SkyWorldViewModel
    @ScaledMetric(relativeTo: .headline) private var rowWidth: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(SkyWorldTexts.listTitle)
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(PofudukColor.surfaceStrong, in: Capsule())
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.islands) { info in
                        Button { viewModel.select(info.island) } label: { row(info) }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(info.spokenSummary)
                            .accessibilityHint("Adayı seçmek için çift dokun.")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("island-\(info.island.rawValue)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)   // every card as tall as the tallest
                .padding(.vertical, 2)
            }
            // Dragged cards run to the screen's edges, not to a line inside the square's margin.
            .scrollClipDisabled()
        }
    }

    private func row(_ info: IslandInfo) -> some View {
        VStack(spacing: 4) {
            Image(systemName: SkyWorldPalette.symbol(info.island))
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(SkyWorldPalette.accent(info.island))
            Text(info.island.name)
                .font(PofudukFont.headline)
                .multilineTextAlignment(.center)
            Text(info.isPlayable ? (info.bestScore > 0 ? "\(SkyWorldTexts.bestScoreLabel): \(info.bestScore)" : SkyWorldTexts.noScoreYet) : "Çok yakında")
                .font(PofudukFont.caption)
                .foregroundStyle(PofudukColor.inkSecondary)
            if info.hasBadge {
                Label("Rozet", systemImage: "checkmark.seal.fill").font(PofudukFont.caption)
            }
        }
        .foregroundStyle(PofudukColor.ink)
        .padding(10)
        .frame(width: min(rowWidth, 280), alignment: .center)
        .frame(minHeight: 96, maxHeight: .infinity)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The chosen island: its name, a short description, the best score and "Oyna".
struct IslandCardView: View {
    let info: IslandInfo
    let viewModel: SkyWorldViewModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: SkyWorldPalette.symbol(info.island))
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(SkyWorldPalette.accent(info.island))
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.island.name).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
                    Text(info.game.title).font(PofudukFont.headline)
                }
                Spacer(minLength: 0)
            }
            Text("\(info.island.atmosphere) \(info.game.summary)")
                .font(PofudukFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Label("\(SkyWorldTexts.bestScoreLabel): \(info.bestScore > 0 ? String(info.bestScore) : SkyWorldTexts.noScoreYet)", systemImage: "trophy.fill")
                Spacer(minLength: 0)
                Text("Mod: \(viewModel.progress.difficulty.title)")
            }
            .font(PofudukFont.caption)
            .foregroundStyle(PofudukColor.inkSecondary)
            if !info.isPlayable {
                Text("Bu oyun çok yakında burada olacak.").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            buttons {
                WeatherAdventureButton(title: "Meydana dön", prominent: false) { viewModel.backToSquare() }
                    .accessibilityIdentifier("island-back")
                WeatherAdventureButton(title: SkyWorldTexts.playButton) { viewModel.play() }
                    .accessibilityIdentifier("island-play")
            }
        }
        .foregroundStyle(PofudukColor.ink)
        .padding(14)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("island-card")
    }
}
