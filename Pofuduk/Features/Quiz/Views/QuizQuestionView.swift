import SwiftUI
import PofudukCore

/// A question being asked: Pofuduk, the countdown, the four options and the joker.
struct QuizQuestionView: View {
    let viewModel: QuizViewModel
    let session: QuizSession
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                QuizHeader(session: session)
                if session.isFinalQuestion { QuizFinalBanner() }

                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    QuizMascotView(appearance: viewModel.appearance, urgency: viewModel.urgency, size: 96,
                                   accessibilityText: "Pofuduk cevabını bekliyor")
                    if !typeSize.isAccessibilitySize {
                        // On a card: the warning colours are too pale for small text on the bare background.
                        SoftCard(padding: 10) { QuizCountdownView(viewModel: viewModel) }
                    }
                }

                SoftCard {
                    // Read aloud, the words are marked here and in the options; nothing is written twice.
                    Text(quizMarked(session.current.question,
                                    viewModel.mark(session.current.question, at: .question)))
                        .font(PofudukFont.title)
                        .foregroundStyle(PofudukColor.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                }

                ForEach(Array(session.current.options.enumerated()), id: \.element.id) { position, option in
                    if !session.removedOptionIds.contains(option.id) {
                        Button { viewModel.choose(option.id) } label: {
                            QuizOptionRow(letter: QuizTexts.letter(position), text: option.text,
                                          isBeingRead: viewModel.isReading(.option(option.id)),
                                          spokenWord: viewModel.mark(option.text, at: .option(option.id)))
                        }
                        .buttonStyle(SquishButtonStyle())
                        .accessibilityIdentifier(identifier(for: option))
                    }
                }

                Button { viewModel.useJoker() } label: {
                    Label(session.jokerUsed ? QuizTexts.jokerSpent : QuizTexts.jokerAvailable,
                          systemImage: session.jokerUsed ? "checkmark.seal" : "circle.lefthalf.filled")
                }
                .buttonStyle(QuizSecondaryButtonStyle())
                .disabled(!session.canUseJoker)
                .opacity(session.jokerUsed ? 0.65 : 1)
                .accessibilityIdentifier("quiz-joker")

                // Last on the screen, so that its going away moves nothing.
                if session.jokerUsed && (viewModel.isCheeringJoker || viewModel.isReading(.message)) {
                    QuizMessageCard(text: QuizTexts.jokerMessage,
                                    spokenWord: viewModel.mark(QuizTexts.jokerMessage, at: .message))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        // The options are read further down there, and a round is lost when the time runs out unseen.
        .safeAreaInset(edge: .top, spacing: 0) {
            if typeSize.isAccessibilitySize {
                QuizCountdownView(viewModel: viewModel, isSlim: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    // Not see-through: the question scrolls under it.
                    .background(PofudukGradient.colors(for: viewModel.appearance.theme, scheme: colorScheme)[0])
            }
        }
        // On screen: read aloud, or else counted down at once (a redraw restarts neither).
        .onAppear { viewModel.questionAppeared() }
    }

    private func identifier(for option: QuizAnswer) -> String {
        guard viewModel.marksCorrectOption else { return "quiz-option" }
        return option.id == session.current.correctOptionId ? "quiz-correct" : "quiz-wrong"
    }
}

/// "Soru 4 / 15", the level and the points of this round.
struct QuizHeader: View {
    let session: QuizSession
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The same texts in both arrangements: swapping them out fails the text size audit.
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(spacing: 6) {
            layout {
                number.frame(maxWidth: .infinity, alignment: large ? .center : .leading)
                score
            }
            Badge(text: "\(session.current.difficultyLevel.turkishName) · "
                + "\(QuizTexts.number(QuizScoringEngine.points(for: session.current.difficultyLevel))) puan",
                  systemImage: session.isFinalQuestion ? "star.fill" : "chart.bar.fill")
        }
    }

    private var number: some View {
        Text("Soru \(session.number) / \(session.questions.count)")
            .font(PofudukFont.headline)
            .foregroundStyle(PofudukColor.ink)
    }

    private var score: some View {
        Text("Puan: \(QuizTexts.number(session.score))")
            .font(PofudukFont.headline)
            .foregroundStyle(PofudukColor.ink)
    }
}

/// The last question looks like an occasion.
struct QuizFinalBanner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let gold = Color(red: 1.0, green: 0.84, blue: 0.36)

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
            Text("FİNAL")
            Image(systemName: "sparkles")
        }
        .font(.system(.title, design: .rounded).weight(.heavy))
        .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.02))
        .padding(.horizontal, 26)
        .padding(.vertical, 8)
        .background(gold, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .phaseAnimator(reduceMotion ? [1.0] : [1.0, 1.07]) { banner, scale in
            banner.scaleEffect(scale).shadow(color: gold.opacity(scale > 1 ? 0.9 : 0.4), radius: scale > 1 ? 18 : 8)
        } animation: { _ in .easeInOut(duration: 0.8) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Final sorusu")
        .accessibilityAddTraits(.isHeader)
    }
}
