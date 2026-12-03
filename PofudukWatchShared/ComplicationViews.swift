import SwiftUI
import WidgetKit
import PofudukCore

extension WatchComplicationContent {
    /// The condition when the reading is current; a clock for old data; a question mark when there is none.
    /// (Old data never keeps its weather icon: the icon would read as "now".)
    var symbolName: String {
        switch state {
        case .fresh: return condition?.symbolName(isDay: isDay) ?? "cloud.fill"
        case .stale: return "clock.badge.exclamationmark"
        case .expired, .noData: return "questionmark.circle"
        }
    }
}

// The four complication families. Each is a plain view of `WatchComplicationContent` so the watch app can draw them
// too (CI screenshots); the widget extension picks one by family. The watch face tints them: no colour carries meaning.

struct CircularComplicationView: View {
    let content: WatchComplicationContent

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: content.symbolName)
                    .font(.system(size: 16))
                    .widgetAccentable()
                Text(content.temperature)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
    }
}

struct RectangularComplicationView: View {
    let content: WatchComplicationContent

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(content.placeName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Label {
                Text(content.headline).lineLimit(1).minimumScaleFactor(0.8)
            } icon: {
                Image(systemName: content.symbolName)
            }
            .font(.system(size: 15, weight: .semibold))
            .widgetAccentable()
            if !content.detail.isEmpty {
                Text(content.detail)
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
    }
}

struct InlineComplicationView: View {
    let content: WatchComplicationContent

    var body: some View {
        Label(content.inlineText, systemImage: content.symbolName)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.accessibilityLabel)
    }
}

struct CornerComplicationView: View {
    let content: WatchComplicationContent

    var body: some View {
        Image(systemName: content.symbolName)
            .font(.system(size: 22))
            .widgetAccentable()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.accessibilityLabel)
            // The curved text along the corner (last: WidgetKit reads it from the outermost view).
            .widgetLabel(content.inlineText)
    }
}
