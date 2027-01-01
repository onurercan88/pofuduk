import SwiftUI
import WidgetKit
import PofudukCore

/// The home screen widget: Pofuduk dressed for the weather, and one sentence. Everything on it is worked out in Core
/// (`WidgetContent`) from the one stored forecast and the clock. Not called `PofudukWidget`: that is the module's name.
@main
struct PofudukHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PofudukHomeWidgetKind.kind, provider: HomeWidgetProvider()) { entry in
            HomeWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Pofuduk")
        .description("Havayı Pofuduk'tan öğren: kaç derece, yağmur geliyor mu?")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct HomeWidgetEntry: TimelineEntry {
    let date: Date
    let content: WidgetContent
    /// Pofuduk in the look of `content`; nil only in the placeholder.
    var picture: UIImage? = nil
}

struct HomeWidgetProvider: TimelineProvider {
    /// Asked for at once and on any thread, so without the picture, which needs the main thread.
    func placeholder(in context: Context) -> HomeWidgetEntry {
        let now = Date()
        return HomeWidgetEntry(date: now, content: Self.sample(now: now))
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeWidgetEntry) -> Void) {
        let isPreview = context.isPreview
        Task { @MainActor in
            let now = Date()
            let stored = WidgetContent(SharedForecast.read(), at: now)
            // The gallery shows weather: a labelled sample when there is none (any more).
            completion(Self.entry(isPreview && stored.temperature == nil ? Self.sample(now: now) : stored, date: now))
        }
    }

    /// Returns at once. The main thread only draws and is free while the forecast is fetched.
    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeWidgetEntry>) -> Void) {
        Task { @MainActor in
            var stored = SharedForecast.read()
            var fetchFailed = false
            if let place = stored?.snapshot.place, WidgetRefresh.isDue(stored: stored, place: place, now: Date()) {
                let fetched = await WidgetFetcher.shared.refresh(place)
                fetchFailed = !fetched
                stored = SharedForecast.read()   // the app may have stored another one meanwhile, or deleted it
            }
            let now = Date()
            var entries: [HomeWidgetEntry] = []
            for date in WidgetTimeline.entryDates(stored, now: now) {
                entries.append(Self.entry(WidgetContent(stored, at: date), date: date))
            }
            // Nothing stored: the app asks for a new timeline when it stores a forecast.
            let reload = WidgetRefresh.nextReload(stored: stored, now: now, fetchFailed: fetchFailed)
            let policy: TimelineReloadPolicy = reload.map { .after($0) } ?? .never
            completion(Timeline(entries: entries, policy: policy))
        }
    }

    @MainActor
    private static func entry(_ content: WidgetContent, date: Date) -> HomeWidgetEntry {
        HomeWidgetEntry(date: date, content: content, picture: CharacterPicture.image(for: content))
    }

    private static func sample(now: Date) -> WidgetContent {
        WidgetContent(WidgetForecast.sample(now: now), at: WidgetForecast.sampleMoment(now: now))
    }
}

struct HomeWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.showsWidgetContainerBackground) private var hasBackground
    let entry: HomeWidgetEntry

    private var scheme: ColorScheme {
        HomeWidgetLook.scheme(for: entry.content.theme, phone: colorScheme, hasBackground: hasBackground)
    }

    var body: some View {
        HomeWidgetView(content: entry.content, picture: entry.picture, isMedium: family == .systemMedium)
            .environment(\.colorScheme, scheme)
            .containerBackground(for: .widget) {
                HomeWidgetBackground(theme: entry.content.theme, scheme: scheme)
            }
    }
}
