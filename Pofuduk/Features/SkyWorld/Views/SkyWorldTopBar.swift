import SwiftUI
import PofudukCore

/// The top of the square: leave, the title, and the small buttons for stars, badges, tasks, the wardrobe and settings.
struct SkyWorldTopBar: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { viewModel.close() } label: {
                    Image(systemName: "house.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(PofudukColor.ink)
                        .frame(width: 44, height: 44)
                        .background(PofudukColor.surfaceStrong, in: Circle())
                }
                .accessibilityLabel(SkyWorldTexts.exitButton)
                .accessibilityIdentifier("sky-exit")
                Text(SkyWorldTexts.squareTitle)
                    .font(PofudukFont.headline)
                    .foregroundStyle(PofudukColor.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    // Not a capsule: at large text the title takes two lines and its corners would meet the curve.
                    .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { viewModel.sheet = .settings } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(PofudukColor.ink)
                        .frame(width: 44, height: 44)
                        .background(PofudukColor.surfaceStrong, in: Circle())
                }
                .accessibilityLabel(SkyWorldTexts.settingsTitle)
                .accessibilityIdentifier("sky-settings")
            }
            // All chips in view when they fit (the wardrobe one as an icon if need be); large text scrolls.
            ViewThatFits(in: .horizontal) {
                chips(wardrobe: "Kıyafet")
                chips(wardrobe: nil)
                ScrollView(.horizontal, showsIndicators: false) { chips(wardrobe: "Kıyafet") }
            }
        }
    }

    private func chips(wardrobe: String?) -> some View {
        let progress = viewModel.progress
        return HStack(spacing: 8) {
            pill("star.fill", "\(progress.totalStars)", label: "\(progress.totalStars) yıldız", id: "sky-stars") { viewModel.sheet = .badges }
            pill("arrow.up.circle.fill", "Seviye \(progress.level)",
                 label: "Seviye \(progress.level). Sonraki seviye \(viewModel.nextLevelAt) yıldızda.", id: "sky-level") { viewModel.sheet = .badges }
            pill("rosette", "\(progress.badges.count)/\(SkyBadge.allCases.count)",
                 label: "\(progress.badges.count) rozet, toplam \(SkyBadge.allCases.count)", id: "sky-badges") { viewModel.sheet = .badges }
            pill("checklist", "\(viewModel.dailyTasks.filter(\.isDone).count)/\(SkyDailyTask.allCases.count)",
                 label: "Bugünün mini görevleri", id: "sky-daily") { viewModel.sheet = .daily }
            pill("tshirt.fill", wardrobe, label: SkyWorldTexts.characterTitle, id: "sky-characters") { viewModel.sheet = .characters }
        }
    }

    private func pill(_ symbol: String, _ text: String?, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if let text { Text(text).monospacedDigit() }
            }
            .font(PofudukFont.caption)
            .foregroundStyle(PofudukColor.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(PofudukColor.surfaceStrong, in: Capsule())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
