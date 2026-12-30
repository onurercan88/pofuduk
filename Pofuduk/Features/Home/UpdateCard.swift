import SwiftUI
import Observation
import PofudukCore

/// Whether the card "Pofuduk'un yeni sürümü var." is on the home screen. The rules are `UpdateNotice`'s.
@MainActor
@Observable
final class UpdateCardModel {
    /// The store has a newer version, and it was not put off.
    private(set) var isDue = false
    /// DEBUG only (`-pofuduk.updateCard YES`): the card without any news, over sample weather, too.
    private(set) var isSample = false
    private let notice: UpdateNotice
    private let source: StoreVersionSource?
    private let now: () -> Date

    /// `source`: nil = the store is never asked.
    init(notice: UpdateNotice, source: StoreVersionSource?, now: @escaping () -> Date) {
        self.notice = notice
        self.source = source
        self.now = now
        isDue = notice.isShown(at: now())
    }

    func refresh() async {
        if let source { await notice.ask(source, at: now()) }
        isDue = notice.isShown(at: now())
    }

    /// "Sonra"
    func putOff() {
        notice.putOff(at: now())
        isSample = false
        isDue = false
    }

    func showSample() { isSample = true }

    /// "Verilerimi sil"
    func erase() {
        notice.erase()
        isDue = false
    }
}

/// Small on purpose: the weather is what the screen is for.
struct UpdateCard: View {
    let onLater: () -> Void
    @Environment(\.openURL) private var openURL
    /// The sentence takes two lines in it. Where the buttons leave less, they go below.
    @ScaledMetric(relativeTo: .body) private var sentenceWidth: CGFloat = 125

    var body: some View {
        SoftCard(padding: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    sentence
                    laterButton
                    updateButton()
                }
                VStack(alignment: .leading, spacing: 6) {
                    sentence
                    HStack(spacing: 10) {
                        laterButton
                        updateButton()
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                VStack(spacing: 6) {
                    sentence
                    updateButton(maxWidth: .infinity)
                    laterButton
                }
            }
        }
        // Above the temperature: at the two largest text sizes the card would fill half of the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var sentence: some View {
        Text(UpdateTexts.sentence)
            .font(PofudukFont.body)
            .foregroundStyle(PofudukColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(idealWidth: sentenceWidth, maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("updateSentence")
    }

    private var laterButton: some View {
        Button(action: onLater) {
            Text(UpdateTexts.later)
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.accent)
                .lineLimit(1)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(UpdateTexts.laterHint)
        .accessibilityIdentifier("updateLaterButton")
    }

    private func updateButton(maxWidth: CGFloat? = nil) -> some View {
        Button { openURL(AppStorePage.url) } label: {
            Text(UpdateTexts.update)
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.inkInverse)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: maxWidth, minHeight: 30)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
        .accessibilityHint(UpdateTexts.updateHint)
        .accessibilityIdentifier("updateButton")
    }
}
