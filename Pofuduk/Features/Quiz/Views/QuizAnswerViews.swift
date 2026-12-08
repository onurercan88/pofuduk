import SwiftUI
import PofudukCore

/// After a right answer: the points, the explanation and the way on.
struct QuizCorrectView: View {
    let viewModel: QuizViewModel
    let session: QuizSession

    private var points: Int {
        if case .correct(let earned) = session.phase { return earned }
        return 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                QuizHeader(session: session)
                QuizMascotView(appearance: viewModel.appearance, size: session.isFinalQuestion ? 160 : 120,
                               accessibilityText: "Pofuduk seviniyor")
                Label(session.isFinalQuestion ? "Final doğru!" : "Doğru!", systemImage: "checkmark.circle.fill")
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                    .foregroundStyle(QuizColor.success)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("+\(QuizTexts.number(points)) puan")
                    .font(PofudukFont.title)
                    .foregroundStyle(PofudukColor.ink)

                if session.result?.isSuccess == true {
                    QuizMessageCard(text: QuizTexts.successMessage,
                                    spokenWord: viewModel.mark(QuizTexts.successMessage, at: .message))
                }
                if let answer = session.current.correctAnswer,
                   let position = session.current.options.firstIndex(of: answer) {
                    QuizOptionRow(letter: QuizTexts.letter(position), text: answer.text, mark: .correct)
                }
                QuizExplanationCard(question: session.current,
                                    spokenWord: viewModel.mark(session.current.explanation, at: .explanation))

                Button(session.isLastQuestion ? "Sonucu Gör" : "Sonraki Soru") { viewModel.next() }
                    .buttonStyle(QuizPrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .overlay { if session.isFinalQuestion { QuizConfettiView() } }
    }
}

/// Wrong answer or out of time: the right answer, why, and that the round's points are gone.
struct QuizFailureView: View {
    let viewModel: QuizViewModel
    let session: QuizSession

    var body: some View {
        if let result = session.result {
            let text = QuizResultViewModel(result: result)
            ScrollView {
                VStack(spacing: 14) {
                    QuizMascotView(appearance: viewModel.appearance, size: 130,
                                   accessibilityText: result.outcome == .timedOut ? "Pofuduk şaşırdı" : "Pofuduk üzüldü")
                    Label(text.title, systemImage: result.outcome == .timedOut ? "clock.badge.xmark.fill" : "xmark.circle.fill")
                        .font(.system(.title, design: .rounded).weight(.heavy))
                        .foregroundStyle(QuizColor.danger)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    SoftCard {
                        VStack(spacing: 8) {
                            Text(quizMarked(text.message, viewModel.mark(text.message, at: .message)))
                                .font(PofudukFont.body)
                            if session.expiredWhileAway {
                                Text(QuizTexts.expiredWhileAway).font(PofudukFont.body.weight(.semibold))
                            }
                            Text("Tur puanın sıfırlandı. Puan: \(text.scoreText)")
                                .font(PofudukFont.headline)
                            Text("Doğru bildiğin soru: \(result.correctCount) / \(session.questions.count)")
                                .font(PofudukFont.body)
                        }
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    }

                    Text(session.current.question)
                        .font(PofudukFont.headline)
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                    answers
                    QuizExplanationCard(question: session.current,
                                        spokenWord: viewModel.mark(session.current.explanation, at: .explanation))

                    Button("Yeniden Oyna") { viewModel.startGame() }
                        .buttonStyle(QuizPrimaryButtonStyle())
                    Button("Başlangıca Dön") { viewModel.backToStart() }
                        .buttonStyle(QuizSecondaryButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder private var answers: some View {
        ForEach(Array(session.current.options.enumerated()), id: \.element.id) { position, option in
            if option.id == session.current.correctOptionId {
                QuizOptionRow(letter: QuizTexts.letter(position), text: option.text, mark: .correct,
                              spokenWord: viewModel.mark(option.text, at: .option(option.id)))
            } else if option.id == session.selectedOptionId {
                QuizOptionRow(letter: QuizTexts.letter(position), text: option.text, mark: .wrong)
            }
        }
    }
}
