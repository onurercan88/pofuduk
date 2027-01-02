import SwiftUI
import PofudukCore

/// Speech bubble showing exactly the sentence being spoken, with the current word highlighted, the question it answers
/// above it, and the speech controls under it (as a row of their own below the bubble they ended up behind the ask bar).
struct SubtitleBubble: View {
    let track: SubtitleTrack
    /// He was asked to speak and has not started yet: "Durdur" works already.
    var isPreparing = false
    var size: SubtitleSize = .standard
    /// There is a briefing to play again.
    var canReplay = false
    var voiceMissing = false
    let onStop: () -> Void
    let onTogglePause: () -> Void
    let onShowTranscript: () -> Void

    /// Dynamic-Type text styles, so the user's iOS text size still applies on top.
    static func font(for size: SubtitleSize) -> Font {
        let style: Font.TextStyle
        switch size {
        case .standard: style = .title3
        case .large: style = .title2
        case .extraLarge: style = .title
        case .huge: style = .largeTitle
        }
        return Font.system(style, design: .rounded).weight(.semibold)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // As it was understood: a question that was misheard shows at once.
            if let question = track.question {
                Text(verbatim: "Sen: “\(question)”")
                    .font(PofudukFont.caption)
                    .foregroundStyle(PofudukColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Group {
                if let sentence = track.shownSentence {
                    Text(Self.highlighted(sentence, in: track))
                        .id(sentence)   // not its number: the first one stays where it is when he starts to say it
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .offset(y: 10).combined(with: .opacity),
                            removal: .opacity))
                } else {
                    Text("Hava durumuna bakıyorum…")   // the first forecast is on its way
                }
            }
            .font(Self.font(for: size))
            .foregroundStyle(PofudukColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: track.shownSentence)
            .accessibilityHint("Konuşmanın tamamını görmek için Tüm metin düğmesini kullan.")

            footer

            if voiceMissing {
                Text("Türkçe ses bulunamadı; altyazılar gösteriliyor.")
                    .font(PofudukFont.caption)
                    .foregroundStyle(PofudukColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding([.top, .horizontal], 18)
        .padding(.bottom, 12)
        .background(alignment: .top) {
            BubbleShape()
                .fill(PofudukColor.surfaceStrong)
                .overlay(BubbleShape().stroke(PofudukColor.surfaceStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
        }
    }

    /// One row; at accessibility text sizes each part gets a row of its own. "Tüm metin" stays the same view in
    /// both (`AnyLayout`) and is never cut: the accessibility audit checks that its text grows with the setting.
    private var footer: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            playbackButtons
            // The dots give way: they are left out when the row has no room for them.
            ViewThatFits(in: .horizontal) {
                progressDots
                Color.clear.frame(width: 0, height: 6)
            }
            .frame(maxWidth: .infinity, alignment: isLarge ? .leading : .center)
            transcriptButton
        }
    }

    private var playbackButtons: some View {
        HStack(spacing: 10) {
            RoundIconButton(systemImage: "stop.fill", label: "Durdur", isEnabled: track.isActive || isPreparing, compact: true,
                            action: onStop)
            RoundIconButton(systemImage: track.status == .speaking ? "pause.fill" : (track.status == .paused ? "play.fill" : "arrow.counterclockwise"),
                            label: track.status == .speaking ? "Duraklat" : (track.status == .paused ? "Devam et" : "Tekrar dinle"),
                            prominent: true, isEnabled: canReplay, compact: true, action: onTogglePause)
        }
    }

    private var transcriptButton: some View {
        Button(action: onShowTranscript) {
            Label("Tüm metin", systemImage: "text.alignleft")
                .font(PofudukFont.caption)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(PofudukColor.accent)
        .disabled(track.sentences.isEmpty)
        .accessibilityLabel("Tüm metni göster")
        .accessibilityInputLabels(["Tüm metin", "Tüm metni göster"])
    }

    private var progressDots: some View {
        HStack(spacing: 5) {
            ForEach(track.sentences.indices, id: \.self) { i in
                Capsule()
                    .fill(i <= (track.currentIndex ?? -1) ? PofudukColor.accent : PofudukColor.inkSecondary.opacity(0.25))
                    .frame(width: i == track.currentIndex ? 16 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }

    /// The sentence with the word being spoken marked; also for the speech bar.
    static func highlighted(_ sentence: String, in track: SubtitleTrack) -> AttributedString {
        var attributed = AttributedString(sentence)
        guard track.status == .speaking, let range = track.wordRange,
              range.location + range.length <= sentence.utf16.count else { return attributed }
        let lower = String.Index(utf16Offset: range.location, in: sentence)
        let upper = String.Index(utf16Offset: range.location + range.length, in: sentence)
        guard let a = AttributedString.Index(lower, within: attributed),
              let b = AttributedString.Index(upper, within: attributed), a < b else { return attributed }
        attributed[a..<b].backgroundColor = PofudukColor.spokenWord
        return attributed
    }
}

/// Rounded bubble with a small tail pointing up at the character.
struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path(roundedRect: rect, cornerRadius: 26, style: .continuous)
        let tipX = rect.midX
        p.move(to: CGPoint(x: tipX - 14, y: rect.minY + 1))
        p.addQuadCurve(to: CGPoint(x: tipX, y: rect.minY - 14), control: CGPoint(x: tipX - 4, y: rect.minY - 4))
        p.addQuadCurve(to: CGPoint(x: tipX + 14, y: rect.minY + 1), control: CGPoint(x: tipX + 4, y: rect.minY - 4))
        p.closeSubpath()
        return p
    }
}

struct TranscriptSheet: View {
    let sentences: [String]
    var size: SubtitleSize = .standard
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(sentences.joined(separator: " "))
                    .font(size == .standard ? PofudukFont.body : SubtitleBubble.font(for: size))
                    .foregroundStyle(PofudukColor.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding()
            }
            .navigationTitle("Pofuduk'un söyledikleri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } }
            }
        }
    }
}
