import SwiftUI
import PofudukCore

/// The rules before the journey.
struct WaterCycleIntroCard: View {
    let viewModel: WaterCycleViewModel
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyGame.waterCycle.title).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            Text("Mod: \(viewModel.difficulty.title)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SkyWorldTexts.waterRules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if let goal = SkyScoreGoal.goal(for: .waterCycle, difficulty: viewModel.difficulty) {
                    Label(SkyWorldTexts.goalRule(goal), systemImage: "target").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
            }
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("water-start")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("water-quit")
        }
    }
}

/// The end of the journey: what Pofuduk says, the numbers, anything new that was earned, one small fact about water.
struct WaterCycleResultCard: View {
    let viewModel: WaterCycleViewModel
    let audio: GameAudioManager
    let onExit: () -> Void

    var body: some View {
        let result = viewModel.result
        WeatherAdventureCard {
            Text(result?.completed == true ? "Döngü tamam!" : "Güzel deneme!")
                .font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureSpokenText(sentences: viewModel.resultLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("water-score")
                Text("İlk denemede doğru: \(viewModel.engine.firstTries) / \(WaterStage.allCases.count)")
                if let reward = viewModel.reward {
                    SkyRewardLines(reward: reward, best: max(viewModel.bestBefore, result?.score ?? 0), idPrefix: "water", result: result)
                }
            }
            .font(PofudukFont.body)
            SkyInfoCardBox(card: viewModel.infoCard)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("water-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("water-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("water-result")
    }
}
