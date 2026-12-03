import SwiftUI
import WidgetKit
import PofudukCore

/// The Pofuduk watch-face complication. Shows the last summary the watch app stored (in the App Group); it makes no
/// request of its own, uses no location, and says so when the data is old (`WatchComplicationContent`, tested in Core).
@main
struct PofudukComplicationWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PofudukComplication.kind, provider: ComplicationProvider()) { entry in
            ComplicationEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Pofuduk")
        .description("Bulunduğun yerin son hava durumu.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct ComplicationEntry: TimelineEntry {
    let date: Date
    let content: WatchComplicationContent
}

struct ComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        entry(glance: Self.sample(at: .now), at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        // The face gallery shows a real-looking sample when there is nothing stored yet.
        let stored = SharedGlance.read()
        let glance = stored ?? (context.isPreview ? Self.sample(at: .now) : nil)
        completion(entry(glance: glance, at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let now = Date()
        let glance = SharedGlance.read()
        let plan = WatchTimelinePlan(glance: glance, now: now)
        let entries = plan.entryDates.map { entry(glance: glance, at: $0) }
        let policy: TimelineReloadPolicy = plan.reloadAfter.map { .after($0) } ?? .atEnd
        completion(Timeline(entries: entries, policy: policy))
    }

    private func entry(glance: WatchGlance?, at date: Date) -> ComplicationEntry {
        ComplicationEntry(date: date, content: WatchComplicationContent(glance: glance, at: date))
    }

    /// Sample weather for the placeholder and the face gallery.
    private static func sample(at now: Date) -> WatchGlance {
        WatchGlanceBuilder.make(snapshot: MockWeatherData.snapshot(.sunny, now: now), now: now)
    }
}

struct ComplicationEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    var body: some View {
        switch family {
        case .accessoryCircular: CircularComplicationView(content: entry.content)
        case .accessoryRectangular: RectangularComplicationView(content: entry.content)
        case .accessoryCorner: CornerComplicationView(content: entry.content)
        default: InlineComplicationView(content: entry.content)
        }
    }
}
