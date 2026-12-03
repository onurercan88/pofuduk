import SwiftUI
import PofudukCore

/// The only screen: Pofuduk, the temperature, one short sentence, when the data is from, and the sources.
/// It scrolls (large text sizes, the sources at the bottom). Time passes by itself: freshness is recomputed every minute.
/// Opening it fetches a forecast of its own when the stored one (the iPhone's or an earlier own) is no longer fresh.
struct RootView: View {
    let store: GlanceStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Read here (not inside the timeline closure) so a new glance from the iPhone redraws at once.
        let glance = store.glance
        TimelineView(.everyMinute) { context in
            let now = store.now(context.date)
            ZStack {
                WatchBackground.gradient(for: backgroundTheme(glance, now)).ignoresSafeArea()
                ScrollViewReader { proxy in
                    ScrollView {
                        content(glance, now: now)
                    }
                    #if DEBUG
                    // CI screenshots of the parts below the fold: `-pofuduk.watchScrollTo summary` or `sources`.
                    .task {
                        guard let target = UserDefaults.standard.string(forKey: "pofuduk.watchScrollTo") else { return }
                        try? await Task.sleep(for: .seconds(1))
                        proxy.scrollTo(target, anchor: .top)
                    }
                    #endif
                }
            }
        }
        .task { await store.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.refresh() }
        }
    }

    @ViewBuilder
    private func content(_ glance: WatchGlance?, now: Date) -> some View {
        #if DEBUG
        if store.showsComplicationGallery {
            ComplicationGallery()
        } else {
            screen(glance, now: now)
        }
        #else
        screen(glance, now: now)
        #endif
    }

    /// What the watch is doing about the old or missing reading goes next to it: above an old reading, below the
    /// character when there is none.
    @ViewBuilder
    private func screen(_ glance: WatchGlance?, now: Date) -> some View {
        VStack(spacing: 8) {
            if let glance {
                FetchStatusView(store: store)
                GlanceView(glance: glance, now: now)
            } else {
                NoDataView(showsMessage: store.fetchStatus == .idle)
                FetchStatusView(store: store)
            }
        }
    }

    private func backgroundTheme(_ glance: WatchGlance?, _ now: Date) -> WeatherTheme {
        guard let glance, glance.showsWeather(at: now) else { return .cloudy }
        return glance.theme
    }
}

struct GlanceView: View {
    static let sourcesID = "sources"
    static let summaryID = "summary"

    let glance: WatchGlance
    let now: Date
    /// The temperature grows with the text size setting.
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 42
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let freshness = glance.freshness(at: now)
        VStack(spacing: 8) {
            // One reading for VoiceOver: place, temperature, sentence and the age of the data.
            VStack(spacing: 6) {
                header
                if freshness == .expired {
                    expiredBlock
                } else {
                    weatherBlock(stale: freshness == .stale)
                }
                FreshnessLabel(glance: glance, now: now)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glance.accessibilityLabel(at: now))

            if freshness != .expired {
                SourcesSection(glance: glance).id(Self.sourcesID)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(glance.placeName)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let note = glance.locationNote {
                Label(note, systemImage: "location.slash")
                    .font(.caption2)
                    .foregroundStyle(PofudukColor.inkSecondary)
            }
            if glance.isDemo {
                Label("Örnek veri", systemImage: "exclamationmark.triangle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PofudukColor.highlight)
            }
        }
    }

    /// Pofuduk beside the temperature (so the sentence is on the first screen); stacked at accessibility text sizes.
    private func weatherBlock(stale: Bool) -> some View {
        VStack(spacing: 6) {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    figure
                    readings(stale: stale, alignment: .center)
                }
            } else {
                HStack(spacing: 8) {
                    figure
                    readings(stale: stale, alignment: .leading)
                }
            }
            // The day's range is in the sentence (the same wording as the iPhone), so no separate low/high line.
            if !glance.summary.isEmpty {
                Text(glance.summary)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(Self.summaryID)
            }
        }
    }

    private var figure: some View {
        CharacterView(appearance: CharacterAppearance(mood: glance.mood, theme: glance.theme),
                      size: 56, effectsBleed: false, showsEffects: false)
    }

    private func readings(stale: Bool, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(TurkishFormatting.shortTemperature(glance.temperature))
                .font(.system(size: temperatureSize, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .opacity(stale ? 0.8 : 1)
            Label(glance.conditionTitle, systemImage: glance.condition.symbolName(isDay: glance.isDay))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var expiredBlock: some View {
        VStack(spacing: 6) {
            CharacterView(appearance: CharacterAppearance(mood: .error, theme: .cloudy),
                          size: 72, effectsBleed: false, showsEffects: false)
            Text(WatchGlance.expiredMessage)
                .font(.footnote)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Güncelleme: 14.30" when fresh; an icon and words when old (never colour alone).
struct FreshnessLabel: View {
    let glance: WatchGlance
    let now: Date

    var body: some View {
        switch glance.freshness(at: now) {
        case .fresh:
            Label(glance.freshnessLine(at: now), systemImage: "clock")
                .font(.caption2)
                .foregroundStyle(PofudukColor.inkSecondary)
        case .stale:
            Label(glance.freshnessLine(at: now), systemImage: "clock.badge.exclamationmark")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(PofudukColor.highlight)
                .multilineTextAlignment(.center)
        case .expired:
            EmptyView()
        }
    }
}

/// Nothing is stored yet (the first moments after the app opens, before the fetch has started or while it runs).
struct NoDataView: View {
    /// Off while the fetch status says what is going on.
    let showsMessage: Bool

    var body: some View {
        VStack(spacing: 8) {
            CharacterView(appearance: CharacterAppearance(mood: .idle, theme: .cloudy),
                          size: 80, effectsBleed: false, showsEffects: false)
            if showsMessage {
                Text(WatchGlance.noDataMessage)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The watch fetching a forecast of its own: a short "working" line, or what went wrong with a button to try again
/// (or to give the location permission, after Pofuduk's own explanation).
struct FetchStatusView: View {
    let store: GlanceStore

    var body: some View {
        switch store.fetchStatus {
        case .idle:
            EmptyView()
        case .working:
            // Stacked: a spinner in a row stretches across the watch and pushes the text aside.
            VStack(spacing: 4) {
                ProgressView()
                Text("Hava durumu alınıyor…")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        case .problem(let problem):
            VStack(spacing: 6) {
                Text(problem.message)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(problem.actionTitle) {
                    Task { await store.refresh(userInitiated: true, askPermission: problem.asksForPermission) }
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

/// Data sources, as the iPhone's footer shows them: Apple Weather mark + legal page, Open-Meteo "CC BY 4.0", demo label.
struct SourcesSection: View {
    let glance: WatchGlance

    var body: some View {
        let credits = glance.sourceCredits()
        let usesApple = credits.contains { $0.kind == .appleWeather }
        VStack(spacing: 4) {
            Text("Kaynaklar")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(PofudukColor.inkSecondary)
            if usesApple {
                AppleWeatherMark(attribution: glance.attribution)
            }
            ForEach(credits.indices, id: \.self) { index in
                let credit = credits[index]
                if let url = credit.url {
                    Link(credit.text, destination: url)
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .underline()
                } else {
                    Text(credit.text).font(.caption2)
                }
            }
            if usesApple {
                // A link may not open on the watch, so the address is written out as well.
                Text(glance.attribution?.legalPageURL.absoluteString ?? WatchGlance.appleLegalPage.absoluteString)
                    .font(.system(size: 9))
                    .foregroundStyle(PofudukColor.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            if !glance.isDemo {
                Text(WatchGlance.disclaimer)
                    .font(.system(size: 9))
                    .foregroundStyle(PofudukColor.inkSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}

/// The Apple Weather mark the iPhone received from WeatherKit; its name as text if it can't be loaded.
struct AppleWeatherMark: View {
    let attribution: WatchAppleAttribution?

    var body: some View {
        let name = attribution?.serviceName ?? "Apple Weather"
        // The watch is always dark: the dark variant is the one made for dark backgrounds.
        AsyncImage(url: attribution?.markDarkURL) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Text(name).font(.caption2.weight(.semibold))
        }
        .frame(height: 12)
        .accessibilityLabel(name)
    }
}
