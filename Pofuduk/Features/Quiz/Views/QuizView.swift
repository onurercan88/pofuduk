import SwiftUI
import PofudukCore

/// "Pofuduk Meteoroloji Bilgi Yarışması". Shown full screen, so a swipe cannot end a round by accident.
struct QuizView: View {
    let viewModel: QuizViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmsLeaving = false

    /// The final question and what follows it are played at night.
    private var isNight: Bool { viewModel.session?.isFinalQuestion == true }

    var body: some View {
        NavigationStack {
            ZStack {
                PofudukGradient.background(for: isNight ? .night : .cloudy, scheme: colorScheme)
                    .ignoresSafeArea()
                content
            }
            .environment(\.colorScheme, isNight ? .dark : colorScheme)
            .navigationTitle(QuizTexts.cardTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(isNight ? .dark : nil, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Kapat") {
                        if viewModel.isMidGame { confirmsLeaving = true } else { dismiss() }
                    }
                }
            }
            .confirmationDialog("Turdan çıkmak istiyor musun?", isPresented: $confirmsLeaving, titleVisibility: .visible) {
                Button("Turdan Çık", role: .destructive) { dismiss() }
                Button("Devam Et", role: .cancel) {}
            } message: {
                // True while the question is still being read too, when the countdown has not started.
                Text("Bu turun puanı kaybolur. Bu pencere süreyi durdurmaz.")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { viewModel.appDidLeave() }
            if phase == .active { viewModel.appDidReturn() }
        }
        .onAppear { viewModel.screenOpened() }
        .onDisappear { viewModel.screenClosed() }
    }

    @ViewBuilder private var content: some View {
        if let session = viewModel.session {
            switch session.phase {
            case .asking:
                QuizQuestionView(viewModel: viewModel, session: session).id(session.current.id)
            case .correct:
                QuizCorrectView(viewModel: viewModel, session: session).id("correct-\(session.current.id)")
            case .failed:
                QuizFailureView(viewModel: viewModel, session: session)
            case .completed:
                QuizSuccessView(viewModel: viewModel, session: session)
            }
        } else {
            QuizStartView(viewModel: viewModel)
        }
    }
}
