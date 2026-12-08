import SwiftUI
import PofudukCore

/// Start screen: Pofuduk's message and the rules.
struct WeatherAdventureReadyCard: View {
    let viewModel: WeatherAdventureViewModel

    var body: some View {
        WeatherAdventureCard {
            Text(WeatherAdventureTexts.title).font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureSpokenText(sentences: WeatherAdventureTexts.ready, track: viewModel.track)
                .font(PofudukFont.headline)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(WeatherAdventureTexts.rules, id: \.text) { rule in
                    Label {
                        Text(rule.text).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: rule.symbol).foregroundStyle(PofudukColor.accent)
                    }
                }
            }
            .font(.system(.subheadline, design: .rounded))
            .multilineTextAlignment(.leading)
            WeatherAdventureButton(title: WeatherAdventureTexts.startButton) { viewModel.play() }
            WeatherAdventureButton(title: WeatherAdventureTexts.homeButton, prominent: false) { viewModel.quit() }
        }
    }
}

struct WeatherAdventurePauseCard: View {
    let viewModel: WeatherAdventureViewModel

    var body: some View {
        WeatherAdventureCard {
            Text(WeatherAdventureTexts.pauseTitle).font(PofudukFont.title)
                .accessibilityAddTraits(.isHeader)
            WeatherAdventureButton(title: WeatherAdventureTexts.resumeButton) { viewModel.resume() }
            WeatherAdventureButton(title: WeatherAdventureTexts.quitButton, prominent: false) { viewModel.quit() }
        }
    }
}

struct WeatherAdventureResultCard: View {
    let viewModel: WeatherAdventureViewModel
    let result: WeatherAdventureResult

    var body: some View {
        WeatherAdventureCard {
            WeatherAdventureSpokenText(sentences: WeatherAdventureTexts.resultMessage(result.outcome),
                                       track: viewModel.track)
                .font(PofudukFont.headline)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 2) {
                Text("\(result.score)")
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                    .foregroundStyle(PofudukColor.accent)
                Text("Toplam puan").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("game-result-score")
            if result.isNewRecord { Badge(text: WeatherAdventureTexts.newRecord, systemImage: "trophy.fill") }
            VStack(spacing: 5) {
                row("Yıldız", "\(result.stars)")
                row("Güneş", "\(result.suns)")
                row("Kalan can", "\(result.livesLeft)")
                row("Kaybedilen can", "\(result.livesLost)")
                row("Kullanılan kalkan", "\(result.shieldsUsed)")
                row("Hayatta kalınan süre", "\(result.survivedSeconds) sn")
                row("En yüksek skor", "\(result.bestScore)")
            }
            .font(.system(.subheadline, design: .rounded))
            WeatherAdventureButton(title: WeatherAdventureTexts.playAgainButton) { viewModel.play() }
            WeatherAdventureButton(title: WeatherAdventureTexts.homeButton, prominent: false) { viewModel.quit() }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 8)
            Text(value).fontWeight(.bold).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
