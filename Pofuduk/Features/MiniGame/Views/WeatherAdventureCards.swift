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
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Short (figures in two columns, buttons side by side), so Pofuduk is seen cheering or sad below it.
        let isLarge = typeSize.isAccessibilitySize
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: isLarge ? 1 : 2)
        let buttons = isLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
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
            LazyVGrid(columns: columns, spacing: 8) {
                figure("Yıldız", "\(result.stars)")
                figure("Güneş", "\(result.suns)")
                figure("Kalan can", "\(result.livesLeft)")
                figure("Kaybedilen can", "\(result.livesLost)")
                figure("Kullanılan kalkan", "\(result.shieldsUsed)")
                figure("Hayatta kalınan süre", "\(result.survivedSeconds) sn")
            }
            figure("En yüksek skor", "\(result.bestScore)")
            buttons {
                WeatherAdventureButton(title: WeatherAdventureTexts.playAgainButton) { viewModel.play() }
                WeatherAdventureButton(title: WeatherAdventureTexts.homeButton, prominent: false) { viewModel.quit() }
            }
        }
    }

    private func figure(_ name: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(PofudukFont.headline).monospacedDigit()
            Text(name).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
