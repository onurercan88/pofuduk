import SwiftUI
import UIKit
import PofudukCore

/// "Pofuduk Günaydın" settings.
struct MorningBriefingSettingsView: View {
    let coordinator: NotificationCoordinator
    let placeName: String?
    let onChangeLocation: () -> Void

    /// "Özel" was chosen: the clock stays, also while its wheel passes one of the ready times.
    @State private var isCustom = false

    private var settings: MorningBriefingSettings { coordinator.morning }
    private var showsClock: Bool { isCustom || !MorningBriefingSettings.presets.contains(settings.minuteOfDay) }

    var body: some View {
        Form {
            Section {
                Toggle("Pofuduk Günaydın", isOn: binding(\.isEnabled))
            } footer: {
                Text("Seçtiğin saatten öğlene kadar uygulamayı ilk açtığında Pofuduk günün havasını anlatır.")
            }

            if settings.isEnabled {
                Section("Saat") {
                    Picker("Günaydın saati", selection: presetBinding) {
                        ForEach(MorningBriefingSettings.presets, id: \.self) { Text(Self.format($0)).tag(Optional($0)) }
                        Text("Özel").tag(Optional<Int>.none)
                    }
                    if showsClock {
                        DatePicker("Özel saat", selection: timeBinding, displayedComponents: .hourAndMinute)
                    }
                }

                Section {
                    Toggle("Otomatik konuşsun", isOn: binding(\.speaksAutomatically))
                    Toggle("Bildirim olarak da gönder", isOn: Binding(
                        get: { coordinator.sendsMorningNotification },
                        set: { on in Task { await coordinator.setMorningNotification(on) } }))
                    if coordinator.permission == .denied {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Bildirim izni kapalı; bildirim gönderilemez.").font(.footnote).foregroundStyle(.secondary)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("Ayarları aç", destination: url).font(.footnote.weight(.semibold))
                            }
                        }
                    }
                } header: {
                    Text("Nasıl anlatsın?")
                } footer: {
                    Text("Otomatik konuşma kapalıysa ya da ses kapalıysa günaydın mesajı yazı olarak gösterilir. Bildirim, seçtiğin saatte gelir ve sessiz saatlerden etkilenmez. Telefonundaki son tahmine göre hazırlanır; tahmin eskiyse yalnızca günaydın der. Uygulamayı uzun süre açmazsan bildirimler durabilir.")
                }

                Section("Konum") {
                    HStack {
                        Text(placeName ?? "Henüz seçilmedi")
                        Spacer()
                        Button("Değiştir", action: onChangeLocation)
                    }
                }
            }
        }
        .navigationTitle("Pofuduk Günaydın")
        .navigationBarTitleDisplayMode(.inline)
        .task { await coordinator.refreshPermission() }
    }

    private func binding(_ keyPath: WritableKeyPath<MorningBriefingSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: keyPath] },
                set: { v in Task { await coordinator.updateMorning { $0[keyPath: keyPath] = v } } })
    }

    /// nil = custom time.
    private var presetBinding: Binding<Int?> {
        Binding(
            get: { showsClock ? nil : settings.minuteOfDay },
            set: { minute in
                isCustom = minute == nil
                guard let minute else { return }
                Task { await coordinator.updateMorning { $0.minuteOfDay = minute } }
            })
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: settings.minuteOfDay / 60, minute: settings.minuteOfDay % 60, second: 0, of: Date()) ?? Date() },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                let m = (c.hour ?? 7) * 60 + (c.minute ?? 0)
                Task { await coordinator.updateMorning { $0.minuteOfDay = m } }
            })
    }

    static func format(_ minute: Int) -> String { String(format: "%02d.%02d", minute / 60, minute % 60) }
}
