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
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if viewModel.guidesByVoice {
                    Label(SkyWorldTexts.guideRule, systemImage: "ear").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if let goal = SkyScoreGoal.goal(for: .stormEscape, difficulty: viewModel.difficulty) {
                    Label(SkyWorldTexts.goalRule(goal), systemImage: "target").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
            }
            Text(SkyWorldTexts.stormDisclaimer).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("storm-start")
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
            WeatherAdventureSpokenText(sentences: viewModel.resultLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("storm-score")
                Text("Topladığın: \(viewModel.engine.stars) yıldız, \(viewModel.engine.suns) güneş")
                if let reward {
                    SkyRewardLines(reward: reward, best: max(viewModel.bestBefore, result?.score ?? 0), idPrefix: "storm", result: result)
                }
            }
            .font(PofudukFont.body)
            SkyInfoCardBox(card: viewModel.infoCard)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("storm-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("storm-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("storm-result")
    }
}
