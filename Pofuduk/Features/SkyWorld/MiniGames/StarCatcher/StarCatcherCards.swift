import SwiftUI
import PofudukCore

/// The rules before the flight: how to steer, what to collect, what to stay away from.
struct StarCatcherIntroCard: View {
    let viewModel: StarCatcherViewModel
    let onExit: () -> Void

    var body: some View {
        WeatherAdventureCard {
            Text(SkyGame.starCatcher.title).font(PofudukFont.title).accessibilityAddTraits(.isHeader)
            Text("Mod: \(viewModel.difficulty.title)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(SkyWorldTexts.starRules, id: \.self) { rule in
                    Label(rule, systemImage: "checkmark.circle.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if !viewModel.difficulty.canLoseLives {
                    Label("Bu modda can kaybetmezsin; acele etme.", systemImage: "leaf.fill").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if viewModel.guidesByVoice {
                    Label(SkyWorldTexts.guideRule, systemImage: "ear").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
                if let goal = SkyScoreGoal.goal(for: .starCatcher, difficulty: viewModel.difficulty) {
                    Label(SkyWorldTexts.goalRule(goal), systemImage: "target").font(PofudukFont.body).labelStyle(SkyBulletStyle())
                }
            }
            WeatherAdventureButton(title: "Başla") { viewModel.begin() }.accessibilityIdentifier("star-start")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("star-quit")
        }
    }
}

/// The end of a flight: what Pofuduk says, the numbers, anything new that was earned, one small fact about the sun.
struct StarCatcherResultCard: View {
    let viewModel: StarCatcherViewModel
    let audio: GameAudioManager
    let onExit: () -> Void

    var body: some View {
        let result = viewModel.result
        WeatherAdventureCard {
            Text(result?.completed == true ? "Uçuş tamam!" : "Güzel deneme!")
                .font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureSpokenText(sentences: viewModel.resultLines, track: audio.track)
                .font(PofudukFont.body)
            VStack(spacing: 4) {
                Text("Puan: \(result?.score ?? 0)").font(PofudukFont.headline).accessibilityIdentifier("star-score")
                Text("Topladığın: \(viewModel.engine.stars) yıldız, \(viewModel.engine.suns) güneş parçacığı")
                if let reward = viewModel.reward {
                    SkyRewardLines(reward: reward, best: max(viewModel.bestBefore, result?.score ?? 0), idPrefix: "star", result: result)
                }
            }
            .font(PofudukFont.body)
            SkyInfoCardBox(card: viewModel.infoCard)
            WeatherAdventureButton(title: SkyWorldTexts.playAgain) { viewModel.restart() }.accessibilityIdentifier("star-again")
            WeatherAdventureButton(title: SkyWorldTexts.quit, prominent: false, action: onExit).accessibilityIdentifier("star-quit")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("star-result")
    }
}
