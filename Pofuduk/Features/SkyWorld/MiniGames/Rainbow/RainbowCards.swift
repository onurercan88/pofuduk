import SwiftUI
import PofudukCore

/// Before the storm: the whole rainbow, its colours in order, and the rules.
struct RainbowIntroCard: View {
    let viewModel: RainbowViewModel
    let audio: GameAudioManager
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyGame.rainbowRescue.title).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            Text("Mod: \(viewModel.difficulty.title)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            RainbowArch(repaired: RainbowStage.allCases.count)
                .frame(height: 90)
                .accessibilityHidden(true)
            Group {
                if audio.captionLines.contains(SkyWorldTexts.rainbowStory) {
                    WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
                } else {
                    Text(SkyWorldTexts.rainbowStory)
                }
            }
            .font(PofudukFont.body)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("rainbow-story")
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SkyWorldTexts.rainbowRules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if let goal = SkyScoreGoal.goal(for: .rainbowRescue, difficulty: viewModel.difficulty) {
                    Label(SkyWorldTexts.goalRule(goal), systemImage: "target").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
            }
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("rainbow-start")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("rainbow-quit")
        }
        .onAppear { viewModel.tellStory() }
    }
}

/// The end of the rescue: what Pofuduk says, the numbers, anything new that was earned, one small fact about rainbows.
struct RainbowResultCard: View {
    let viewModel: RainbowViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    let onExit: () -> Void

    var body: some View {
        let result = viewModel.result
        WeatherAdventureCard {
            Text(result?.completed == true ? "Gökkuşağı kurtuldu!" : "Güzel deneme!")
                .font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            if result?.completed == true {
                RainbowArch(repaired: RainbowStage.allCases.count, time: reducesMotion ? 0 : viewModel.clockNow)
                    .frame(height: 90)
                    .accessibilityHidden(true)
            }
            WeatherAdventureSpokenText(sentences: viewModel.resultLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("rainbow-score")
                Text("Onarılan parça: \(viewModel.engine.solved) / \(RainbowStage.allCases.count)")
                if let reward = viewModel.reward {
                    SkyRewardLines(reward: reward, best: max(viewModel.bestBefore, result?.score ?? 0), idPrefix: "rainbow", result: result)
                }
            }
            .font(PofudukFont.body)
            SkyInfoCardBox(card: viewModel.infoCard)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("rainbow-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("rainbow-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rainbow-result")
    }
}
