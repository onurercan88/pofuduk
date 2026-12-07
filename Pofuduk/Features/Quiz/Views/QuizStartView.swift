import SwiftUI
import PofudukCore

/// The quiz's start screen: the rules, the voice switches and a look at past games.
struct QuizStartView: View {
    @Bindable var viewModel: QuizViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                QuizMascotView(appearance: viewModel.appearance, size: 130,
                               accessibilityText: "Pofuduk yarışmaya hazır")
                Text(QuizTexts.gameTitle)
                    .font(PofudukFont.title)
                    .foregroundStyle(PofudukColor.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                SoftCard {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(QuizTexts.rules, id: \.self) { rule in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").accessibilityHidden(true)
                                Text(rule)
                            }
                            .font(PofudukFont.body)
                            .foregroundStyle(PofudukColor.ink)
                        }
                    }
                }

                if viewModel.isAvailable {
                    Button("Oyuna Başla") { viewModel.startGame() }
                        .buttonStyle(QuizPrimaryButtonStyle())
                } else {
                    Text("Sorular yüklenemedi. Uygulamayı kapatıp yeniden aç.")
                        .font(PofudukFont.body)
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                }

                SoftCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Soruları sesli oku", isOn: $viewModel.readsQuestions)
                        Toggle("Sesli geri bildirim", isOn: $viewModel.givesVoiceFeedback)
                    }
                    .font(PofudukFont.body)
                    .foregroundStyle(PofudukColor.ink)
                    .tint(PofudukColor.accent)
                }

                if viewModel.history.completedGames > 0 || viewModel.history.lastPlayedAt != nil {
                    QuizStatRows(rows: summary)
                    NavigationLink {
                        QuizHistoryView(viewModel: viewModel)
                    } label: {
                        Label("Tüm istatistiklerim", systemImage: "chart.bar.doc.horizontal")
                    }
                    .buttonStyle(QuizSecondaryButtonStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private var summary: [QuizResultViewModel.Row] {
        let history = viewModel.history
        return [
            .init(title: "Biten tur", value: "\(history.completedGames)"),
            .init(title: "Başarılı tur", value: "\(history.successfulGames)"),
            .init(title: "En yüksek puan", value: QuizTexts.number(history.bestScore)),
            .init(title: "En iyi başarı", value: "%\(history.bestPercentage)"),
        ]
    }
}
