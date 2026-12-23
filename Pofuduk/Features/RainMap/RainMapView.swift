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
                        Text("Yağmur ve kar saat saat nereye gidiyor?").font(PofudukFont.caption)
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

/// "Yağış Haritası": the next 24 hours of rain and snow over Turkey, hour by hour. A model forecast, not radar.
/// Shown full screen, so that moving the map never drags the screen away.
struct RainMapView: View {
    @Bindable var viewModel: RainMapViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                RainOverlayMap(bounds: viewModel.loaded?.manifest.bounds ?? RainMap.coverage,
                               image: viewModel.image,
                               place: viewModel.place()?.coordinate,
                               placeName: viewModel.place()?.name ?? "")
                // Below the map, not over it: Apple's mark and legal link stay visible.
                ScrollView {
                    panel.padding(16)
                }
                // Holds "Toplam yağış" too: taller than the 250 pt of the map-only panel (Android follows the screen).
                .frame(maxHeight: typeSize.isAccessibilitySize ? 440 : 340)
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle("Yağış Haritası")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } } }
            .task { await loadAndPlay() }
            // Closed: "Toplam yağış" starts again at "Seçili saate kadar" (as on Android, where the dialog is gone).
            .onDisappear {
                viewModel.stop()
                viewModel.totalsWholeMap = false
            }
        }
    }

    private func loadAndPlay() async {
        await viewModel.load()
        if !reduceMotion { viewModel.play() }
    }

    @ViewBuilder
    private var panel: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("Harita hazırlanıyor…").frame(maxWidth: .infinity)
        case .failed(let reason):
            VStack(spacing: 12) {
                Text(reason).multilineTextAlignment(.center).foregroundStyle(PofudukColor.ink)
                Button { Task { await loadAndPlay() } } label: { Text("Tekrar dene").foregroundStyle(PofudukColor.inkInverse) }
                    .buttonStyle(.borderedProminent).tint(PofudukColor.accent)
            }
            .frame(maxWidth: .infinity)
        case .loaded(let loaded):
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    RoundIconButton(systemImage: viewModel.isPlaying ? "pause.fill" : "play.fill",
                                    label: viewModel.isPlaying ? "Durdur" : "Oynat", compact: true) {
                        viewModel.isPlaying ? viewModel.stop() : viewModel.play()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.hourTitle).font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        Text(viewModel.hourDetail).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                    }
                }
                if loaded.frames.count > 1 {
                    Slider(value: Binding(get: { Double(viewModel.index) },
                                          set: { viewModel.select(Int($0.rounded())) }),
                           in: 0...Double(loaded.frames.count - 1), step: 1)
                        .tint(PofudukColor.accent)
                        .accessibilityLabel("Saat")
                        .accessibilityValue(viewModel.hourTitle)
                }
                let totals = viewModel.totals
                if let totals {
                    totalsSection(totals)
                }
                legend("Yağmur", from: "hafif", to: "kuvvetli", colors: Self.rainColors)
                legend("Kar", from: "hafif", to: "yoğun", colors: Self.snowColors)
                notes(loaded.manifest, totals: totals?.amount, forecastIsStale: totals?.isStale ?? false)
            }
        }
    }

    /// "Toplam yağış": the rain (mm) and snow (cm) the place's own forecast adds up to, up to the hour on the slider or
    /// over all the hours of the map. The numbers come from the hourly forecast, not from the colours on the map.
    private func totalsSection(_ totals: RainMapViewModel.Totals) -> some View {
        let window = viewModel.windowText(totals)
        let choice = viewModel.totalsWholeMap ? "\(totals.hours) saat" : "Seçili saate kadar"
        return VStack(alignment: .leading, spacing: 8) {
            Text("Toplam yağış").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                .accessibilityAddTraits(.isHeader)
            Picker("Toplam yağış için saat aralığı", selection: $viewModel.totalsWholeMap) {
                Text("Seçili saate kadar").tag(false)
                Text("\(totals.hours) saat").tag(true)
            }
            .pickerStyle(.segmented)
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
            .accessibilityLabel("Toplam yağış, \(totals.placeName), \(choice), \(window): \(RainMapTotals.spoken(totals.amount))")
        }
    }

    private static let amountFont = Font.system(.title3, design: .rounded).weight(.bold)

    private func amountRow(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(PofudukColor.accent).accessibilityHidden(true)
            Text(text).font(Self.amountFont).foregroundStyle(PofudukColor.ink)
        }
    }

    // The colours the images are drawn with (RAIN and SNOW in tools/rain-map/build_frames.py).
    private static let rainColors = [rgb(130, 185, 255), rgb(80, 145, 245), rgb(60, 90, 225),
                                     rgb(130, 75, 215), rgb(200, 70, 190), rgb(245, 195, 45)]
    private static let snowColors = [rgb(150, 230, 215), rgb(60, 200, 180), rgb(20, 150, 140), rgb(10, 100, 105)]

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }

    private func legend(_ name: String, from: String, to: String, colors: [Color]) -> some View {
        HStack(spacing: 8) {
            Text("\(name): \(from)").font(PofudukFont.caption)
            Capsule()
                .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                .frame(height: 8)
            Text(to).font(PofudukFont.caption)
        }
        .foregroundStyle(PofudukColor.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) renkleri: \(from) ile \(to) arası")
    }

    private func notes(_ manifest: RainMapManifest, totals: RainMapTotals.Amount?, forecastIsStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The map, or the forecast the totals come from, may be old (a cached forecast is served for hours when a provider fails).
            if forecastIsStale || RainMap.isStale(manifest, now: viewModel.now()) {
                Label("Veriler güncel olmayabilir", systemImage: "clock.badge.exclamationmark")
            }
            Text("Radar görüntüsü değil, bilgisayar modeli tahminidir: yer ve saat kayabilir, mahalle ayrıntısı göstermez.")
            if let totals {
                Text("Toplam yağış, yerin saatlik tahmininden hesaplanır; haritadaki renkler başka bir modelden gelir, biraz farklı çıkabilir.")
                if totals.hasSnow {
                    Text("Kar kalınlığı yaklaşıktır: 10 mm su yaklaşık 7 cm kar sayılır.")
                }
            }
            Text("Güncelleme \(TurkishFormatting.clockTime(manifest.publishedAt, timeZone: RainMapViewModel.timeZone))")
            Link(destination: URL(string: "https://www.dwd.de/")!) {
                Text(manifest.attribution).underline()
            }
        }
        .font(PofudukFont.caption)
        .foregroundStyle(PofudukColor.inkSecondary)
    }
}
