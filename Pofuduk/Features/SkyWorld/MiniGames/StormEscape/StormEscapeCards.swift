import SwiftUI
import PofudukCore

/// The rules before the round: how to steer, what to avoid, what to collect.
struct StormEscapeIntroCard: View {
    let viewModel: StormEscapeViewModel
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyGame.stormEscape.title).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            Text("Mod: \(viewModel.difficulty.title)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SkyWorldTexts.stormRules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(StormBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(StormBulletStyle())
                }
            }
            Text(SkyWorldTexts.stormDisclaimer).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("storm-start")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("storm-quit")
        }
    }
}

struct StormEscapePauseCard: View {
    let viewModel: StormEscapeViewModel
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyWorldTexts.paused).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            WeatherAdventureButton(title: SkyWorldTexts.resume) { viewModel.resume() }.accessibilityIdentifier("storm-resume")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("storm-quit")
        }
    }
}

/// The end of a round: what Pofuduk says, the numbers, anything new that was earned, one small fact.
struct StormEscapeResultCard: View {
    let viewModel: StormEscapeViewModel
    let audio: GameAudioManager
    let onExit: () -> Void

    var body: some View {
        let result = viewModel.result
        let reward = viewModel.reward
        WeatherAdventureCard {
            Text(result?.completed == true ? "Vadiyi geçtin!" : "Güzel deneme!")
                .font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("storm-score")
                Text("Topladığın: \(viewModel.engine.stars) yıldız, \(viewModel.engine.suns) güneş")
                if let reward {
                    Text("Kazandığın yıldız: \(reward.starsEarned)").accessibilityIdentifier("storm-stars-earned")
                    if reward.isNewBest { Text("Yeni en yüksek puan!").font(PofudukFont.headline) }
                    else { Text("\(SkyWorldTexts.bestScoreLabel): \(max(viewModel.bestBefore, result?.score ?? 0))") }
                    ForEach(reward.newBadges) { badge in Label("Yeni rozet: \(badge.name)", systemImage: badge.symbolName) }
                    ForEach(reward.newAccessories) { item in Label("Yeni aksesuar: \(item.name)", systemImage: "sparkles") }
                    if reward.leveledUp { Label("Seviye \(reward.levelAfter)!", systemImage: "arrow.up.circle.fill") }
                    ForEach(reward.completedTasks) { task in Label("Görev tamam: \(task.title)", systemImage: "checkmark.seal.fill") }
                }
            }
            .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text(viewModel.infoCard.title).font(PofudukFont.headline)
                Text(viewModel.infoCard.text).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(PofudukColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("storm-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("storm-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storm-result")
    }
}

private struct StormBulletStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(PofudukColor.accent)
            configuration.title.fixedSize(horizontal: false, vertical: true)
        }
    }
}
