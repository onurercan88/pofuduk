import SwiftUI
import PofudukCore

/// One picture of a clip, in a 360 x 640 design space (Android `ClipScene.kt`). The app's own views draw Pofuduk and the weather.
struct ClipScene: View {
    static let size = CGSize(width: 360, height: 640)
    private static let pofuduk: CGFloat = 1.1
    private static let panelWidth: CGFloat = 304
    private static let cardPadding: CGFloat = 18
    private static let bubbleTop: CGFloat = 446

    let clip: WeatherClip
    let moment: ClipMoment
    /// How far above his own height he is drawn: see `ClipPictures`.
    var settling: CGFloat = 0

    var body: some View {
        ZStack {
            LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            weather
            // Before him: his umbrella hat may fly in front of it. It grows upwards: right under it is his umbrella.
            card.position(x: Self.size.width / 2, y: 152 - cardHeight / 2)
            CharacterFigure(appearance: moment.appearance, time: moment.clock)
                .frame(width: 200, height: 200)
                .scaleEffect(Self.pofuduk)
                .position(x: Self.size.width / 2, y: 318 - settling * Self.pofuduk)
            words.position(x: Self.size.width / 2, y: Self.bubbleTop + Self.wordsHeight / 2)
            Text(WeatherClipTexts.brand)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(PofudukColor.ink.opacity(0.85))
                .position(x: Self.size.width / 2, y: 609)
        }
        .lineLimit(1)
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    /// The app's, but deeper for snow: there the flakes fall behind cards, here they are most of the picture.
    private var sky: [Color] {
        clip.theme == .snowy ? [Color(red: 0.62, green: 0.77, blue: 0.94), Color(red: 0.86, green: 0.92, blue: 1)]
            : PofudukGradient.colors(for: clip.theme, scheme: .light)
    }

    /// The app's effects are made for a box about this wide and half as high: a second, shifted layer fills the picture.
    @ViewBuilder private var weather: some View {
        let effects = WeatherEffectsView(theme: clip.theme, time: moment.clock).frame(width: Self.size.width, height: Self.size.height)
        effects.offset(clip.theme == .sunny ? CGSize(width: 6, height: 63) : .zero)   // the sun stands under the card, not behind it
        if clip.theme == .snowy || clip.theme == .rainy {
            let second = WeatherEffectsView(theme: clip.theme, time: moment.clock + 11.7)
                .frame(width: Self.size.width, height: Self.size.height)
            second.offset(x: 150)
            second.offset(x: 150 - Self.size.width)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    ForEach([27, 24, 21, 18, 15, 12.5], id: \.self) { Text(clip.place).font(Self.cardFont($0)) }
                    Text(clip.place).font(Self.cardFont(14)).lineLimit(2).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                Text(clip.temperatures).font(Self.cardFont(27)).foregroundStyle(PofudukColor.accent).fixedSize()
            }
            .frame(height: 33)
            ForEach(cardLines, id: \.self) {
                Text($0)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded)).foregroundStyle(PofudukColor.inkSecondary).minimumScaleFactor(0.75)
            }
            Text(WeatherClipTexts.credit)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(PofudukColor.inkSecondary).minimumScaleFactor(0.75)
        }
        .foregroundStyle(PofudukColor.ink)
        .padding(.horizontal, Self.cardPadding)
        .frame(width: Self.panelWidth, height: cardHeight)
        .background { panel(RoundedRectangle(cornerRadius: 22, style: .continuous), opacity: 0.82) }
    }

    private var cardHeight: CGFloat { cardLines.count == 1 ? 86 : 106 }

    /// The day and its weather. They are never cut: what is too long for one line, even in small letters, takes two.
    var cardLines: [String] {
        let line = "\(clip.date) · \(clip.condition)"
        return Self.width(of: line, fontSize: 12) <= Self.panelWidth - 2 * Self.cardPadding ? [line] : [clip.date, clip.condition]
    }

    /// In bold rounded letters.
    private static func width(of text: String, fontSize: CGFloat) -> CGFloat {
        let bold = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        let rounded = bold.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: fontSize) } ?? bold
        return (text as NSString).size(withAttributes: [.font: rounded]).width
    }

    private static func cardFont(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }

    private func panel(_ shape: some Shape, opacity: Double) -> some View {
        ZStack {
            shape.fill(.black.opacity(0.05)).offset(y: 3)
            shape.fill(.white.opacity(opacity))
        }
    }

    // MARK: Under Pofuduk

    /// Up to the app's name.
    private static let wordsHeight: CGFloat = 146

    @ViewBuilder private var words: some View {
        Group {
            if let age = moment.outroAge, let sentence = moment.sentence {
                outro(sentence.text).scaleEffect(0.7 + 0.3 * min(age / 0.25, 1), anchor: UnitPoint(x: 0.5, y: 0.42))
            } else if let sentence = moment.sentence {
                // As large as fits.
                ViewThatFits(in: .vertical) {
                    ForEach(Self.fontSizes(for: sentence.text), id: \.self) { bubble(sentence.text, fontSize: $0) }
                }
                .scaleEffect(0.92 + 0.08 * min(moment.sentenceAge / 0.16, 1), anchor: .top)
            }
        }
        .frame(width: Self.panelWidth, height: Self.wordsHeight, alignment: .top)
    }

    private static let bubblePadding: CGFloat = 14

    /// Largest first; without those that would break a word in two (a long name).
    static func fontSizes(for sentence: String) -> [CGFloat] {
        let sizes: [CGFloat] = [22, 20, 18, 16], smallest: CGFloat = 14
        let long = sentence.split(separator: " ").filter { $0.count > 12 }   // shorter ones always fit
        let room = panelWidth - 2 * bubblePadding
        return sizes.filter { size in long.allSatisfy { width(of: String($0), fontSize: size) <= room } } + [smallest]
    }

    private func bubble(_ sentence: String, fontSize: CGFloat) -> some View {
        Text(highlighted(sentence))
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .foregroundStyle(PofudukColor.ink)
            .lineSpacing(3)
            .lineLimit(nil)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Self.bubblePadding)
            .frame(width: Self.panelWidth)
            .background { panel(BubbleShape(), opacity: 0.95) }
    }

    private func highlighted(_ sentence: String) -> AttributedString {
        var text = AttributedString(sentence)
        guard let spoken = moment.spoken, spoken.location + spoken.length <= sentence.utf16.count,
              let from = AttributedString.Index(String.Index(utf16Offset: spoken.location, in: sentence), within: text),
              let to = AttributedString.Index(String.Index(utf16Offset: spoken.location + spoken.length, in: sentence), within: text),
              from < to else { return text }
        text[from..<to].backgroundColor = PofudukColor.highlight.opacity(0.75)
        return text
    }

    private func outro(_ sentence: String) -> some View {
        VStack(spacing: 2) {
            Text(WeatherClipTexts.outroTitle).font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(PofudukColor.accent)
            Text(highlighted(sentence))
                .font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(PofudukColor.ink)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 14)
        .frame(width: Self.panelWidth, height: 122)
        .background { panel(RoundedRectangle(cornerRadius: 24, style: .continuous), opacity: 0.95) }
    }
}

/// The pictures of a clip at any moment.
struct ClipPictures {
    let timeline: ClipTimeline
    private let jumps: [(at: Double, by: CGFloat)]

    init(_ timeline: ClipTimeline) {
        self.timeline = timeline
        func height(_ seconds: Double) -> CGFloat {
            let moment = timeline.moment(at: seconds)
            return CharacterFigure(appearance: moment.appearance, time: moment.clock).height
        }
        jumps = timeline.changes.map { ($0, height($0 - 0.001) - height($0 + 0.001)) }
    }

    func scene(at seconds: Double) -> ClipScene {
        ClipScene(clip: timeline.clip, moment: timeline.moment(at: seconds), settling: settling(seconds))
    }

    /// Every mood floats in its own way; he glides from one to the next instead of jumping.
    private func settling(_ seconds: Double) -> CGFloat {
        jumps.filter { $0.at <= seconds }.reduce(0) { sum, jump in
            let left = 1 - min((seconds - jump.at) / 0.25, 1)
            return sum + jump.by * CGFloat(left * left * (3 - 2 * left))
        }
    }
}
