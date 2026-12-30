import AVKit
import Combine
import SwiftUI
import PofudukCore

/// Home entry card of the videos to share.
struct ClipCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoftCard {
                HStack(spacing: 12) {
                    Text("🎬").font(.title).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WeatherClipTexts.cardTitle).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        Text(WeatherClipTexts.cardSubtitle).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(PofudukColor.inkSecondary)
                }
            }
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityIdentifier("clipCard")
    }
}

/// "Pofuduk'tan Video Gönder": whom he greets, the video, and the way to the app that sends it.
struct ClipView: View {
    @Bindable var studio: ClipStudio
    /// The finished video plays by itself; false while the sound is off.
    let playsAtOnce: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var typing: ClipNameField.Whose?

    private var isMaking: Bool { studio.progress != nil }

    var body: some View {
        NavigationStack {
            ZStack {
                PofudukGradient.background(for: .cloudy, scheme: colorScheme).ignoresSafeArea()
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(spacing: 16) {
                            content(scroller)
                            Text(WeatherClipTexts.note)
                                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle(WeatherClipTexts.cardTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
        .interactiveDismissDisabled(isMaking)   // one careless swipe would throw the work away
        // Making a video takes a while, and it stops when the screen goes dark.
        .onChange(of: isMaking) { _, isMaking in UIApplication.shared.isIdleTimerDisabled = isMaking }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: studio.problem) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
    }

    @ViewBuilder private func content(_ scroller: ScrollViewProxy) -> some View {
        if let file = studio.file {
            ClipPlayer(file: file, words: studio.clip?.sentences.joined(separator: " ") ?? "", playsAtOnce: playsAtOnce)
            // The message is the system's own field for the words of a mail or a chat, not a second thing to share: apps that
            // take nothing but a video (Instagram, "Videoyu Kaydet") may no longer be offered then.
            ShareLink(item: file, message: Text(WeatherClipTexts.message)) {
                prominentLabel(WeatherClipTexts.share, systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
            Button(WeatherClipTexts.again) { studio.again() }
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.accent).frame(minHeight: 44)
        } else if let progress = studio.progress {
            SoftCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(WeatherClipTexts.progress(progress)).font(PofudukFont.body.weight(.semibold)).foregroundStyle(PofudukColor.ink)
                        .monospacedDigit()
                    ProgressView(value: progress).tint(PofudukColor.accent).accessibilityHidden(true)
                    Button(WeatherClipTexts.cancel) { studio.cancel() }
                        .font(PofudukFont.headline).foregroundStyle(PofudukColor.accent).frame(minHeight: 44)
                }
            }
        } else if studio.isFetching {
            SoftCard {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(WeatherClipTexts.fetching).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                }
            }
        } else {
            if let problem = studio.problem {
                SoftCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(problem).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                        if studio.clip == nil {
                            Button("Tekrar dene") { studio.fetch() }
                                .font(PofudukFont.headline).foregroundStyle(PofudukColor.accent).frame(minHeight: 44)
                        }
                    }
                }
            }
            if let clip = studio.clip {
                ClipChoice(recipient: studio.recipient, clip: clip) { studio.choose($0) }
                // Under his words, so that they stay above the keyboard while a name is typed.
                SoftCard {
                    VStack(alignment: .leading, spacing: 14 - ClipNameField.gap) {
                        if studio.recipient.takesName {
                            ClipNameField(whose: .receiver, text: $studio.receiver, refusal: studio.receiverCheck.refusal, typing: $typing,
                                          scroller: scroller)
                        }
                        ClipNameField(whose: .sender, text: $studio.sender, refusal: studio.senderCheck.refusal, typing: $typing,
                                      scroller: scroller)
                    }
                }
                prominent(WeatherClipTexts.make, systemImage: "film") {
                    if studio.receiverCheck.refusal != nil {
                        typing = .receiver
                    } else if studio.senderCheck.refusal != nil {
                        typing = .sender
                    } else {
                        studio.makeVideo()
                    }
                }
            }
        }
    }

    private func prominent(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { prominentLabel(title, systemImage: systemImage) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
    }

    private func prominentLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(PofudukFont.headline).foregroundStyle(PofudukColor.inkInverse)
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}

private struct ClipChoice: View {
    let recipient: ClipRecipient
    let clip: WeatherClip
    let onChoose: (ClipRecipient) -> Void
    /// Grows with the text, so that "Arkadaşıma" always fits.
    @ScaledMetric(relativeTo: .body) private var chipWidth: CGFloat = 124

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(WeatherClipTexts.who).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: 8)], spacing: 8) {
                    ForEach(ClipRecipient.allCases, id: \.self) { one in
                        let isChosen = one == recipient
                        Button { onChoose(one) } label: {
                            Text(one.title)
                                .font(PofudukFont.body.weight(.semibold))
                                .foregroundStyle(isChosen ? PofudukColor.inkInverse : PofudukColor.ink)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(isChosen ? PofudukColor.accent : PofudukColor.accent.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(SquishButtonStyle())
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
            }
        }
        SoftCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(clip.place) · \(clip.date)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                Text("“\(clip.sentences.joined(separator: " "))”").font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A name, and what he has against it. That waits for a pause in the typing: "Am" is on the way to "Ammar".
private struct ClipNameField: View {
    enum Whose { case receiver, sender }
    /// Between the field and the keyboard.
    static let gap: CGFloat = 8

    let whose: Whose
    @Binding var text: String
    let refusal: ClipName.Refusal?
    var typing: FocusState<Whose?>.Binding
    let scroller: ScrollViewProxy
    @State private var shown: ClipName.Refusal?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { whose == .receiver ? WeatherClipTexts.receiverName : WeatherClipTexts.senderName }
    private var isTyping: Bool { typing.wrappedValue == whose }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(WeatherClipTexts.optional).foregroundStyle(PofudukColor.inkSecondary))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused(typing, equals: whose)
                .font(PofudukFont.body)
                .foregroundStyle(PofudukColor.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(PofudukColor.surfaceStrong, in: shape)
                .overlay(shape.strokeBorder(isTyping ? PofudukColor.accent : PofudukColor.accent.opacity(0.35), lineWidth: isTyping ? 2 : 1))
                .accessibilityLabel(title)
            if let shown {
                Text(shown.message).font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, Self.gap)
        .id(whose)
        // By itself the system keeps only the typed line above the keyboard, not the edge of the field or what he says below it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in reveal() }
        .onChange(of: shown) { reveal() }
        // The refusal is told apart from the text: it can come here one pass later.
        .task(id: [text, refusal?.message ?? "", isTyping ? "typing" : ""]) {
            let found = refusal
            guard shown != found else { return }
            shown = nil
            if isTyping {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            shown = found
            if let found { AccessibilityNotification.Announcement(found.message).post() }
        }
    }

    private func reveal() {
        guard isTyping else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { scroller.scrollTo(whose, anchor: .bottom) }
    }
}

/// The finished video, with the system's controls.
private struct ClipPlayer: View {
    let file: URL
    let words: String
    let playsAtOnce: Bool
    @State private var player: AVPlayer?
    /// The silent switch must not silence a video about to be sent.
    @State private var session = SharedSpokenSession()
    @State private var closing: Task<Void, Never>?

    var body: some View {
        VideoPlayer(player: player)
            .aspectRatio(ClipScene.size.width / ClipScene.size.height, contentMode: .fit)
            .frame(maxWidth: 260)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityLabel("Hazırlanan video. \(words)")
            .task(id: file) {
                let player = AVPlayer(url: file)
                self.player = player
                guard playsAtOnce else { return }
                session.claim(for: session)
                await session.open()
                if !Task.isCancelled { player.play() }
            }
            .onReceive(statuses) { follow($0) }
            .onDisappear {
                player?.pause()
                closing?.cancel()
                session.close(for: session)
            }
    }

    /// Without the one it has when somebody begins to listen: a player that has not been started is paused.
    private var statuses: AnyPublisher<AVPlayer.TimeControlStatus, Never> {
        player?.publisher(for: \.timeControlStatus).dropFirst().receive(on: DispatchQueue.main).eraseToAnyPublisher()
            ?? Empty<AVPlayer.TimeControlStatus, Never>(completeImmediately: false).eraseToAnyPublisher()
    }

    /// Other apps are turned down only while it plays.
    private func follow(_ status: AVPlayer.TimeControlStatus) {
        closing?.cancel()
        switch status {
        case .playing:
            session.claim(for: session)
            Task { await session.open() }
        case .paused:
            closing = Task {
                try? await Task.sleep(for: .seconds(0.3))   // a jump along the bar pauses it too
                if !Task.isCancelled { session.close(for: session) }
            }
        default: break
        }
    }
}
