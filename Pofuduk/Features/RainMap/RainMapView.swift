import SwiftUI
import PofudukCore

/// Home entry card.
struct RainMapCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoftCard {
                HStack(spacing: 12) {
                    Text("🗺️").font(.title).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Yağış Haritası").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        Text("Yağmur ve kar çevrende nereye gidiyor?").font(PofudukFont.caption)
                            .foregroundStyle(PofudukColor.inkSecondary)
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

/// "Yağış Haritası": the rain, sleet and snow of the next 24 hours around the place, six hours at a time or hour by hour.
/// A model forecast, not radar. Shown full screen, so that moving the map never drags the screen away.
struct RainMapView: View {
    @Bindable var viewModel: RainMapViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .caption) private var chipWidth: CGFloat = 76

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                RainOverlayMap(shown: viewModel.frame, place: viewModel.place())
                    .overlay(alignment: .topTrailing) { north.padding(10) }
                // Below the map, not over it: Apple's mark and legal link stay visible.
                ScrollView {
                    panel.padding(16)
                }
                .frame(maxHeight: typeSize.isAccessibilitySize ? 440 : 340)
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle("Yağış Haritası")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
            .task { await viewModel.load() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await viewModel.refresh() } }
            }
            .onDisappear { viewModel.close() }
        }
    }

    /// Which way is north ("K"); the map does not turn. Dark on white: the map is always the light one.
    private var north: some View {
        VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.up.fill").font(.system(size: 8))
            Text("K").font(.system(size: 12, weight: .bold))
        }
        .foregroundStyle(Color(red: 0.17, green: 0.19, blue: 0.33))
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var panel: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("Harita hazırlanıyor…").frame(maxWidth: .infinity)
        case .failed(let reason):
            VStack(spacing: 12) {
                Text(reason).multilineTextAlignment(.center).foregroundStyle(PofudukColor.ink)
                Button { Task { await viewModel.load() } } label: { Text("Tekrar dene").foregroundStyle(PofudukColor.inkInverse) }
                    .buttonStyle(.borderedProminent).tint(PofudukColor.accent)
            }
            .frame(maxWidth: .infinity)
        case .loaded(let loaded):
            VStack(alignment: .leading, spacing: 12) {
                Picker("Harita türü", selection: Binding(get: { viewModel.mode },
                                                        set: { viewModel.select($0, autoPlay: !reduceMotion) })) {
                    Text("6 saatlik").tag(RainMapViewModel.Mode.periods)
                    Text("Saat saat").tag(RainMapViewModel.Mode.hours)
                }
                .pickerStyle(.segmented)
                playRow
                switch viewModel.mode {
                case .periods: periodChips(loaded)
                case .hours: hourSlider(loaded)
                }
                let totals = viewModel.totals
                if viewModel.mode == .periods {
                    legend
                    if !viewModel.surroundings.isEmpty {
                        Text(viewModel.surroundings).font(PofudukFont.body).foregroundStyle(PofudukColor.ink)
                    }
                    if let totals { totalsSection(totals, hourCount: nil) }
                } else {
                    if let totals { totalsSection(totals, hourCount: loaded.hours.count) }
                    legend
                }
                notes(loaded, totals: totals)
            }
        }
    }

    private var playRow: some View {
        HStack(spacing: 12) {
            RoundIconButton(systemImage: viewModel.isPlaying ? "pause.fill" : "play.fill",
                            label: viewModel.isPlaying ? "Durdur" : "Oynat", compact: true) {
                viewModel.isPlaying ? viewModel.stop() : viewModel.play()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(viewModel.title).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                Text(viewModel.detail).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Six hours at a time

    private func periodChips(_ loaded: RainMapContent) -> some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: 8)], spacing: 8) {
                ForEach(loaded.periods.indices, id: \.self) { index in
                    let period = loaded.periods[index]
                    chip(RainMap.clockSpan(period, timeZone: RainMapViewModel.timeZone), index: index,
                         spoken: RainMap.spanLabel(period, now: viewModel.now(), timeZone: RainMapViewModel.timeZone))
                }
            }
            if let total = loaded.total {
                chip("\(total.hours) saatin toplamı", index: loaded.periods.count, spoken: "\(total.hours) saatin toplamı")
            }
        }
    }

    private func chip(_ text: String, index: Int, spoken: String) -> some View {
        let isShown = viewModel.period == index
        return Button { viewModel.select(period: index) } label: {
            Text(text).font(PofudukFont.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isShown ? PofudukColor.inkInverse : PofudukColor.ink)
                .background(isShown ? PofudukColor.accent : PofudukColor.accent.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(SquishButtonStyle())
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    // MARK: Hour by hour

    @ViewBuilder
    private func hourSlider(_ loaded: RainMapContent) -> some View {
        if loaded.hours.count > 1 {
            Slider(value: Binding(get: { Double(viewModel.hour) },
                                  set: { viewModel.select(hour: Int($0.rounded())) }),
                   in: 0...Double(loaded.hours.count - 1), step: 1)
                .tint(PofudukColor.accent)
                .accessibilityLabel("Saat")
                .accessibilityValue(viewModel.title)
        }
    }

    // MARK: "Toplam yağış"

    /// The rain (mm) and snow (cm) the place's own forecast adds up to: in the chosen period or, hour by hour
    /// (`hourCount`: how many there are), up to the hour on the slider or over all of them. The numbers come from the
    /// hourly forecast, not from the colours on the map.
    private func totalsSection(_ totals: RainMapViewModel.Totals, hourCount: Int?) -> some View {
        let window = viewModel.windowText(totals)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Toplam yağış").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                .accessibilityAddTraits(.isHeader)
            if let hourCount {
                Picker("Toplam yağış için saat aralığı", selection: $viewModel.totalsWholeMap) {
                    Text("Seçili saate kadar").tag(false)
                    Text("\(hourCount) saat").tag(true)
                }
                .pickerStyle(.segmented)
            }
            VStack(alignment: .leading, spacing: 2) {
                if totals.amount.isDry {
                    Text(RainMapTotals.lines(totals.amount)[0]).font(Self.amountFont).foregroundStyle(PofudukColor.ink)
                }
                if totals.amount.hasRain {
                    amountRow(RainMapTotals.rainText(totals.amount.rainMm), systemImage: "drop.fill")
                }
                if totals.amount.hasSnow {
                    amountRow(RainMapTotals.snowText(totals.amount.snowCm), systemImage: "snowflake")
                }
                Text("\(totals.placeName) · \(window) · \(totals.source)")
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Toplam yağış, \(totals.placeName), \(window): \(RainMapTotals.spoken(totals.amount))")
        }
    }

    private static let amountFont = Font.system(.title3, design: .rounded).weight(.bold)

    private func amountRow(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(PofudukColor.accent).accessibilityHidden(true)
            Text(text).font(Self.amountFont).foregroundStyle(PofudukColor.ink)
        }
    }

    // MARK: Legend

    private static let kinds: [(kind: RainMapKind, name: String)] = [(.rain, "Yağmur"), (.sleet, "Karla karışık"), (.snow, "Kar")]

    /// The three rows of colours over the amounts at which they begin.
    private var legend: some View {
        let levels = viewModel.levels
        let lowest = levels.first.map(RainMap.number) ?? ""
        let hours = viewModel.frame?.hours ?? 1
        return VStack(alignment: .leading, spacing: 6) {
            Text(hours == 1 ? "1 saatlik yağış (mm)" : "\(hours) saatlik toplam yağış (mm)")
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 3) {
                ForEach(Self.kinds, id: \.name) { row in
                    GridRow {
                        Text(row.name).lineLimit(1).fixedSize().padding(.trailing, 8)
                        ForEach(levels.indices, id: \.self) { level in
                            Self.color(RainMapPalette.color(row.kind, level: level)).frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14)
                        }
                    }
                }
                GridRow {
                    Text("")
                    ForEach(levels.indices, id: \.self) { level in
                        Text(RainMap.number(levels[level]) + (level == levels.count - 1 ? "+" : ""))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .font(PofudukFont.caption)
            .foregroundStyle(PofudukColor.ink)
            Text("Boyasız alan: \(lowest) mm altı ya da yağış yok. Kar, eriyince çıkacağı su olarak yazılır.")
                .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Renkler: yağmur mavi, karla karışık yeşil, kar mor. Açık renk \(lowest) milimetreden başlar, "
            + "en koyusu \(levels.last.map(RainMap.number) ?? "") milimetre ve üstü. Boyasız alanda yağış beklenmiyor ya da çok az.")
    }

    private static func color(_ rgb: UInt32) -> Color {
        Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }

    // MARK: Notes

    private func notes(_ loaded: RainMapContent, totals: RainMapViewModel.Totals?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The map, or the forecast the totals come from, may be old (a cached forecast is served for hours when a provider fails).
            if totals?.isStale == true || RainMap.isStale(publishedAt: loaded.publishedAt, now: viewModel.now()) {
                Label("Veriler güncel olmayabilir", systemImage: "clock.badge.exclamationmark")
            }
            Text("Radar görüntüsü değil, bilgisayar modeli tahminidir: yer ve saat kayabilir, mahalle ayrıntısı göstermez.")
            Text("Yağışın beşte birinden azı karsa yağmur, beşte dördünden çoğu karsa kar, arası karla karışık boyanır.")
            if let totals {
                Text("Toplam yağış, yerin saatlik tahmininden hesaplanır; haritadaki renkler başka bir modelden gelir, biraz farklı çıkabilir.")
                if totals.amount.hasSnow {
                    Text("Kar kalınlığı yaklaşıktır: 10 mm su yaklaşık 7 cm kar sayılır.")
                }
            }
            Text("Güncelleme \(TurkishFormatting.clockTime(loaded.publishedAt, timeZone: RainMapViewModel.timeZone))")
            Link(destination: URL(string: "https://www.dwd.de/")!) {
                Text(loaded.attribution).underline()
            }
            Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                Text("Kıyı çizgisi: © OpenStreetMap katkıda bulunanlar").underline()
            }
            Text("Kabartma: NOAA ETOPO 2022")
        }
        .font(PofudukFont.caption)
        .foregroundStyle(PofudukColor.inkSecondary)
    }
}
