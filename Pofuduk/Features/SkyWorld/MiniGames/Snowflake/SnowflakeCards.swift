import SwiftUI
import PofudukCore

/// The rules before the workshop.
struct SnowflakeIntroCard: View {
    let viewModel: SnowflakeViewModel
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyGame.snowflakeWorkshop.title).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            Text("Mod: \(viewModel.difficulty.title)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SkyWorldTexts.snowRules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if let goal = SkyScoreGoal.goal(for: .snowflakeWorkshop, difficulty: viewModel.difficulty) {
                    Label(SkyWorldTexts.goalRule(goal), systemImage: "target").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
            }
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("snow-start")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("snow-quit")
        }
    }
}

/// The end of the workshop: what Pofuduk says, the numbers, anything new that was earned, one small fact about snow.
struct SnowflakeResultCard: View {
    let viewModel: SnowflakeViewModel
    let audio: GameAudioManager
    let onExit: () -> Void

    var body: some View {
        let result = viewModel.result
        WeatherAdventureCard {
            Text(result?.completed == true ? "Atölye tamam!" : "Güzel deneme!")
                .font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureSpokenText(sentences: viewModel.resultLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("snow-score")
                Text("Tamamlanan kristal: \(viewModel.engine.solved) / \(SnowPuzzle.allCases.count)")
                if let reward = viewModel.reward {
                    SkyRewardLines(reward: reward, best: max(viewModel.bestBefore, result?.score ?? 0), idPrefix: "snow", result: result)
                }
            }
            .font(PofudukFont.body)
            SkyInfoCardBox(card: viewModel.infoCard)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("snow-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("snow-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("snow-result")
    }
}
