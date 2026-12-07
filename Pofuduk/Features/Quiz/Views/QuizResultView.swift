import SwiftUI
import PofudukCore

/// All 15 right.
struct QuizSuccessView: View {
    let viewModel: QuizViewModel
    let session: QuizSession

    var body: some View {
        if let result = session.result {
            let text = QuizResultViewModel(result: result)
            ScrollView {
                VStack(spacing: 14) {
                    QuizMascotView(appearance: viewModel.appearance, size: 170,
                                   accessibilityText: "Pofuduk kutlama yapıyor")
                    Label(text.title, systemImage: "trophy.fill")
                        .font(.system(.title, design: .rounded).weight(.heavy))
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text(text.message)
                        .font(PofudukFont.headline)
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                    QuizStatRows(rows: text.rows)
                    Button("Yeniden Oyna") { viewModel.startGame() }
                        .buttonStyle(QuizPrimaryButtonStyle())
                    Button("Başlangıca Dön") { viewModel.backToStart() }
                        .buttonStyle(QuizSecondaryButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .overlay { QuizConfettiView() }
        }
    }
}

/// Name and value pairs; the value goes under the name when they don't fit side by side (large text).
struct QuizStatRows: View {
    let rows: [QuizResultViewModel.Row]

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows) { row in
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text(row.title)
                            Spacer()
                            Text(row.value).fontWeight(.bold)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                            Text(row.value).fontWeight(.bold)
                        }
                    }
                    .font(PofudukFont.body)
                    .foregroundStyle(PofudukColor.ink)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
