import SwiftUI
import PofudukCore

/// Everything the quiz remembers, the missed questions with their answers, and a way to erase it.
struct QuizHistoryView: View {
    let viewModel: QuizViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsReset = false

    var body: some View {
        List {
            Section("Turlar") {
                row("Biten tur", "\(history.completedGames)")
                row("Başarılı tur", "\(history.successfulGames)")
                row("Sıfırlanan tur", "\(history.resetGames)")
                row("En yüksek başarılı puan", QuizTexts.number(history.bestScore))
                row("En iyi başarı", "%\(history.bestPercentage)")
                if let last = history.lastPlayedAt {
                    row("Son oyun", last.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR"))))
                }
            }
            Section("Cevaplar") {
                row("Toplam doğru", "\(history.totalCorrect)")
                row("Toplam yanlış", "\(history.totalWrong)")
                row("Süresi dolan soru", "\(history.timedOutQuestions)")
                row("Kullanılan joker", "\(history.jokersUsed)")
            }
            if !viewModel.missedQuestions.isEmpty {
                Section("Kaçırdığın sorular") {
                    ForEach(viewModel.missedQuestions) { question in
                        DisclosureGroup(question.question) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(QuizTexts.spokenCorrectAnswer(question)).fontWeight(.semibold)
                                Text(question.explanation)
                                if let link = question.sourceLink {
                                    Link("Kaynak: \(question.sourceName)", destination: link)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            Section {
                Button("Yarışma geçmişini sıfırla", role: .destructive) { confirmsReset = true }
            } footer: {
                Text("Yarışma kayıtları yalnızca bu cihazda tutulur.")
            }
        }
        .navigationTitle("İstatistiklerim")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Yarışma geçmişi silinsin mi?", isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Geçmişi Sil", role: .destructive) {
                viewModel.resetHistory()
                dismiss()
            }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var history: QuizHistory { viewModel.history }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }
}
