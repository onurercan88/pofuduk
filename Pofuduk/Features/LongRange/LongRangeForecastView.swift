import SwiftUI
import Charts
import PofudukCore

/// Home entry card.
struct LongRangeCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoftCard {
                HStack(spacing: 12) {
                    Text("🔭").font(.title).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Önümüzdeki Günlerde Hava Nasıl?")
                            .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        Text("Gelecek günleri farklı senaryolarla birlikte inceleyelim.")
                            .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(PofudukColor.inkSecondary)
                }
            }
        }
        .buttonStyle(SquishButtonStyle())
    }
}

struct LongRangeForecastView: View {
    let viewModel: LongRangeViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ZStack {
                PofudukGradient.background(for: .cloudy, scheme: colorScheme).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        switch viewModel.state {
                        case .loading:
                            SoftCard {
                                HStack(spacing: 12) {
                                    ProgressView()
                                    Text("Gelecek günleri inceliyorum…")
                                        .font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                                }
                            }
                        case .failed(let message):
                            RetryCard(reason: message) { Task { await viewModel.load() } }
                        case .loaded(let analysis):
                            // The subtitles are on the home screen, so this closes the sheet, like the clothing and
                            // travel screens do.
                            Button { viewModel.narrate(); dismiss() } label: {
                                Label("Pofuduk anlatsın", systemImage: "speaker.wave.2.fill")
                                    .foregroundStyle(PofudukColor.inkInverse)
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            }
                            // A border shape, not a clip: at large text sizes a clip cuts the label's corners.
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
                            .accessibilityHint("Raporu bölüm bölüm anlatır; altyazı ana ekranda görünür.")
                            LongRangeReportView(analysis: analysis, nextDays: viewModel.nextDays)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .refreshable { await viewModel.load() }
            }
            .navigationTitle("Önümüzdeki Günler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
        .task { await viewModel.load() }
    }
}

// MARK: - Report

private struct LongRangeReportView: View {
    let analysis: LongRangeAnalysis
    /// The days after tomorrow, drawn under the overview; nil hides the card.
    let nextDays: DayOutlookSeries?

    private var report: EnsembleReport { analysis.report }

    // Open: the overview, the coming days, the charts and the first week. The rest opens on tap.
    var body: some View {
        header
        overview
        if let nextDays { NextDaysOutlookCard(series: nextDays) }
        ChartsCard(analysis: analysis)
        firstWeek
        folded(.longRange)
        folded(.wind)
        folded(.atmosphere)
        CollapsibleCard(title: "Senaryo uyumu") {
            AgreementList(confidence: analysis.confidence, note: analysis.agreementNote)
        }
        folded(.advice)
        folded(.reliability)
        EnsembleDetailsCard(analysis: analysis)
        sources
    }

    private var header: some View {
        SoftCard {
            HStack(alignment: .top, spacing: 12) {
                CharacterView(appearance: CharacterAppearance(mood: .happy, theme: .cloudy), size: 60,
                              effectsBleed: false, showsEffects: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(analysis.placeName).font(PofudukFont.title).foregroundStyle(PofudukColor.ink)
                    Text("Analiz: \(stamp(report.generatedAt))")
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                    if analysis.isDemo {
                        Badge(text: "Örnek veri — gerçek tahmin değil")
                    } else {
                        // Each model has its own run: they start at different hours and one may be a day behind.
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Model çalıştırmaları (yerel saat):")
                            ForEach(analysis.modelRuns) { item in
                                Text("\(item.name), \(item.members) senaryo: \(stamp(item.run))\(item.isOld ? " · eski" : "")")
                            }
                        }
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                    }
                    if report.isStale || report.isCachedFallback {
                        Badge(text: "Güncel olmayan veri", systemImage: "clock.badge.exclamationmark")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        if let section = analysis.summary.section(.overview) {
            SoftCard {
                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(section.title)
                    BulletList(sentences: section.sentences)
                }
            }
        }
    }

    /// The next three days and days 4 to 7 in one card, each under its own heading.
    @ViewBuilder
    private var firstWeek: some View {
        let parts = [LongRangeSummary.Section.Kind.firstDays, .midRange].compactMap { analysis.summary.section($0) }
        if !parts.isEmpty {
            SoftCard {
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle("İlk bir hafta")
                    ForEach(parts) { part in
                        VStack(alignment: .leading, spacing: 8) {
                            Divider()
                            Text(part.title)
                                .font(PofudukFont.body.weight(.bold)).foregroundStyle(PofudukColor.ink)
                                .accessibilityAddTraits(.isHeader)
                            BulletList(sentences: part.sentences)
                        }
                    }
                }
            }
        }
    }

    /// A section that is only a title until it is tapped.
    @ViewBuilder
    private func folded(_ kind: LongRangeSummary.Section.Kind) -> some View {
        if let section = analysis.summary.section(kind) {
            CollapsibleCard(title: section.title) { BulletList(sentences: section.sentences) }
        }
    }

    private var sources: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Veri kaynağı")
                ForEach(Array((analysis.summary.section(.sources)?.sentences ?? []).enumerated()), id: \.offset) { _, sentence in
                    Text(sentence)
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !analysis.isDemo {
                    sourceLink("NOAA/NCEP model verisi", "https://nomads.ncep.noaa.gov/")
                    ForEach(report.otherModels, id: \.model) { source in
                        if source.model == .gemEnsemble {
                            sourceLink("Kanada GEM: Environment and Climate Change Canada", "https://eccc-msc.github.io/open-data/en/licence/")
                        } else if source.model == .icon {
                            sourceLink("ICON: Deutscher Wetterdienst", "https://www.dwd.de/EN/service/legal_notice/legal_notice_node.html")
                        }
                    }
                    if report.provenance == .openMeteo {
                        // Backup source: its own attribution, and no height data of ours (so no Copernicus notice).
                        sourceLink("Veri: Open-Meteo.com", "https://open-meteo.com/")
                        sourceLink("Lisans: CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/")
                    } else if report.elevationCorrection != nil {
                        sourceLink("Yükseklik: Open-Meteo.com", "https://open-meteo.com/")
                        sourceLink("Lisans: CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/")
                        Text(OpenMeteoElevationProvider.copernicusNotice)
                            .font(.caption2).foregroundStyle(PofudukColor.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(OpenMeteoElevationProvider.copernicusDisclaimer)
                            .font(.caption2).foregroundStyle(PofudukColor.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(PofudukFont.caption)
            .tint(PofudukColor.accent)
        }
    }

    private func sourceLink(_ title: String, _ address: String) -> some View {
        Link(destination: URL(string: address)!) {
            Text(title).frame(minHeight: 44, alignment: .leading)
        }
    }

    private func stamp(_ date: Date) -> String {
        LongRangeFormat.date(date, "d MMMM HH:mm", report.timeZone)
    }
}

private struct CardTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One sentence per line behind a dot: quicker to scan than a block of text.
private struct BulletList: View {
    let sentences: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(sentences.enumerated()), id: \.offset) { _, sentence in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(PofudukColor.accent).accessibilityHidden(true)
                    Text(sentence).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A card that opens on tap, like "Meteorolojik Detaylar".
private struct CollapsibleCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var isExpanded = false

    var body: some View {
        SoftCard {
            DisclosureGroup(isExpanded: $isExpanded) {
                content().padding(.top, 10)
            } label: {
                CardTitle(title)
            }
            .tint(PofudukColor.accent)
        }
    }
}

private enum LongRangeFormat {
    static let turkish = Locale(identifier: "tr_TR")

    static func date(_ date: Date, _ format: String, _ zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = turkish
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(turkish))
    }

    static func day(_ number: Int, in analysis: LongRangeAnalysis) -> String {
        guard let day = analysis.days.first(where: { $0.dayNumber == number }) else { return "" }
        return date(day.date, "d MMM", analysis.report.timeZone)
    }

    /// A few axis labels, so they stay readable on a phone. None on the last two days: it would be cut off.
    static func axisDays(_ analysis: LongRangeAnalysis) -> [Int] {
        let last = analysis.days.last?.dayNumber ?? 0
        return analysis.days.map(\.dayNumber).filter { ($0 - 1) % 5 == 0 && $0 < last - 1 }
    }

    static var valueAxis: some AxisContent {
        AxisMarks { _ in
            AxisGridLine()
            AxisValueLabel().foregroundStyle(PofudukColor.ink)
        }
    }

    static func domain(_ analysis: LongRangeAnalysis) -> ClosedRange<Int> {
        0...((analysis.days.last?.dayNumber ?? 16) + 1)
    }

    /// Axis labels stop growing here: at the largest sizes the dates ran into each other and the first one became
    /// "…". The same information is in the sentences, which grow all the way.
    static let chartTextLimit = DynamicTypeSize.xLarge
}

// MARK: - Charts

private enum LongRangeChart: CaseIterable, Identifiable {
    case temperature, rain, snow, snowDepth, wind, pressure, humidity

    var id: Self { self }

    /// The name on its button.
    var name: String {
        switch self {
        case .temperature: return "Sıcaklık"
        case .rain: return "Yağış"
        case .snow: return "Kar"
        case .snowDepth: return "Kar kalınlığı"
        case .wind: return "Rüzgâr"
        case .pressure: return "Basınç"
        case .humidity: return "Nem"
        }
    }

    /// Whether there is anything to draw. Snow: only when some scenario has it (a source that gives snow
    /// information but has none shows no empty chart).
    func has(_ analysis: LongRangeAnalysis) -> Bool {
        switch self {
        case .temperature: return analysis.days.contains { $0.high != nil }
        case .rain: return analysis.days.contains { $0.rainChance != nil }
        case .snow: return analysis.days.contains { ($0.snowChance ?? 0) > 0 }
        case .snowDepth: return analysis.days.contains { ($0.snowDepthCm ?? 0) >= 1 }
        case .wind: return analysis.days.contains { $0.wind != nil }
        case .pressure: return analysis.days.contains { $0.pressure != nil }
        case .humidity: return analysis.days.contains { $0.humidity != nil }
        }
    }
}

/// All the charts in one card, side by side: swipe, or tap a name, for the next one, so the screen no longer
/// grows with every chart. The card is as tall as its tallest chart.
private struct ChartsCard: View {
    let analysis: LongRangeAnalysis
    @State private var shown: LongRangeChart?

    private var charts: [LongRangeChart] { LongRangeChart.allCases.filter { $0.has(analysis) } }

    var body: some View {
        if !charts.isEmpty {
            SoftCard {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(charts) { chart in button(chart) }
                        }
                    }
                    .scrollIndicators(.hidden)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(charts) { chart in
                                page(chart).containerRelativeFrame(.horizontal)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $shown)
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    private func button(_ chart: LongRangeChart) -> some View {
        let isShown = chart == (shown ?? charts.first)
        return Button {
            withAnimation { shown = chart }
        } label: {
            Text(chart.name)
                .font(PofudukFont.caption.weight(isShown ? .bold : .regular))
                .foregroundStyle(isShown ? PofudukColor.inkInverse : PofudukColor.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(isShown ? PofudukColor.accent : PofudukColor.ink.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    @ViewBuilder
    private func page(_ chart: LongRangeChart) -> some View {
        switch chart {
        case .temperature:
            TemperatureChartPage(analysis: analysis)
        case .rain:
            ShareChartPage(analysis: analysis, title: "Yağış grafiği", share: \.rainChance, spoken: "yağışlı",
                           caption: "Her sütun, o gün en az 1 milimetre yağış gösteren senaryoların payı; yağış miktarı değildir. Soluk sütunlar 8. günden sonrasıdır: yalnız eğilim.")
        case .snow:
            ShareChartPage(analysis: analysis, title: "Kar grafiği", share: \.snowChance, spoken: "karlı",
                           caption: "Her sütun, o gün kar yağışı gösteren senaryoların payı; kar miktarı değildir. Soluk sütunlar 8. günden sonrasıdır: yalnız eğilim.")
        case .snowDepth:
            TrendChartPage(analysis: analysis, title: "Kar kalınlığı grafiği (cm)", seriesName: "Kar kalınlığı",
                           median: \.snowDepthCm, band: \.snowDepthRange, includesZero: true, spokenUnit: "santimetre",
                           caption: "Çizgi, günün sonunda yerdeki kar kalınlığının senaryolar arasındaki orta değeri. Gölgeli alan, senaryoların yüzde 80'inin kaldığı aralık. Model 25–50 kilometre genişliğinde bir ızgara kullanır: sokaktaki kar kalınlığı değildir. 8. günden sonrası yalnız eğilimdir.")
        case .wind:
            TrendChartPage(analysis: analysis, title: "Rüzgâr grafiği (km/sa)", seriesName: "Rüzgâr",
                           median: \.wind, band: \.windRange, includesZero: true, spokenUnit: "kilometre",
                           caption: "Çizgi, günün en kuvvetli rüzgârının senaryolar arasındaki orta değeri. Gölgeli alan, senaryoların yüzde 80'inin kaldığı aralık. 8. günden sonrası yalnız eğilimdir.")
        case .pressure:
            TrendChartPage(analysis: analysis, title: "Basınç grafiği (hPa)", seriesName: "Basınç",
                           median: \.pressure, band: \.pressureRange, includesZero: false, spokenUnit: "hektopaskal",
                           caption: "Çizgi, günlük ortalama deniz seviyesi basıncının orta değeri. Gölgeli alan, senaryoların yüzde 80'inin kaldığı aralık. Düşen basınç çoğunlukla havanın bozulduğunu, yükselen basınç düzeldiğini gösterir; kesin bir kural değildir. 8. günden sonrası yalnız eğilimdir.")
        case .humidity:
            TrendChartPage(analysis: analysis, title: "Nem grafiği (%)", seriesName: "Nem",
                           median: \.humidity, band: \.humidityRange, includesZero: false, spokenUnit: "yüzde",
                           caption: "Çizgi, günlük ortalama bağıl nemin senaryolar arasındaki orta değeri. Gölgeli alan, senaryoların yüzde 80'inin kaldığı aralık. Nem tek başına yağış anlamına gelmez; yüksek nem havanın daha bunaltıcı ya da soğuk hissettirmesine yol açabilir. 8. günden sonrası yalnız eğilimdir.")
        }
    }
}

private struct TemperatureChartPage: View {
    let analysis: LongRangeAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle("Sıcaklık grafiği")
            Chart {
                ForEach(analysis.days) { day in band(day) }
                ForEach(analysis.days) { day in highLine(day) }
                ForEach(analysis.days) { day in lowLine(day) }
            }
            .chartXScale(domain: LongRangeFormat.domain(analysis))
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { LongRangeFormat.valueAxis }
            .chartXAxis {
                AxisMarks(values: LongRangeFormat.axisDays(analysis)) { value in
                    AxisGridLine()
                    AxisValueLabel(anchor: .top) {
                        if let number = value.as(Int.self) { Text(LongRangeFormat.day(number, in: analysis)) }
                    }
                    .foregroundStyle(PofudukColor.ink)
                }
            }
            .frame(height: 180)
            .dynamicTypeSize(...LongRangeFormat.chartTextLimit)
            Text("Düz çizgi gündüz en yüksek, kesik çizgi gece en düşük sıcaklığın orta değeri. Gölgeli alan, en yüksek sıcaklık için senaryoların yüzde 80'inin kaldığı aralık. 8. günden sonrası yalnız eğilimdir.")
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ChartContentBuilder
    private func band(_ day: LongRangeChartDay) -> some ChartContent {
        if let range = day.highRange {
            AreaMark(x: .value("Gün", day.dayNumber),
                     yStart: .value("Alt sınır", range.lowerBound),
                     yEnd: .value("Üst sınır", range.upperBound))
                .foregroundStyle(PofudukColor.accent.opacity(0.18))
        }
    }

    @ChartContentBuilder
    private func highLine(_ day: LongRangeChartDay) -> some ChartContent {
        if let high = day.high {
            LineMark(x: .value("Gün", day.dayNumber), y: .value("Derece", high), series: .value("Seri", "En yüksek"))
                .foregroundStyle(PofudukColor.accent)
                .accessibilityLabel(LongRangeFormat.day(day.dayNumber, in: analysis))
                .accessibilityValue("en yüksek \(Int(high.rounded())) derece")
        }
    }

    @ChartContentBuilder
    private func lowLine(_ day: LongRangeChartDay) -> some ChartContent {
        if let low = day.low {
            LineMark(x: .value("Gün", day.dayNumber), y: .value("Derece", low), series: .value("Seri", "En düşük"))
                .foregroundStyle(PofudukColor.inkSecondary)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                .accessibilityLabel(LongRangeFormat.day(day.dayNumber, in: analysis))
                .accessibilityValue("en düşük \(Int(low.rounded())) derece")
        }
    }
}

/// One bar per day: the share (%) of scenarios that have rain or snow that day.
private struct ShareChartPage: View {
    let analysis: LongRangeAnalysis
    let title: String
    let share: KeyPath<LongRangeChartDay, Int?>
    /// "yağışlı" or "karlı": what the share is of, for VoiceOver (`DayTendency.spokenShare`).
    let spoken: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title)
            Chart {
                ForEach(analysis.days) { day in
                    if let chance = day[keyPath: share] {
                        BarMark(x: .value("Gün", day.dayNumber), y: .value("Senaryo payı", chance),
                                width: .fixed(10))
                            .foregroundStyle(PofudukColor.accent.opacity(day.dayNumber > 7 ? 0.7 : 1))
                            .accessibilityLabel(LongRangeFormat.day(day.dayNumber, in: analysis))
                            .accessibilityValue(DayTendency.spokenShare(chance, spoken))
                    }
                }
            }
            .chartXScale(domain: LongRangeFormat.domain(analysis))
            .chartYScale(domain: 0...100)
            .chartXAxis {
                AxisMarks(values: LongRangeFormat.axisDays(analysis)) { value in
                    // Centred on the day: without grid lines a label starting at its tick reads as the next day.
                    AxisValueLabel(anchor: .top) {
                        if let number = value.as(Int.self) { Text(LongRangeFormat.day(number, in: analysis)) }
                    }
                    .foregroundStyle(PofudukColor.ink)
                }
            }
            .chartYAxis {
                AxisMarks(values: [0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let share = value.as(Int.self) { Text(verbatim: "%\(share)") }
                    }
                    .foregroundStyle(PofudukColor.ink)
                }
            }
            .frame(height: 150)
            .dynamicTypeSize(...LongRangeFormat.chartTextLimit)
            Text(caption)
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One line, the scenarios' median, over a band holding the middle 80 % of them: wind, pressure, humidity, snow depth.
private struct TrendChartPage: View {
    let analysis: LongRangeAnalysis
    let title: String
    let seriesName: String
    let median: KeyPath<LongRangeChartDay, Double?>
    let band: KeyPath<LongRangeChartDay, ClosedRange<Double>?>
    let includesZero: Bool
    let spokenUnit: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(title)
            Chart {
                ForEach(analysis.days) { day in
                    if let range = day[keyPath: band] {
                        AreaMark(x: .value("Gün", day.dayNumber),
                                 yStart: .value("Alt sınır", range.lowerBound),
                                 yEnd: .value("Üst sınır", range.upperBound))
                            .foregroundStyle(PofudukColor.accent.opacity(0.18))
                    }
                }
                ForEach(analysis.days) { day in
                    if let value = day[keyPath: median] {
                        LineMark(x: .value("Gün", day.dayNumber), y: .value("Değer", value),
                                 series: .value("Seri", seriesName))
                            .foregroundStyle(PofudukColor.accent)
                            .accessibilityLabel(LongRangeFormat.day(day.dayNumber, in: analysis))
                            .accessibilityValue("\(seriesName) \(Int(value.rounded())) \(spokenUnit)")
                    }
                }
            }
            .chartXScale(domain: LongRangeFormat.domain(analysis))
            .chartYScale(domain: .automatic(includesZero: includesZero))
            .chartYAxis { LongRangeFormat.valueAxis }
            .chartXAxis {
                AxisMarks(values: LongRangeFormat.axisDays(analysis)) { value in
                    AxisGridLine()
                    AxisValueLabel(anchor: .top) {
                        if let number = value.as(Int.self) { Text(LongRangeFormat.day(number, in: analysis)) }
                    }
                    .foregroundStyle(PofudukColor.ink)
                }
            }
            .frame(height: 150)
            .dynamicTypeSize(...LongRangeFormat.chartTextLimit)
            Text(caption)
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Agreement

private struct AgreementList: View {
    let confidence: ForecastConfidence
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(confidence.periods, id: \.period) { item in
                HStack(alignment: .top, spacing: 10) {
                    // Shape and text, so the meaning never depends on colour.
                    Image(systemName: symbol(item.agreement))
                        .foregroundStyle(PofudukColor.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(item.period)).font(PofudukFont.headline)
                        Text(item.agreement.turkishName).font(PofudukFont.body)
                    }
                    .foregroundStyle(PofudukColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Text(note)
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ period: ForecastPeriod) -> String {
        switch period {
        case .detailed: return "1–3. gün"
        case .midRange: return "4–7. gün"
        case .longRange: return "8–16. gün"
        }
    }

    private func symbol(_ agreement: ForecastAgreement) -> String {
        switch agreement {
        case .high: return "checkmark.circle"
        case .partial: return "circle.lefthalf.filled"
        case .low: return "exclamationmark.triangle"
        case .insufficient: return "questionmark.circle"
        }
    }
}

// MARK: - Details

private struct EnsembleDetailsCard: View {
    let analysis: LongRangeAnalysis
    @State private var isExpanded = false
    @State private var member = 0

    var body: some View {
        SoftCard {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 14) {
                    term("2 m sıcaklık", "Yerden 2 metre yükseklikteki sıcaklık. Günlük hayatta hissettiğine en yakın olanı budur.")
                    term("850 hPa sıcaklığı", "Yaklaşık 1,5 kilometre yukarıdaki sıcaklık. Hava kütlesinin soğuk mu ılık mı olduğunu anlatır; hissedilen sıcaklık değildir.")
                    term("SPAG", "Her çizgi bir senaryonun gündüz en yüksek sıcaklığı. Çizgiler açıldıkça belirsizlik artar.")
                    memberChart
                    term("PXX", "Tek bir senaryoyu seçip çizgisini izleyebilirsin. P00 kontrol senaryosu; diğerleri küçük farklarla başlatılır.")
                    Picker("Senaryo", selection: $member) {
                        ForEach(analysis.memberNumbers, id: \.self) { number in
                            Text(LongRangeAnalysis.memberName(number)).tag(number)
                        }
                    }
                    .pickerStyle(.menu)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)   // the menu keeps one line's height: a second one is cut
                    term("AVG ve SPR", "AVG senaryoların ortalaması. SPR, senaryoların ortalama çevresindeki yayılımı; küçük olması tahminin doğru çıkacağını garanti etmez.")
                    table
                    term("Model karşılaştırması", comparisonText)
                }
                .padding(.top, 10)
            } label: {
                CardTitle("Meteorolojik Detaylar")
            }
            .tint(PofudukColor.accent)
        }
    }

    /// What the two models say about each other; without a second model the card says there is none.
    private var comparisonText: String {
        let lines = LongRangeWeatherSummaryEngine().comparison(analysis.report)
        if !lines.isEmpty { return lines.joined(separator: " ") }
        return analysis.report.secondModel == nil && analysis.report.otherModels.isEmpty
            ? "Henüz yok: bu rapor yalnız NOAA GEFS senaryolarına dayanıyor."
            : "Modeller karşılaştırılamadı: ortak gün yetersiz."
    }

    /// The chosen member is drawn last, on top of the others.
    private var drawingOrder: [Int] {
        analysis.memberNumbers.filter { $0 != member } + analysis.memberNumbers.filter { $0 == member }
    }

    private var memberChart: some View {
        Chart {
            ForEach(drawingOrder, id: \.self) { number in
                ForEach(analysis.days) { day in memberPoint(day, number) }
            }
        }
        .chartXScale(domain: LongRangeFormat.domain(analysis))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis { LongRangeFormat.valueAxis }
        .chartXAxis {
            AxisMarks(values: LongRangeFormat.axisDays(analysis)) { value in
                AxisValueLabel(anchor: .top) {
                    if let number = value.as(Int.self) { Text(LongRangeFormat.day(number, in: analysis)) }
                }
                .foregroundStyle(PofudukColor.ink)
            }
        }
        .frame(height: 180)
        .dynamicTypeSize(...LongRangeFormat.chartTextLimit)
        // 31 lines can't be read aloud; the table below carries the numbers.
        .accessibilityHidden(true)
    }

    @ChartContentBuilder
    private func memberPoint(_ day: LongRangeChartDay, _ number: Int) -> some ChartContent {
        if let value = day.memberHighs[number] {
            let isChosen = number == member
            LineMark(x: .value("Gün", day.dayNumber), y: .value("Derece", value), series: .value("Senaryo", number))
                .foregroundStyle(isChosen ? PofudukColor.accent : PofudukColor.inkSecondary.opacity(0.22))
                .lineStyle(StrokeStyle(lineWidth: isChosen ? 3 : 1))
        }
    }

    private var table: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(analysis.days) { day in
                if let mean = day.highMean, let spread = day.highSpread {
                    Text(row(day, mean: mean, spread: spread))
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func row(_ day: LongRangeChartDay, mean: Double, spread: Double) -> String {
        var text = "\(LongRangeFormat.day(day.dayNumber, in: analysis)): AVG \(LongRangeFormat.number(mean))°, SPR \(LongRangeFormat.number(spread))°"
        if let upper = day.upperAir { text += ", 850 hPa \(LongRangeFormat.number(upper))°" }
        if let chosen = day.memberHighs[member] {
            text += ", \(LongRangeAnalysis.memberName(member)) \(LongRangeFormat.number(chosen))°"
        }
        return text
    }

    private func term(_ name: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            Text(explanation)
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Demo") {
    let viewModel = LongRangeViewModel()
    viewModel.place = { MockWeatherData.istanbul }
    viewModel.snapshot = { MockWeatherData.snapshot(.rainyAfternoon, now: Date()) }
    viewModel.service = { LongRangeForecastService.demo(now: { Date() }) }
    return LongRangeForecastView(viewModel: viewModel)
}
