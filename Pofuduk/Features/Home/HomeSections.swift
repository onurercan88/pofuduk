import SwiftUI
import PofudukCore
import WeatherKit

struct HomeHeader: View {
    let viewModel: HomeViewModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Spacer(); buttons }
                    info
                }
            } else {
                HStack(alignment: .top) {
                    info
                    Spacer()
                    buttons
                }
            }
        }
        .padding(.top, 8)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let place = viewModel.snapshot?.place {
                Button { viewModel.openLocationPicker() } label: {
                    Label(place.displayName, systemImage: place.source == .gps ? "location.fill" : "mappin.and.ellipse")
                        .font(PofudukFont.title)
                        .foregroundStyle(PofudukColor.ink)
                        .labelStyle(.titleAndIcon)
                        .tallerTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityHint(viewModel.isDemoMode ? "" : "Konumu değiştir")
                TimelineView(.everyMinute) { context in
                    let date = viewModel.headerDate(context.date)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(TurkishFormatting.longDate(date, timeZone: place.timeZone)) · \(TurkishFormatting.clockTime(date, timeZone: place.timeZone))")
                            .font(PofudukFont.caption)
                            .foregroundStyle(PofudukColor.ink)
                        // In here because a forecast also gets old while it is on screen.
                        if viewModel.isStale {
                            Badge(text: "Güncel olmayabilir", systemImage: "clock.badge.exclamationmark")
                                .padding(.top, 4)
                        }
                    }
                }
            } else {
                // Without a forecast, too, this is where another place is chosen.
                Button { viewModel.openLocationPicker() } label: {
                    Text("Pofuduk").font(PofudukFont.title).foregroundStyle(PofudukColor.ink).tallerTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityHint(viewModel.isDemoMode ? "" : "Konumu değiştir")
            }
            if viewModel.isDemo && !viewModel.hidesDemoChrome {
                Badge(text: "Örnek veri — gerçek tahmin değil", systemImage: "info.circle")
                    .padding(.top, 4)
            }
            if viewModel.isApproximateLocation {
                Badge(text: "Yaklaşık konum (IP)", systemImage: "network")
                    .padding(.top, 4)
            }
            if viewModel.isLastKnownLocation {
                Badge(text: "Son bilinen konum · yenilemek için aşağı çek", systemImage: "location.slash")
                    .padding(.top, 4)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            RoundIconButton(systemImage: "gearshape.fill", label: "Ayarlar") {
                viewModel.showSettings = true
            }
            RoundIconButton(systemImage: viewModel.isSoundOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                            label: viewModel.isSoundOn ? "Sesi kapat" : "Sesi aç") {
                viewModel.toggleSound()
            }
        }
    }
}

private extension View {
    /// The name in the header is only about 28 pt high: taps just above and below it count, too, and nothing moves for it.
    func tallerTapArea() -> some View {
        padding(.vertical, 8).contentShape(Rectangle()).padding(.vertical, -8)
    }
}

struct HourlyTimeline: View {
    let hours: [HourlyForecast]
    /// For the sunrise and sunset times: no sun after dark.
    let daily: [DailyForecast]
    let timeZone: TimeZone
    let details: HourlyCardDetails
    @Environment(\.dynamicTypeSize) private var typeSize

    private func isDay(_ hour: HourlyForecast) -> Bool {
        daily.isDaylight(at: hour.time.addingTimeInterval(1800), timeZone: timeZone)
    }

    /// Without it no line is kept for the rain chance: the figures below would float away from the hours.
    private var anyRain: Bool { hours.contains { ($0.precipitationProbability ?? 0) >= 20 } }

    var body: some View {
        SoftCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Saatlik").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                ScrollView(.horizontal) {
                    HStack(spacing: 16) {
                        ForEach(Array(hours.enumerated()), id: \.element.id) { index, hour in
                            VStack(spacing: 6) {
                                Text(index == 0 ? "Şimdi" : TurkishFormatting.clockTime(hour.time, timeZone: timeZone))
                                    .font(PofudukFont.caption)
                                    .foregroundStyle(PofudukColor.inkSecondary)
                                WeatherIcon(condition: hour.condition, isDay: isDay(hour))
                                    .font(.title3)
                                    .frame(height: 26)
                                Text(TurkishFormatting.shortTemperature(hour.temperature))
                                    .font(PofudukFont.headline)
                                    .foregroundStyle(PofudukColor.ink)
                                if let p = hour.precipitationProbability, p >= 20 {
                                    Text("%\(p)").font(PofudukFont.caption).foregroundStyle(PofudukColor.accent)
                                } else if anyRain {
                                    Text(" ").font(PofudukFont.caption)
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(accessibilityText(hour, isNow: index == 0))
                        }
                    }
                }
                .scrollIndicators(.hidden)
                figures
            }
        }
    }

    private var figures: some View {
        // At the accessibility sizes each figure has a line of its own, so that none is torn apart.
        let separator = typeSize.isAccessibilitySize ? "\n" : " · "
        return VStack(alignment: .leading, spacing: 4) {
            if !details.range.isEmpty {
                Text(details.range.joined(separator: separator)).foregroundStyle(PofudukColor.ink)
            }
            Text(details.air.joined(separator: separator)).foregroundStyle(PofudukColor.inkSecondary)
        }
        .font(PofudukFont.caption)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(details.accessibilityLabel)
    }

    private func accessibilityText(_ hour: HourlyForecast, isNow: Bool) -> String {
        let time = isNow ? "Şimdi" : "Saat \(TurkishFormatting.clockTime(hour.time, timeZone: timeZone))"
        var text = "\(time), \(TurkishFormatting.temperature(hour.temperature)), \(TurkishFormatting.conditionName(hour.condition, isDay: isDay(hour)))"
        if let p = hour.precipitationProbability, p >= 20 { text += ", yağış ihtimali yüzde \(p)" }
        return text
    }
}

struct TomorrowCard: View {
    let day: DayOutlook
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                // At the largest text sizes the temperature drops below the name instead of squeezing beside it.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    HStack(spacing: 14) {
                        // With the four parts below, one big icon would paint the whole day with one of them.
                        if day.parts.isEmpty {
                            WeatherIcon(condition: day.condition)
                                .font(.largeTitle)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Yarın").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                            Text(day.headline)
                                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !typeSize.isAccessibilitySize { Spacer() }
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                        Text("\(TurkishFormatting.shortTemperature(day.high)) / \(TurkishFormatting.shortTemperature(day.low))")
                            .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        if day.parts.isEmpty, let p = day.rainChance, p >= 20 {
                            Label("%\(p)", systemImage: "drop.fill").font(PofudukFont.caption).foregroundStyle(PofudukColor.accent)
                        }
                    }
                }
                if !day.parts.isEmpty { partsGrid }
                if let value = day.windValueText, let level = day.windLevelText {
                    // The strength is a word as well as a number, and a stronger wind is drawn bolder.
                    Label("Rüzgâr: \(level) · \(value)", systemImage: "wind")
                        .font(PofudukFont.caption.weight((day.wind ?? .light) >= .strong ? .bold : .medium))
                        .foregroundStyle((day.wind ?? .light) >= .strong ? PofudukColor.ink : PofudukColor.inkSecondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.accessibilityLabel(title: "Yarın"))
    }

    /// Morning, afternoon, evening, night: four across, two across with larger text, one under another at the
    /// accessibility sizes, so no word is broken.
    private var partsGrid: some View {
        let across = typeSize.isAccessibilitySize ? 1 : (typeSize > .xLarge ? 2 : 4)
        return VStack(spacing: 6) {
            ForEach(Array(stride(from: 0, to: day.parts.count, by: across)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(day.parts[start..<min(start + across, day.parts.count)]) { part in
                        cell(part)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)  // the cells of a row are equally tall
            }
        }
    }

    private func cell(_ part: DayQuarter) -> some View {
        VStack(spacing: 4) {
            Text(part.slot.turkishName).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            WeatherIcon(condition: part.condition, isDay: part.isDay)
                .font(.title3)
                .frame(minHeight: 26)
            Text(TurkishFormatting.shortTemperature(part.temperature))
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            Text(part.shortName)
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                .multilineTextAlignment(.center)
            if let p = part.rainChance, p >= 20 {
                Text("%\(p)").font(PofudukFont.caption).foregroundStyle(PofudukColor.accent)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A lighter box than the card, not a tinted one: the tint took the small text under 4.5:1 on grey skies.
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(PofudukColor.accent.opacity(0.18), lineWidth: 1))
    }
}

struct AdviceSection: View {
    let items: [String]

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Pofuduk'un önerileri", systemImage: "sparkles")
                    .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(PofudukColor.accent).frame(width: 6, height: 6).padding(.top, 7)
                        Text(item).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                    }
                }
            }
        }
    }
}

/// Official MGM status; abroad, where the official warnings are. Never shows a warning unless it came from an authorized
/// official source.
struct MGMStatusCard: View {
    let availability: WarningAvailability?
    let source: OfficialWarningSource

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                Label(source.title, systemImage: "checkmark.shield")
                    .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                switch availability {
                case .unavailable(let reason, let page)?:
                    Text(reason).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    Link(destination: page) {
                        Label(source.linkTitle, systemImage: "arrow.up.right.square")
                            .font(PofudukFont.caption.weight(.semibold))
                            .foregroundStyle(PofudukColor.accent)
                    }
                case .available(let list)? where list.isEmpty:
                    Text("Bölgen için yürürlükte resmi uyarı yok.").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                case .available?:
                    Text("Yürürlükte resmi uyarı var, yukarıdaki bildirime bak.").font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                case nil:
                    Text("Kontrol ediliyor…").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                }
            }
        }
    }
}

extension WarningLevel {
    /// Distinct shape per level, so severity never depends on colour alone.
    var symbolName: String {
        switch self {
        case .green: return "checkmark.circle.fill"
        case .yellow: return "exclamationmark.circle.fill"
        case .orange: return "exclamationmark.triangle.fill"
        case .red: return "exclamationmark.octagon.fill"
        }
    }
    var label: String { "MGM \(turkishName.uppercased(with: Locale(identifier: "tr_TR"))) UYARI" }
}

struct OfficialWarningBanner: View {
    let warning: OfficialWarning
    var extraCount = 0
    let onDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(warning.level.label, systemImage: warning.level.symbolName)
                .font(PofudukFont.headline)
            Text(warning.hazard).font(PofudukFont.body.weight(.semibold))
            Text("Geçerlilik: \(WarningDetailView.validity(warning))").font(PofudukFont.caption)
            if extraCount > 0 { Text("+\(extraCount) uyarı daha").font(PofudukFont.caption) }
            Button("Ayrıntılar ve resmi kaynak", action: onDetails).font(PofudukFont.caption.weight(.semibold))
        }
        .foregroundStyle(PofudukColor.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PofudukColor.warning(warning.level).opacity(0.25), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(PofudukColor.warning(warning.level), lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(warning.level.label). \(warning.hazard). Geçerlilik \(WarningDetailView.validity(warning)).")
        .accessibilityAddTraits(.isHeader)
    }
}

/// Full official warning details. Clearly separated from Pofuduk's own forecasts.
struct WarningDetailView: View {
    let warnings: [OfficialWarning]
    @Environment(\.dismiss) private var dismiss

    static func validity(_ w: OfficialWarning) -> String {
        let tz = TimeZone(identifier: "Europe/Istanbul") ?? .current
        func f(_ d: Date) -> String { "\(TurkishFormatting.longDate(d, timeZone: tz)) \(TurkishFormatting.clockTime(d, timeZone: tz))" }
        return "\(f(w.validFrom)) – \(f(w.validUntil))"
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(warnings) { w in
                    Section {
                        Label(w.level.label, systemImage: w.level.symbolName)
                            .font(PofudukFont.headline)
                            .foregroundStyle(PofudukColor.ink)
                            .listRowBackground(PofudukColor.warning(w.level).opacity(0.25))
                        LabeledContent("Tehlike", value: w.hazard)
                        LabeledContent("Etkilenen bölge", value: (w.provinces + w.districts).joined(separator: ", "))
                        LabeledContent("Başlangıç", value: Self.validity(w).components(separatedBy: " – ").first ?? "")
                        LabeledContent("Bitiş", value: Self.validity(w).components(separatedBy: " – ").last ?? "")
                        if !w.description.isEmpty { Text(w.description) }
                        Link(destination: w.sourceURL) { Label("Resmi kaynak: MGM", systemImage: "arrow.up.right.square") }
                    }
                }
                Section {
                    Text("Bu uyarılar Meteoroloji Genel Müdürlüğü'nün resmi kaynağından alınır. Pofuduk'un kendi hava tahminleri resmi uyarı değildir ve hiçbir zaman uyarıya dönüştürülmez.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Resmi Uyarılar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
        }
    }
}

#Preview("Uyarı bandı (örnek, yalnızca önizleme)") {
    OfficialWarningBanner(warning: OfficialWarning(
        id: "preview", level: .orange, hazard: "Kuvvetli yağış", description: "Önizleme amaçlı örnek.",
        provinces: ["İstanbul"], validFrom: Date(), validUntil: Date().addingTimeInterval(6 * 3600),
        sourceURL: MGMOfficialPage.warnings)) {}
        .padding()
}

struct DemoScenarioPicker: View {
    let selected: MockWeatherData.Scenario
    let onSelect: (MockWeatherData.Scenario) -> Void

    private func title(_ s: MockWeatherData.Scenario) -> String {
        switch s {
        case .sunny: return "Güneşli"
        case .rainyAfternoon: return "Yağmurlu"
        case .stormy: return "Fırtına"
        case .snowy: return "Karlı"
        case .cloudy: return "Bulutlu"
        case .windy: return "Rüzgârlı"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Demo: hava senaryosu seç").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(MockWeatherData.Scenario.allCases, id: \.self) { s in
                        Button { onSelect(s) } label: {
                            Text(title(s))
                                .font(PofudukFont.caption.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(s == selected ? AnyShapeStyle(PofudukColor.accent) : AnyShapeStyle(PofudukColor.surface), in: Capsule())
                                .foregroundStyle(s == selected ? PofudukColor.inkInverse : PofudukColor.ink)
                        }
                        .accessibilityAddTraits(s == selected ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RetryCard: View {
    var title = "Hava durumu alınamadı"
    let reason: String
    /// "Şehir seç" beside "Tekrar dene": only on the home screen.
    var onChooseCity: (() -> Void)?
    let action: () -> Void

    var body: some View {
        SoftCard {
            if let onChooseCity {
                VStack(alignment: .leading, spacing: 12) {
                    explanation
                    // One under the other where a large text leaves no room for both.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            retryButton
                            cityButton(onChooseCity)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            retryButton
                            cityButton(onChooseCity)
                        }
                    }
                    .controlSize(.large)
                }
            } else {
                HStack {
                    explanation
                    Spacer()
                    retryButton
                }
            }
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: "wifi.exclamationmark")
                .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
            Text(reason).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
        }
    }

    private var retryButton: some View {
        Button(action: action) { Text("Tekrar dene").foregroundStyle(PofudukColor.inkInverse) }
            .font(PofudukFont.caption.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .tint(PofudukColor.accent)
    }

    private func cityButton(_ choose: @escaping () -> Void) -> some View {
        Button(action: choose) { Text("Şehir seç").foregroundStyle(PofudukColor.ink) }
            .font(PofudukFont.caption.weight(.semibold))
            .buttonStyle(.bordered)
            .tint(PofudukColor.accent)
    }
}

/// Provider attribution (required by WeatherAPI terms and Open-Meteo's CC BY 4.0) + freshness.
struct SourceFooter: View {
    let snapshot: WeatherSnapshot?
    let isStale: Bool
    /// nil = the clock of the forecast's place.
    var clockZone: TimeZone?

    private func sourceLink(_ source: WeatherDataSource) -> URL? {
        switch source {
        case .weatherAPI: return URL(string: "https://www.weatherapi.com/")
        case .openMeteo: return URL(string: "https://open-meteo.com/")
        case .appleWeather: return AppleWeatherAttributionView.legalPage
        case .demo: return nil
        }
    }

    var body: some View {
        if let snapshot {
            VStack(spacing: 4) {
                if snapshot.source == .appleWeather {
                    AppleWeatherAttributionView(isPrimarySource: true)
                } else if let url = sourceLink(snapshot.source) {
                    Link(destination: url) {
                        Text(snapshot.source == .weatherAPI ? "Powered by WeatherAPI.com" : "Hava verisi: Open-Meteo.com (CC BY 4.0)")
                            .underline()
                    }
                } else {
                    Text("Kaynak: \(snapshot.source.attribution)")
                }
                if snapshot.crossCheckSource == .appleWeather {
                    AppleWeatherAttributionView()
                }
                if snapshot.crossCheckSource == .openMeteo, let url = sourceLink(.openMeteo) {
                    Link(destination: url) {
                        Text("Yağış kontrolü: Open-Meteo.com (CC BY 4.0)").underline()
                    }
                }
                Text("Güncelleme \(TurkishFormatting.clockTime(snapshot.retrievedAt, timeZone: clockZone ?? snapshot.place.timeZone))")
                if isStale {
                    Label("Veriler güncel olmayabilir", systemImage: "clock.badge.exclamationmark")
                }
                if snapshot.source != .demo {
                    Text("Tahminler bilgilendirme amaçlıdır ve kesinlik garanti edilmez.")
                }
            }
            .font(PofudukFont.caption)
            .foregroundStyle(PofudukColor.ink)   // on the sky itself, where the grey is too weak
            .multilineTextAlignment(.center)
        }
    }
}

/// Apple Weather mark + legal link, required wherever WeatherKit data is used
/// (here: the "now" cross-check). Falls back to a text link if the attribution can't be loaded.
struct AppleWeatherAttributionView: View {
    static let legalPage = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!

    /// true = Apple Weather is the forecast source; false = it only cross-checked "now".
    var isPrimarySource = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    private var caption: String {
        isPrimarySource ? "Diğer veri kaynakları" : "Anlık durum doğrulaması · Diğer veri kaynakları"
    }

    var body: some View {
        VStack(spacing: 2) {
            if let attribution {
                AsyncImage(url: colorScheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Text(attribution.serviceName)
                }
                .frame(height: 12)
                .accessibilityLabel(attribution.serviceName)
                Link(destination: attribution.legalPageURL) {
                    Text(caption).underline()
                }
            } else {
                Link(destination: Self.legalPage) {
                    Text(isPrimarySource ? "Hava verisi: Apple Weather" : "Anlık durum doğrulaması: Apple Weather").underline()
                }
            }
        }
        .task { attribution = try? await WeatherService.shared.attribution }
    }
}
