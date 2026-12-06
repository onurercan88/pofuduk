import SwiftUI
import PofudukCore

/// "Yarından Sonraki Günler": the 3 days after tomorrow as three columns, from the regular daily forecast.
/// Each column: date, condition icon, a low…high temperature bar on one shared scale, rain chance and wind.
/// At the largest text sizes the columns become rows. VoiceOver reads one sentence per day.
struct NextDaysOutlookCard: View {
    let series: DayOutlookSeries
    @Environment(\.dynamicTypeSize) private var typeSize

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
                // Three narrow columns hold the text up to xxLarge; from xxxLarge on, one row per day.
                if typeSize >= .xxxLarge {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(series.days) { day in DayRow(day: day) }
                    }
                } else {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(series.days) { day in DayColumn(day: day, series: series) }
                    }
                }
                Text("Günlük tahmin; ilerleyen günlerde değişebilir.")
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private func accessibilityTitle(_ day: DayOutlook) -> String { "\(day.dayMonth) \(day.weekday)" }

/// Rain chance and wind, the same two lines in every column so the columns line up.
private struct DayFacts: View {
    let day: DayOutlook

    var body: some View {
        VStack(spacing: 4) {
            Label(day.rainChance.map { "%\($0)" } ?? "–", systemImage: "drop.fill")
                .foregroundStyle((day.rainChance ?? 0) >= 20 ? PofudukColor.accent : PofudukColor.inkSecondary)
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

private struct DayColumn: View {
    let day: DayOutlook
    let series: DayOutlookSeries
    @ScaledMetric(relativeTo: .body) private var barHeight: CGFloat = 96

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                Text(day.weekday).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                Text(day.dayMonth).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            Image(systemName: day.condition.symbolName())
                .symbolRenderingMode(.multicolor)
                .font(.title)
                .padding(.vertical, 2)
            Text(TurkishFormatting.shortTemperature(day.high))
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            TemperatureBar(bar: series.bar(for: day), height: barHeight)
            Text(TurkishFormatting.shortTemperature(day.low))
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.inkSecondary)
            DayFacts(day: day)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.accessibilityLabel(title: accessibilityTitle(day)))
    }
}

/// Rows for the largest text sizes: three narrow columns cannot hold them.
private struct DayRow: View {
    let day: DayOutlook

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: day.condition.symbolName())
                    .symbolRenderingMode(.multicolor)
                    .font(.title)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(day.dayMonth) \(day.weekday)").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                    Text(TurkishFormatting.conditionName(day.condition).sentenceCased)
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                }
            }
            Text("\(TurkishFormatting.shortTemperature(day.high)) / \(TurkishFormatting.shortTemperature(day.low))")
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            if let chance = day.rainChance {
                Label("%\(chance)", systemImage: "drop.fill")
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.accent)
            }
            if let value = day.windValueText, let level = day.windLevelText {
                Label("Rüzgâr: \(level) · \(value)", systemImage: "wind")
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.accessibilityLabel(title: accessibilityTitle(day)))
    }
}

/// A vertical capsule: the track is the shared scale, the filled part is this day's low…high.
private struct TemperatureBar: View {
    /// Fractions of the scale, 0 = bottom.
    let bar: ClosedRange<Double>
    let height: CGFloat

    var body: some View {
        Capsule()
            .fill(PofudukColor.ink.opacity(0.10))
            .frame(width: 12, height: height)
            .overlay(alignment: .bottom) {
                Capsule()
                    .fill(PofudukColor.accent)
                    .frame(width: 12, height: height * (bar.upperBound - bar.lowerBound))
                    .offset(y: -height * bar.lowerBound)
            }
            .accessibilityHidden(true)
    }
}

#Preview("Üç gün") {
    let now = Date()
    let series = DayOutlookEngine().daysAfterTomorrow(in: MockWeatherData.snapshot(.rainyAfternoon, now: now), now: now)
    return ScrollView {
        if let series { NextDaysOutlookCard(series: series).padding() }
    }
}
