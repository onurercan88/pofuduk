import SwiftUI
import PofudukCore

/// Central settings (spec §21). Everything is stored on this device only.
struct SettingsView: View {
    @Bindable var viewModel: HomeViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var prefs: UserPreferences { viewModel.preferences }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pofuduk") {
                    Picker("Konuşma tarzı", selection: Binding(get: { prefs.style }, set: { v in viewModel.updatePreferences { $0.style = v } })) {
                        ForEach(PersonalityStyle.allCases, id: \.self) { Text($0.turkishName).tag($0) }
                    }
                    Picker("Anlatım", selection: Binding(get: { prefs.briefingLength }, set: { v in viewModel.updatePreferences { $0.briefingLength = v } })) {
                        ForEach(BriefingLength.allCases, id: \.self) { Text($0.turkishName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    NavigationLink("Pofuduk Günaydın") {
                        MorningBriefingSettingsView(coordinator: viewModel.notifications,
                                                    placeName: viewModel.snapshot?.place.displayName,
                                                    onChangeLocation: changeLocation)
                    }
                }

                homeWidget

                Section {
                    Toggle("Ses", isOn: Binding(get: { viewModel.isSoundOn }, set: { _ in viewModel.toggleSound() }))
                    if viewModel.usesPhoneVoice { phoneVoice }
                    if viewModel.offersRealisticVoice { realisticVoice }
                    VStack(alignment: .leading) {
                        Text("Konuşma hızı")
                        Slider(value: Binding(get: { prefs.speechRateMultiplier }, set: { v in viewModel.updatePreferences { $0.speechRateMultiplier = v } }),
                               in: UserPreferences.speechRateRange, step: 0.05) {
                            Text("Konuşma hızı")
                        } minimumValueLabel: { Image(systemName: "tortoise") } maximumValueLabel: { Image(systemName: "hare") }
                    }
                    Button("Sesi dene") { viewModel.previewVoice() }
                        .disabled(!viewModel.isSoundOn || !viewModel.hasVoice)
                } header: { Text("Ses") }

                Section {
                    Picker("Altyazı boyutu", selection: Binding(get: { prefs.subtitleSize }, set: { v in viewModel.updatePreferences { $0.subtitleSize = v } })) {
                        ForEach(SubtitleSize.allCases, id: \.self) { Text($0.turkishName).tag($0) }
                    }
                    Text("Pofuduk böyle konuşur.")
                        .font(SubtitleBubble.font(for: prefs.subtitleSize))
                        .foregroundStyle(PofudukColor.ink)
                } header: { Text("Altyazılar") } footer: {
                    Text("Altyazılar her zaman açıktır ve iOS yazı boyutu ayarıyla birlikte büyür.")
                }

                Section("Konum") {
                    HStack {
                        Text(viewModel.snapshot?.place.displayName ?? "Seçilmedi")
                        if viewModel.isApproximateLocation { Text("(yaklaşık)").foregroundStyle(.secondary) }
                        Spacer()
                        Button("Değiştir", action: changeLocation)
                    }
                }

                if viewModel.offersMatchDay {
                    Section {
                        NavigationLink {
                            FavouriteClubSetting(viewModel: viewModel)
                        } label: {
                            LabeledContent(MatchDayTexts.clubSetting, value: viewModel.matchDay.club?.name ?? MatchDayTexts.noClub)
                        }
                    } header: { Text(MatchDayTexts.title) } footer: { Text(MatchDayTexts.settingsNote) }
                }

                Section {
                    NavigationLink("Bildirimler") {
                        NotificationSettingsView(coordinator: viewModel.notifications,
                                                 placeName: viewModel.snapshot?.place.displayName,
                                                 onChangeLocation: changeLocation)
                    }
                }

                Section("Birimler ve dil") {
                    LabeledContent("Sıcaklık", value: "Santigrat (°C)")
                    LabeledContent("Rüzgâr", value: "km/sa")
                    LabeledContent("Dil", value: "Türkçe")
                }

                Section("Veri kaynakları") {
                    Link("Hava verisi: Apple Weather", destination: AppleWeatherAttributionView.legalPage)
                    Link("Yağış kontrolü ve yedek: Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                    Link("Uzun vadeli tahmin: Open-Meteo.com (CC BY 4.0), NOAA/NCEP GEFS", destination: URL(string: "https://open-meteo.com/")!)
                    Link("Uzun vadeli karşılaştırma: ECMWF, Kanada GEM, DWD ICON (Open-Meteo.com, CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                    Link("Yükseklik: Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/en/licence")!)
                    Text(OpenMeteoElevationProvider.copernicusNotice).font(.caption2).foregroundStyle(.secondary)
                    Text(OpenMeteoElevationProvider.copernicusDisclaimer).font(.caption2).foregroundStyle(.secondary)
                    Link("Yağış haritası: DWD ICON-EU (CC BY 4.0)", destination: URL(string: "https://www.dwd.de/")!)
                    Link("Yağış haritasının kıyı çizgisi: © OpenStreetMap katkıda bulunanlar", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Link("Türkiye'nin resmi uyarıları: MGM (mgm.gov.tr)", destination: OfficialWarningSource.mgm.page)
                    Link("Avrupa'nın resmi uyarıları: MeteoAlarm (meteoalarm.org)", destination: OfficialWarningSource.abroad.page)
                    Text("Pofuduk'un hava tahminleri resmi uyarı değildir.").font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    Text("Konumun yalnızca uygulama açıkken istenir. Yaklaşık 1 km'ye yuvarlanıp hava durumu için Apple Weather'a ve Open-Meteo'ya, yer adını bulmak için de Apple'ın konum adı hizmetine gönderilir; Yol Durumu ekranını açarsan yaklaşık 500 metreye yuvarlanıp Apple Haritalar'a da gider. Takip edilmez, satılmaz. Mikrofon yalnızca sen düğmeye bastığında açılır. Tüm tercihler bu cihazda saklanır; hesap gerekmez.")
                        .font(.footnote)
                    Link("Gizlilik politikası", destination: URL(string: "https://onurercan88.github.io/pofuduk/gizlilik.html")!)
                    Button("Verilerimi sil", role: .destructive) { confirmDelete = true }
                } header: { Text("Gizlilik") }

                Section("Hakkında") {
                    LabeledContent("Sürüm", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                    Text("Pofuduk, hava durumunu Türkçe anlatan sevimli bir bulut arkadaş.").font(.footnote)
                    NavigationLink("Açık kaynak bildirimleri") { OpenSourceNoticesView() }
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .confirmationDialog("Tüm verilerin silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Verilerimi sil", role: .destructive) { Task { await viewModel.deleteAllData() } }
            } message: {
                Text("Kayıtlı konum, önbellekteki tahminler ve yükseklik bilgisi, bildirim ve günaydın ayarları, kişiselleştirme\(viewModel.offersMatchDay ? ", seçtiğin takım" : ""), sohbet geçmişi, hazırladığın videolar, oyun rekoru, bilgi yarışması geçmişi ve Gökyüzü Dünyası'ndaki ilerlemen silinir. Bekleyen bildirimler iptal edilir.")
            }
        }
    }

    /// How to put him on the home screen: iOS has no button for it.
    private var homeWidget: some View {
        Section {
            Text("Pofuduk ana ekranında dursun: Ana ekranda boş bir yere basılı tut. Sol üstte Düzenle'ye, sonra Araç Takımı Ekle'ye dokun ve Pofuduk'u seç.")
                .font(.footnote)
        } header: { Text("Ana ekran widget'ı") } footer: {
            Text("Widget, son kullandığın yerin havasını gösterir ve arka planda zaman zaman yeniler. Bunun için konumunu istemez; yerin yaklaşık 1 km'ye yuvarlanmış koordinatını hava durumu servislerine gönderir.")
        }
    }

    /// Which of the phone's voices, and its tone.
    @ViewBuilder
    private var phoneVoice: some View {
        if viewModel.availableVoices.isEmpty {
            Text("Türkçe ses yüklü değil. iOS Ayarları › Erişilebilirlik › Seslendirilen İçerik › Sesler › Türkçe bölümünden yükleyebilirsin.\(viewModel.hasVoice ? "" : " O zamana kadar altyazılar gösterilir.")")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            Picker("Türkçe ses", selection: Binding(get: { prefs.voiceIdentifier }, set: { v in viewModel.updatePreferences { $0.voiceIdentifier = v } })) {
                Text("Otomatik (en iyi kalite)").tag(String?.none)
                ForEach(viewModel.availableVoices) { v in Text("\(v.name) · \(v.qualityName)").tag(Optional(v.id)) }
            }
            if viewModel.canImproveVoice {
                Label {
                    Text("Daha doğal bir ses için: iOS Ayarları › Erişilebilirlik › Seslendirilen İçerik › Sesler › Türkçe bölümünden bir sesin \"Gelişmiş\" sürümünü indir. Pofuduk onu kendiliğinden kullanır.")
                } icon: { Image(systemName: "waveform.badge.plus") }
                .font(.footnote).foregroundStyle(.secondary)
            }
            Picker("Ses tonu", selection: Binding(get: { prefs.voiceTone }, set: { v in viewModel.updatePreferences { $0.voiceTone = v } })) {
                ForEach(VoiceTone.allCases, id: \.self) { Text($0.turkishName).tag($0) }
            }
        }
    }

    @ViewBuilder
    private var realisticVoice: some View {
        Toggle("Gerçekçi ses (deneme)", isOn: Binding(get: { prefs.realisticVoice }, set: { v in viewModel.updatePreferences { $0.realisticVoice = v } }))
        Text("Bu ses bir insana ait değil, yapay zekâ ile üretildi. Telefonunda çalışır; Pofuduk'un söyledikleri hiçbir yere gönderilmez. Yarışmada ve oyunlarda da bu ses konuşur; yetişemediği yerde telefonunun sesi devam eder.")
            .font(.footnote).foregroundStyle(.secondary)
        if viewModel.realisticVoiceFailed {
            Text("Gerçekçi ses şu an açılamadı\(viewModel.availableVoices.isEmpty ? "" : ", Pofuduk telefonunun sesiyle konuşuyor"). Kapatıp açarak yeniden deneyebilirsin.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func changeLocation() {
        viewModel.showSettings = false
        viewModel.chooseCityInstead()
    }
}

/// The club list as a settings page: choosing goes back.
private struct FavouriteClubSetting: View {
    let viewModel: HomeViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ClubPickerView(selected: viewModel.matchDay.club) { club in
            viewModel.chooseClub(club)
            dismiss()
        }
    }
}
