import SwiftUI
import PofudukCore

// The pieces the island games' screens share.

extension CharacterFigure {
    /// The figure is drawn on a fixed 200-point grid: a plain frame would leave its face and accessories full size.
    func sized(_ size: CGFloat) -> some View {
        frame(width: 200, height: 200).scaleEffect(size / 200).frame(width: size, height: size)
    }
}

private struct SkyOutfitKey: EnvironmentKey {
    static let defaultValue: [SkyAccessory] = []
}

extension EnvironmentValues {
    /// What Pofuduk wears in the game on screen: the player's picks under the island's outfit.
    var skyOutfit: [SkyAccessory] {
        get { self[SkyOutfitKey.self] }
        set { self[SkyOutfitKey.self] = newValue }
    }
}

/// One rounded value in the bar above a game.
struct SkyHUDChip<Content: View>: View {
    let label: String
    let id: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 3) { content }
            .padding(.horizontal, 8)
            .frame(minHeight: 36)
            .background(PofudukColor.surfaceStrong, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }
}

/// The round pause button at the start of the bar. The bar stays on screen behind the cards, where there is nothing to pause.
struct SkyPauseButton: View {
    let id: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pause.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(PofudukColor.ink)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 44, height: 44)
                .background(PofudukColor.surfaceStrong, in: Circle())
        }
        // The system's own style would dim the disc as well.
        .buttonStyle(SquishButtonStyle())
        .disabled(!isEnabled)
        .accessibilityLabel("Duraklat")
        .accessibilityIdentifier(id)
    }
}

/// How far the game has got, 0 ... 1. Its own light or dark strip: straight on the sky the bar can hardly be seen.
struct SkyProgressBar: View {
    let value: Double

    var body: some View {
        ProgressView(value: value)
            .tint(PofudukColor.accent)
            .background(PofudukColor.surfaceStrong, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// `idPrefix` names the buttons for the UI tests ("storm-resume", "star-quit").
struct SkyPauseCard: View {
    let idPrefix: String
    let onResume: () -> Void
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyWorldTexts.paused).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            WeatherAdventureButton(title: SkyWorldTexts.resume, action: onResume).accessibilityIdentifier("\(idPrefix)-resume")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("\(idPrefix)-quit")
        }
    }
}

/// What a finished round earned, line by line.
struct SkyRewardLines: View {
    let reward: SkyRewardOutcome
    /// The record to compare with, when this round did not beat it.
    let best: Int
    let idPrefix: String
    /// The round itself, for Usta's score goal.
    var result: SkyGameResult?

    var body: some View {
        // Every line in full, however long: the card scrolls when the screen is too short for them.
        Group {
            Text("Kazandığın yıldız: \(reward.starsEarned)").accessibilityIdentifier("\(idPrefix)-stars-earned")
            if reward.isNewBest { Text("Yeni en yüksek puan!").font(PofudukFont.headline) }
            else { Text("\(SkyWorldTexts.bestScoreLabel): \(best)") }
            if let result, let goal = SkyScoreGoal.goal(for: result.game, difficulty: result.difficulty) {
                if result.score >= goal { Label(SkyWorldTexts.goalReachedLine, systemImage: "target") }
                else { Text(SkyWorldTexts.goalRule(goal)) }
            }
            ForEach(reward.newBadges) { badge in Label("Yeni rozet: \(badge.name)", systemImage: badge.symbolName) }
            ForEach(reward.newAccessories) { item in Label("Yeni aksesuar: \(item.name)", systemImage: "sparkles") }
            if !reward.newAccessories.isEmpty { Text(SkyWorldTexts.wearHint).font(PofudukFont.caption) }
            if reward.leveledUp { Label("Seviye \(reward.levelAfter)!", systemImage: "arrow.up.circle.fill") }
            ForEach(reward.completedTasks) { task in Label("Görev tamam: \(task.title)", systemImage: "checkmark.seal.fill") }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The one small fact after a round.
struct SkyInfoCardBox: View {
    let card: SkyInfoCard

    var body: some View {
        VStack(spacing: 4) {
            // The whole fact, however long: the card scrolls when the screen is too short for it.
            Text(card.title).font(PofudukFont.headline).fixedSize(horizontal: false, vertical: true)
            Text(card.text).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(PofudukColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A rule on a game's intro card.
struct SkyBulletStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(PofudukColor.accent)
            // The cards centre their text; a rule that wraps reads better from the left.
            configuration.title.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }
}
