import SwiftUI
import PofudukCore

/// The small screens that open over the square: wardrobe, badges, daily tasks and settings.
struct SkyWorldSheetView: View {
    let viewModel: SkyWorldViewModel
    let sheet: SkyWorldSheet

    var body: some View {
        NavigationStack {
            Group {
                switch sheet {
                case .characters: SkyCharacterSheet(viewModel: viewModel)
                case .badges: SkyBadgesSheet(viewModel: viewModel)
                case .daily: SkyDailySheet(viewModel: viewModel)
                case .settings: SkySettingsSheet(viewModel: viewModel)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { viewModel.sheet = nil }.accessibilityIdentifier("sky-sheet-done")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// What Pofuduk can wear: only what was earned by playing; each one says how it is earned.
struct SkyCharacterSheet: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        let progress = viewModel.progress
        List {
            Section {
                if !progress.unlockedAccessories.isEmpty {
                    preview(SkyAccessorySlot.allCases.compactMap { progress.equippedAccessories[$0] })
                }
                Text("Seçtiklerin Gökyüzü Dünyası'nda, meydanda ve oyunlarda Pofuduk'un üstünde görünür. Bir adada o adanın kıyafeti de eklenir.")
                    .font(PofudukFont.caption)
            }
            if progress.unlockedAccessories.isEmpty {
                Section { Text(SkyWorldTexts.characterEmpty) }
            }
            ForEach(SkyAccessorySlot.allCases, id: \.self) { slot in
                let items = SkyAccessory.allCases.filter { $0.slot == slot }
                if !items.isEmpty {
                    Section(slot.title) {
                        ForEach(items) { item in row(item, progress: progress) }
                    }
                }
            }
        }
        .navigationTitle(SkyWorldTexts.characterTitle)
    }

    /// Pofuduk as he looks with the picks on.
    private func preview(_ worn: [SkyAccessory]) -> some View {
        CharacterFigure(appearance: CharacterAppearance(mood: .happy, theme: .cloudy), time: CharacterFigure.stillTime,
                        accessories: worn)
            .sized(130)
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
            .padding(.bottom, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(worn.isEmpty ? "Pofuduk, aksesuarsız"
                                : "Pofuduk'un üstünde: \(worn.map(\.name).joined(separator: ", "))")
            .accessibilityIdentifier("sky-wardrobe-preview")
    }

    @ViewBuilder private func row(_ item: SkyAccessory, progress: SkyWorldProgress) -> some View {
        let owned = progress.unlockedAccessories.contains(item)
        let worn = progress.equippedAccessories[item.slot] == item
        if owned {
            Button { viewModel.toggleAccessory(item) } label: {
                HStack {
                    Text(item.name)
                    Spacer()
                    Text(worn ? "Giyiyor" : "Giy").foregroundStyle(PofudukColor.inkSecondary)
                    Image(systemName: worn ? "checkmark.circle.fill" : "circle")
                }
            }
            .accessibilityValue(worn ? "Giyiyor" : "Giymiyor")
            .accessibilityIdentifier("accessory-\(item.rawValue)")
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Label(item.name, systemImage: "lock.fill")
                Text(item.howToEarn).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue("Henüz kazanılmadı")
        }
    }
}

struct SkyBadgesSheet: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        let progress = viewModel.progress
        List {
            Section {
                Text("\(progress.totalStars) yıldız · Seviye \(progress.level) · Sonraki seviye için \(viewModel.nextLevelAt) yıldız")
                    .font(PofudukFont.body)
                    .accessibilityIdentifier("sky-level-text")
            }
            Section(SkyWorldTexts.badgesTitle) {
                ForEach(SkyBadge.allCases) { badge in
                    let earned = progress.badges.contains(badge)
                    HStack(spacing: 12) {
                        Image(systemName: badge.symbolName).font(.title2).frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(badge.name).font(PofudukFont.headline)
                            Text(badge.howToEarn).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: earned ? "checkmark.seal.fill" : "lock.fill")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(earned ? "Kazanıldı" : "Henüz kazanılmadı")
                }
            }
        }
        .navigationTitle(SkyWorldTexts.collectionTitle)
    }
}

struct SkyDailySheet: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        List {
            Section {
                Text(SkyWorldTexts.dailyNote).font(PofudukFont.caption)
            }
            Section {
                ForEach(viewModel.dailyTasks) { entry in
                    HStack {
                        Image(systemName: entry.isDone ? "checkmark.circle.fill" : "circle")
                        Text(entry.task.title)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(entry.isDone ? "Tamamlandı" : "Yapılmadı")
                }
            }
        }
        .navigationTitle(SkyWorldTexts.dailyTitle)
    }
}

struct SkySettingsSheet: View {
    let viewModel: SkyWorldViewModel

    var body: some View {
        let progress = viewModel.progress
        Form {
            Section(SkyWorldTexts.difficultyTitle) {
                Picker(SkyWorldTexts.difficultyTitle, selection: Binding(get: { progress.difficulty }, set: { viewModel.selectDifficulty($0) })) {
                    ForEach(SkyDifficulty.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("sky-difficulty")
                Text(progress.difficulty.summary).font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            Section {
                toggle(SkyWorldTexts.soundTitle, \.isSoundOn, id: "sky-sound")
                    .disabled(viewModel.isMutedAtHome)
                if viewModel.isMutedAtHome {
                    Text("Ses ana ekranda kapalı. Açmak için ana ekrandaki hoparlör düğmesine dokun.")
                        .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
                }
                toggle(SkyWorldTexts.reduceCameraTitle, \.reducesCameraMotion, id: "sky-reduce-camera")
                toggle(SkyWorldTexts.easyControlsTitle, \.easyControls, id: "sky-easy-controls")
            }
            Section {
                toggle(SkyWorldTexts.flatViewTitle, \.prefersFlatView, id: "sky-flat")
                Picker(SkyWorldTexts.qualityTitle, selection: Binding(get: { progress.graphicsQuality }, set: { value in viewModel.update { $0.graphicsQuality = value } })) {
                    ForEach(SkyGraphicsQuality.allCases) { Text($0.title).tag($0) }
                }
                Text("3D ya da düz görünüm değişikliği, Gökyüzü Dünyası'nı bir sonraki açışında geçerli olur.")
                    .font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            Section {
                Text("Bu oyunlarda reklam, sohbet, konum, mikrofon, takip ve satın alma yoktur. İlerlemen yalnızca bu cihazda saklanır; Ayarlar'daki \"Verilerimi sil\" onu da siler.")
                    .font(PofudukFont.caption)
            }
        }
        .navigationTitle(SkyWorldTexts.settingsTitle)
    }

    private func toggle(_ title: String, _ keyPath: WritableKeyPath<SkyWorldProgress, Bool>, id: String) -> some View {
        Toggle(title, isOn: Binding(get: { viewModel.progress[keyPath: keyPath] },
                                     set: { value in viewModel.update { $0[keyPath: keyPath] = value } }))
            .accessibilityIdentifier(id)
    }
}
