import SwiftUI
import WidgetKit
import PofudukCore

// The home screen widget's views. Compiled into the app too, where the unit tests draw them (`WidgetRenderTests`).

/// Colours that depend on the sky behind the text.
enum HomeWidgetLook {
    /// Dark when the phone is dark, under the night sky (the app's own rule, `HomeView`) and where the system takes the
    /// background away (StandBy shows the widget on black).
    static func scheme(for theme: WeatherTheme, phone: ColorScheme, hasBackground: Bool = true) -> ColorScheme {
        theme == .night || !hasBackground ? .dark : phone
    }

    /// The small lines on the sky: `inkSecondary` is at or below 4.5:1 on most light skies.
    static func smallText(on theme: WeatherTheme, scheme: ColorScheme) -> Color {
        switch theme {
        case .sunny, .rainy, .stormy, .cloudy: return scheme == .dark ? PofudukColor.inkSecondary : PofudukColor.ink
        case .snowy, .windy, .night: return PofudukColor.inkSecondary
        }
    }
}

struct HomeWidgetBackground: View {
    let theme: WeatherTheme
    let scheme: ColorScheme

    var body: some View {
        PofudukGradient.background(for: theme, scheme: scheme)
    }
}

/// Either size, without its background. One spoken label for all of it: a tap anywhere opens the app.
struct HomeWidgetView: View {
    let content: WidgetContent
    let picture: UIImage?
    let isMedium: Bool

    var body: some View {
        Group {
            if isMedium {
                HomeWidgetMediumView(content: content, picture: picture)
            } else {
                HomeWidgetSmallView(content: content, picture: picture)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
    }
}

// MARK: - Small

struct HomeWidgetSmallView: View {
    let content: WidgetContent
    let picture: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    private var smallText: Color { HomeWidgetLook.smallText(on: content.theme, scheme: colorScheme) }

    var body: some View {
        Group {
            if let temperature = content.temperature {
                GeometryReader { space in
                    let isNarrow = space.size.width <= 126   // a widget of 148 or less
                    ViewThatFits(in: .vertical) {
                        weather(temperature, size: isNarrow ? 30 : 34, figure: isNarrow ? 66 : 76)
                        weather(temperature, size: 30, figure: isNarrow ? 66 : 76)
                        weather(temperature, size: 26, figure: isNarrow ? 66 : 76)
                    }
                    .frame(width: space.size.width, height: space.size.height)
                }
            } else {
                resting
            }
        }
        .padding(11)
    }

    private func weather(_ temperature: String, size: CGFloat, figure: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // Above his head there is room for "Kahramanmaraş"; beside him there is not.
                place.padding(.trailing, figure - 28)
                Group {
                    Text(temperature)
                        .font(.system(size: size, weight: .bold, design: .rounded))
                        .foregroundStyle(PofudukColor.ink)
                        .minimumScaleFactor(0.7)
                    Text(content.smallDataLine ?? "")
                        .font(WidgetFont.small)
                        .foregroundStyle(smallText)
                        .minimumScaleFactor(0.8)
                }
                .lineLimit(1)
                .padding(.trailing, figure - 1)
            }
            .frame(maxWidth: .infinity, maxHeight: 74, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                WidgetPofuduk(picture: picture)
                    .frame(width: figure, alignment: .bottom)
                    .offset(x: 5)
            }
            .layoutPriority(1)
            WidgetBubble(text: content.sentence, tip: .up(fromTrailing: figure / 2 - 5), lines: 3)
                .padding(.top, 6)
                .layoutPriority(2)
            Spacer(minLength: 2)
            Text(content.sourceText(appleName: WidgetFont.appleWeather))
                .font(WidgetFont.small)
                .foregroundStyle(smallText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)   // never "Open-Meteo.c…"
                .layoutPriority(2)
        }
    }

    private var place: some View {
        Text(content.placeName)
            .font(WidgetFont.small.weight(.semibold))
            .foregroundStyle(PofudukColor.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// No weather to show: he sleeps, or he waits for the first forecast.
    private var resting: some View {
        VStack(alignment: .leading, spacing: 0) {
            if content.state == .asleep { place }
            WidgetPofuduk(picture: picture)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            WidgetBubble(text: content.sentence, tip: .up(fromTrailing: nil))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if let line = content.dataLine {
                Text(line)
                    .font(WidgetFont.small)
                    .foregroundStyle(smallText)
                    .lineLimit(1)
                    .padding(.top, 3)
            }
        }
    }
}

// MARK: - Medium

struct HomeWidgetMediumView: View {
    let content: WidgetContent
    let picture: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    private enum Hours { case withChance, plain, hidden }

    private var smallText: Color { HomeWidgetLook.smallText(on: content.theme, scheme: colorScheme) }
    private var hasWeather: Bool { content.temperature != nil }
    private var hasChance: Bool { content.hours.contains { $0.chance != nil } }

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                look.frame(width: hasWeather ? 100 : 130)
                // Too little room: the text gets smaller, then the chance of rain goes, then he says the short sentence,
                // then the hours go. What he says is never cut off.
                ViewThatFits(in: .vertical) {
                    told(hasChance ? .withChance : .plain, content.longSentence)
                    told(hasChance ? .withChance : .plain, content.longSentence, scale: 0.92)
                    told(hasChance ? .withChance : .plain, content.longSentence, scale: 0.85)
                    told(.plain, content.longSentence)
                    told(.plain, content.longSentence, scale: 0.92)
                    told(.plain, content.longSentence, scale: 0.85)
                    told(.plain, content.sentence)
                    told(.plain, content.sentence, scale: 0.85)
                    told(.hidden, content.longSentence)
                    told(.hidden, content.sentence)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
            if let line = content.dataLine { footer(line) }
        }
        .padding(12)
    }

    private var look: some View {
        VStack(spacing: 0) {
            WidgetPofuduk(picture: picture)
                .frame(maxWidth: 130, maxHeight: hasWeather ? 74 : 130, alignment: .bottom)
            if let temperature = content.temperature {
                Text(temperature)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(PofudukColor.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(content.conditionTitle)
                    .font(WidgetFont.small)
                    .foregroundStyle(smallText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)   // "Gök gürültülü sağanaklı"
                    .layoutPriority(1)
            }
        }
    }

    private func told(_ hours: Hours, _ sentence: String, scale: CGFloat = 1) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if content.state != .noData {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(content.headerLine)
                        .font(WidgetFont.place)
                        .foregroundStyle(PofudukColor.ink)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if let range = content.range {
                        Text(range)
                            .font(WidgetFont.small)
                            .foregroundStyle(smallText)
                            .fixedSize()
                    }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 3)
            WidgetBubble(text: sentence, tip: .leading, lines: nil, scale: scale)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 3)
            if hours != .hidden, !content.hours.isEmpty { hourRow(showsChance: hours == .withChance) }
        }
    }

    private func hourRow(showsChance: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(content.hours) { hour in
                VStack(spacing: 0) {
                    Text(hour.label).font(WidgetFont.small).foregroundStyle(smallText)
                    WeatherIcon(condition: hour.condition, isDay: hour.isDay)
                        .font(.system(size: 14))
                        .frame(height: 16)
                    Text(hour.temperature).font(WidgetFont.sentence).foregroundStyle(PofudukColor.ink)
                    if showsChance {
                        Text(hour.chance ?? " ").font(WidgetFont.small).foregroundStyle(smallText)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func footer(_ line: String) -> some View {
        HStack(spacing: 6) {
            Text(line)
            Spacer(minLength: 0)
            Text(content.sourceText(appleName: WidgetFont.appleWeather))
        }
        .font(WidgetFont.small)
        .foregroundStyle(smallText)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - Pieces

private enum WidgetFont {
    /// 11, 12 and 13 points at the standard text size.
    static let small = Font.system(.caption2, design: .rounded)
    static let place = Font.system(.caption, design: .rounded).weight(.semibold)
    static let sentence = Font.system(.footnote, design: .rounded).weight(.semibold)
    /// Apple's trademark as text: the logo character of Apple's own fonts, then the word.
    static let appleWeather = "\u{F8FF} Weather"
}

private struct WidgetPofuduk: View {
    let picture: UIImage?

    var body: some View {
        if let picture {
            if #available(iOS 18.0, *) {
                // Tinted and clear home screens: his shades stay, so his face does too.
                Image(uiImage: picture).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFit()
            } else {
                Image(uiImage: picture).resizable().scaledToFit()
            }
        } else {
            Color.clear
        }
    }
}

/// What he says, on a card with a small triangle that points at him.
private struct WidgetBubble: View {
    let text: String
    let tip: WidgetBubbleShape.Tip
    /// nil: as many as it takes, for `ViewThatFits` to measure.
    var lines: Int? = 2
    var scale: CGFloat = 1
    /// `WidgetFont.sentence` as a number that `scale` can make smaller.
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 13
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// Tinted and clear home screens paint everything in one colour: a full card would hide its own text.
    private var fill: Color { renderingMode == .accented ? .white.opacity(0.12) : PofudukColor.surfaceStrong }

    var body: some View {
        Text(text)
            .font(.system(size: size * scale, weight: .semibold, design: .rounded))
            .foregroundStyle(PofudukColor.ink)
            .lineLimit(lines)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background { WidgetBubbleShape(tip: tip).fill(fill) }
    }
}

/// The triangle (12×6) lies outside the frame: the views leave room for it.
private struct WidgetBubbleShape: Shape {
    enum Tip {
        /// `fromTrailing`: where it points; nil = the middle.
        case up(fromTrailing: CGFloat?)
        case leading
    }

    let tip: Tip

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 12)
        var triangle = Path()
        switch tip {
        case .up(let trailing):
            let x = trailing.map { rect.maxX - $0 } ?? rect.midX
            triangle.move(to: CGPoint(x: x - 6, y: rect.minY))
            triangle.addLine(to: CGPoint(x: x, y: rect.minY - 6))
            triangle.addLine(to: CGPoint(x: x + 6, y: rect.minY))
        case .leading:
            triangle.move(to: CGPoint(x: rect.minX, y: rect.midY + 6))
            triangle.addLine(to: CGPoint(x: rect.minX - 6, y: rect.midY))
            triangle.addLine(to: CGPoint(x: rect.minX, y: rect.midY - 6))
        }
        triangle.closeSubpath()
        path.addPath(triangle)
        return path
    }
}
