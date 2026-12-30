import SwiftUI
import PofudukCore

/// Home entry card: the next match in a few words.
struct MatchDayCard: View {
    let viewModel: MatchDayViewModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoftCard {
                HStack(spacing: 12) {
                    Text("⚽").font(.title).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(MatchDayTexts.title).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        content
                    }
                    .font(PofudukFont.caption)
                    .foregroundStyle(PofudukColor.inkSecondary)
                    .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(PofudukColor.inkSecondary)
                }
            }
        }
        .buttonStyle(SquishButtonStyle())
    }

    @ViewBuilder private var content: some View {
        switch viewModel.state {
        case .noClub:
            Text(MatchDayTexts.chooseClub)
        case .loading:
            name
            Text(MatchDayTexts.loading)
        case .failed(let reason):
            name
            Text(reason)
        case .loaded(let report):
            let overview = report.overview
            Text(overview.title).font(PofudukFont.body.weight(.semibold)).foregroundStyle(PofudukColor.ink)
            if let when = overview.when { Text(when).foregroundStyle(PofudukColor.ink) }
            MatchDaySummary(overview: overview)
            ForEach(overview.notices, id: \.self) { Text($0) }
        }
    }

    private var name: some View {
        Text(viewModel.club?.name ?? "").font(PofudukFont.body.weight(.semibold)).foregroundStyle(PofudukColor.ink)
    }
}

/// "Maç saatinde 12° · yağmur ihtimali %60" with its symbol.
private struct MatchDaySummary: View {
    let overview: MatchDayOverview

    var body: some View {
        if let summary = overview.summary {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let condition = overview.condition {
                    WeatherIcon(condition: condition, isDay: overview.isDay).accessibilityHidden(true)
                }
                Text(summary)
            }
        }
    }
}

/// "Maç Günü": the next match, the weather at its ground and the coming days there. Without a club, the club list.
struct MatchDayView: View {
    let viewModel: MatchDayViewModel
    let onSelect: (Club?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var isChoosingClub = false

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.club == nil {
                    ClubPickerView(selected: nil, onSelect: onSelect)
                } else {
                    match
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
            .navigationDestination(isPresented: $isChoosingClub) {
                ClubPickerView(selected: viewModel.club) { club in
                    isChoosingClub = false
                    onSelect(club)
                }
            }
        }
        .task { await viewModel.load() }
    }

    private var match: some View {
        ZStack {
            PofudukGradient.background(for: .cloudy, scheme: colorScheme).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    if let club = viewModel.club { ClubFigure(club: club) }
                    switch viewModel.state {
                    case .noClub, .loading:
                        SoftCard {
                            HStack(spacing: 12) {
                                ProgressView()
                                Text(MatchDayTexts.loading).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                            }
                        }
                    case .failed(let reason):
                        RetryCard(title: MatchDayTexts.failureTitle, reason: reason) { Task { await viewModel.load() } }
                    case .loaded(let report):
                        MatchDayReportView(report: report) { viewModel.narrate(); dismiss() }
                    }
                    Button(MatchDayTexts.changeClub) { isChoosingClub = true }
                        .font(PofudukFont.headline).foregroundStyle(PofudukColor.accent)
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .refreshable { await viewModel.load(forceRefresh: true) }
        }
        .navigationTitle(MatchDayTexts.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Pofuduk at the top of the screen, in the scarf of the chosen club. Above the card, not beside its text: that needs the
/// whole width at the large text sizes.
private struct ClubFigure: View {
    let club: Club

    var body: some View {
        CharacterView(appearance: CharacterAppearance(mood: .happy, theme: .cloudy), size: 140,
                      effectsBleed: false, showsEffects: false, clubScarf: club.scarf)
            .padding(.top, -8)
            .padding(.bottom, -14)   // he stands on the card
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(MatchDayTexts.scarfLabel(club: club.name))
            .accessibilityAddTraits(.isImage)
            // Without a scarf he says nothing new.
            .accessibilityHidden(club.scarf == nil)
    }
}

// MARK: - Report

private struct MatchDayReportView: View {
    let report: MatchDayReport
    let onTell: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var overview: MatchDayOverview { report.overview }
    private var isDemo: Bool { report.facts.snapshot?.source == .demo }

    var body: some View {
        header
        // The subtitles are on the home screen, so this closes the sheet, like the long-range screen does.
        Button(action: onTell) {
            Label(MatchDayTexts.tell, systemImage: "speaker.wave.2.fill")
                .foregroundStyle(PofudukColor.inkInverse)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
        .accessibilityHint("Altyazı ana ekranda görünür.")
        if !overview.hours.isEmpty { hours }
        card(MatchDayTexts.commentTitle) {
            Text(report.briefing.sentences.joined(separator: " "))
                .font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
        }
        if !overview.comingDays.isEmpty { comingDays }
        sources
    }

    private var header: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 6) {
                if let competition = overview.competition {
                    Text(competition).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                }
                Text(overview.title).font(PofudukFont.title).foregroundStyle(PofudukColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if let when = overview.when { Text(when).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink) }
                if let clock = overview.groundClock { small(clock) }
                if let place = overview.place { small(place) }
                MatchDaySummary(overview: overview)
                    .font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                    .padding(.top, 4)
                ForEach(overview.notices, id: \.self) { Badge(text: $0) }
            }
        }
    }

    private var hours: some View {
        card(MatchDayTexts.forecastTitle) {
            ScrollView(.horizontal) {
                HStack(spacing: 20) {
                    ForEach(overview.hours) { hour in
                        VStack(spacing: 6) {
                            Text(hour.isKickoff ? "⚽" : " ").font(PofudukFont.caption)
                            Text(hour.clock).font(PofudukFont.caption.weight(hour.isKickoff ? .bold : .medium))
                                .foregroundStyle(hour.isKickoff ? PofudukColor.ink : PofudukColor.inkSecondary)
                            WeatherIcon(condition: hour.condition, isDay: hour.isDay).font(.title3).frame(height: 26)
                            Text(hour.temperature).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                            Text(hour.chance.map { "%\($0)" } ?? " ").font(PofudukFont.caption).foregroundStyle(PofudukColor.accent)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(hour.accessibilityLabel)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var comingDays: some View {
        // "Cumartesi" does not fit beside the temperatures at the largest text sizes.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return card(MatchDayTexts.comingTitle) {
            ForEach(overview.comingDays) { day in
                layout {
                    WeatherIcon(condition: day.condition, isDay: day.isDay).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.name).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                        small(day.words)
                    }
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Text(day.temperatures).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.accessibilityLabel)
            }
            small(overview.comingNote)
        }
    }

    private var sources: some View {
        VStack(spacing: 6) {
            SourceFooter(snapshot: report.facts.snapshot, isStale: false, clockZone: .current)
            VStack(spacing: 4) {
                if !isDemo {
                    if report.facts.past != nil {
                        Link(destination: URL(string: "https://open-meteo.com/")!) {
                            Text("Son günler (hava modelinin hesabı): Open-Meteo.com (CC BY 4.0)").underline()
                        }
                    }
                    Text(MatchDayTexts.fixturesUpdated(report.facts.fixturesUpdatedAt, timeZone: .current))
                }
                Text(MatchDayTexts.disclaimer)
            }
            .font(.system(.caption2, design: .rounded))
            .foregroundStyle(PofudukColor.ink)
            .multilineTextAlignment(.center)
        }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                    .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }
}
