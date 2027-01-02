import SwiftUI
import PofudukCore

/// "Yarından Sonraki Günler": every day after tomorrow the regular daily forecast has, then the days the long-range
/// report has after it (up to day 16), one column each, side by side; the row scrolls sideways, so more days never make
/// the screen longer.
/// Each column: date, condition icon with a word under it, a low…high temperature bar on one shared scale, rain chance
/// and wind. A day of the report is only a tendency and looks like one: a pale bar and the word "eğilim".
/// The columns widen with the text size. VoiceOver reads one sentence per day.
struct NextDaysOutlookCard: View {
    let series: DayOutlookSeries
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 92

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Yarından Sonraki Günler")
                        .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(series.title)
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                        .accessibilityLabel(series.spokenTitle)
                }
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(series.days) { day in
                            DayColumn(day: day, bar: series.bar(for: day), chance: day.rainChance,
                                      label: day.accessibilityLabel(title: accessibilityTitle(day))) {
                                WeatherIcon(condition: day.condition)
                            }
                            .frame(width: columnWidth)
                        }
                        ForEach(series.tendencies) { day in
                            DayColumn(day: day, bar: series.bar(for: day), chance: day.chance,
                                      chanceIsSnow: day.symbol == .snow, isTendency: true,
                                      label: day.accessibilityLabel(title: accessibilityTitle(day))) {
                                TendencyIcon(symbol: day.symbol)
                            }
                            .frame(width: columnWidth)
                        }
                    }
                }
                .accessibilityIdentifier("next-days-row")
                Text(series.note)
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private func accessibilityTitle(_ day: any DayColumnFacts) -> String { "\(day.dayMonth) \(day.weekday)" }

/// Rain chance and wind, the same two lines in every column so the columns line up.
private struct DayFacts: View {
    let day: any DayColumnFacts
    let chance: Int?
    /// The chance is one of snow: said by the small symbol beside it.
    let chanceIsSnow: Bool

    var body: some View {
        VStack(spacing: 4) {
            Label(chance.map { "%\($0)" } ?? "–", systemImage: chanceIsSnow ? "snowflake" : "drop.fill")
                .foregroundStyle((chance ?? 0) >= 20 ? PofudukColor.accent : PofudukColor.inkSecondary)
            Label(day.windValueText ?? "–", systemImage: "wind")
                .foregroundStyle(PofudukColor.inkSecondary)
            // The strength in words too; bold from "kuvvetli" up, so it never relies on the number alone.
            Text(day.windLevelText ?? " ")
                .fontWeight((day.wind ?? .light) >= .strong ? .bold : .regular)
                .foregroundStyle((day.wind ?? .light) >= .strong ? PofudukColor.ink : PofudukColor.inkSecondary)
        }
        .font(PofudukFont.caption)
        .labelStyle(CompactLabelStyle())
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Icon and text side by side, no extra gap, so "%40" and "28 km/sa" fit a narrow column.
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// What takes the place of the weather icon on a day of the report: a drop, a snowflake or both when that is likely,
/// otherwise the sky like everywhere else, or a thermometer when the report has no clouds for the day.
private struct TendencyIcon: View {
    let symbol: DayTendency.Symbol

    var body: some View {
        switch symbol {
        case .rain: drop
        case .snow: flake
        case .rainOrSnow: HStack(spacing: 2) { drop; flake }.imageScale(.small).fixedSize()
        case .clear: WeatherIcon(condition: .clear)
        case .partlyCloudy: WeatherIcon(condition: .partlyCloudy)
        case .cloudy: WeatherIcon(condition: .cloudy)
        case .neutral: Image(systemName: "thermometer.medium").foregroundStyle(PofudukColor.inkSecondary)
        }
    }

    private var drop: some View { Image(systemName: "drop.fill").foregroundStyle(PofudukColor.iconRain) }
    private var flake: some View { Image(systemName: "snowflake").foregroundStyle(PofudukColor.iconSnow) }
}

private struct DayColumn<Icon: View>: View {
    let day: any DayColumnFacts
    /// This day's low…high as fractions of the shared scale.
    let bar: ClosedRange<Double>
    let chance: Int?
    var chanceIsSnow = false
    var isTendency = false
    /// What VoiceOver reads for the whole column.
    let label: String
    @ViewBuilder let icon: () -> Icon
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 96

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                Text(day.weekday).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                Text(day.dayMonth).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            // The same height for every icon and one line for every word (a long one shrinks), so that the bars of all
            // columns stand side by side.
            WeatherIcon(condition: .rain).hidden().overlay { icon() }
                .font(.title)
                .padding(.vertical, 2)
            Text(verbatim: " ")
                .frame(maxWidth: .infinity)
                .overlay { Text(day.shortName).lineLimit(1).minimumScaleFactor(0.7) }
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
            Text(TurkishFormatting.shortTemperature(day.high))
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            TemperatureBar(bar: bar, height: barHeight, isPale: isTendency)
            Text(TurkishFormatting.shortTemperature(day.low))
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.inkSecondary)
            DayFacts(day: day, chance: chance, chanceIsSnow: chanceIsSnow)
                .padding(.top, 2)
            // Last in the column: anywhere above it would push the bar out of line with the other days.
            if isTendency {
                Text(DayTendency.word)
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(PofudukColor.ink.opacity(0.08), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A vertical capsule: the track is the shared scale, the filled part is this day's low…high.
private struct TemperatureBar: View {
    /// Fractions of the scale, 0 = bottom.
    let bar: ClosedRange<Double>
    let height: CGFloat
    /// A tendency: a pale filling, its outline keeps it readable on the track.
    let isPale: Bool

    var body: some View {
        Capsule()
            .fill(PofudukColor.ink.opacity(0.10))
            .frame(width: 12, height: height)
            .overlay(alignment: .bottom) {
                Capsule()
                    .fill(PofudukColor.accent.opacity(isPale ? 0.3 : 1))
                    .overlay(Capsule().strokeBorder(PofudukColor.accent.opacity(isPale ? 0.8 : 0), lineWidth: 1))
                    .frame(width: 12, height: height * (bar.upperBound - bar.lowerBound))
                    .offset(y: -height * bar.lowerBound)
            }
            .accessibilityHidden(true)
    }
}

#Preview("Sonraki günler") {
    let now = Date()
    let series = DayOutlookEngine().daysAfterTomorrow(in: MockWeatherData.snapshot(.rainyAfternoon, now: now), now: now)
    return ScrollView {
        if let series { NextDaysOutlookCard(series: series).padding() }
    }
}
