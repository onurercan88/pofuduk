import SwiftUI
import PofudukCore

/// Below the rainbow: the puzzle and its crystals, or what the repaired part teaches.
struct RainbowPanel: View {
    let viewModel: RainbowViewModel
    let audio: GameAudioManager

    /// When this step appeared: the second tap of a double tap must not act on the button that took its place.
    @State private var shownAt = Date()

    private func settled(_ action: () -> Void) {
        if Date().timeIntervalSince(shownAt) > 0.4 { action() }
    }

    var body: some View {
        let engine = viewModel.engine
        VStack(spacing: 8) {
            switch engine.phase {
            case .looking:
                // First, so large text cannot push it out of sight while the look is timed.
                rowToRemember
                spoken(SkyWorldTexts.rainbowLookPrompt)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("rainbow-prompt")
                if let seconds = viewModel.lookSecondsLeft {
                    Text("\(seconds) saniye").font(PofudukFont.caption).monospacedDigit()
                }
                hint
                WeatherAdventureButton(title: "Hazırım") { settled { viewModel.ready() } }
                    .accessibilityIdentifier("rainbow-ready")
            case .puzzle:
                puzzle
            case .explanation:
                spoken(SkyWorldTexts.rainbowFactLine(engine.stage))
                    .font(PofudukFont.body)
                    .accessibilityIdentifier("rainbow-fact")
                WeatherAdventureButton(title: "Devam") { settled { viewModel.next() } }
                    .accessibilityIdentifier("rainbow-next")
            case .finished:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(PofudukColor.ink)
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Solid underneath: the sky behind would show through.
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private var puzzle: some View {
        let engine = viewModel.engine
        // With clues the question is only spoken, so the clues and the crystals fit.
        if engine.stage != .clues {
            spoken(viewModel.prompt)
                .font(PofudukFont.headline)
                .accessibilityIdentifier("rainbow-prompt")
        }
        if let note = viewModel.note, !audio.captionLines.contains(note) || engine.stage == .clues {
            Text(note).font(PofudukFont.caption)
        }
        hint
        switch engine.stage {
        case .order:
            Text("Dıştan içe: 1 en dışta.").font(PofudukFont.caption)
            places
        case .missing:
            Text(viewModel.isSecondBow ? "İkinci gökkuşağı, dıştan içe" : "Dıştan içe").font(PofudukFont.caption)
            places
        case .memory:
            places
        case .clues:
            clueList
            HStack {
                Text("sol")
                Spacer()
                if engine.slots.contains(where: { $0 != nil }) {
                    Text("geri almak için kristale dokun")
                    Spacer()
                }
                Text("sağ")
            }
            .font(PofudukFont.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityHidden(true)
            // One row at every text size: wrapped platforms would lose what is left and what is right.
            places.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        Divider()
        tray
        if engine.stage == .clues {
            WeatherAdventureButton(title: "Kontrol et") { viewModel.check() }
                .disabled(!engine.isRowFull || engine.checked)
                .accessibilityIdentifier("rainbow-check")
        }
    }

    /// The words on the panel, with the spoken one marked while Pofuduk reads them.
    @ViewBuilder private func spoken(_ text: String) -> some View {
        if audio.captionLines.contains(text) {
            WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
        } else {
            Text(text)
        }
    }

    @ViewBuilder private var hint: some View {
        if !viewModel.hintLines.isEmpty {
            Label(viewModel.hintLines.joined(separator: " "), systemImage: "lightbulb.fill")
                .font(PofudukFont.body)
                .labelStyle(SkyBulletStyle())
                .accessibilityIdentifier("rainbow-hint")
        }
    }

    private func words(_ color: RainbowColor) -> String { "\(color.title), \(color.shapeName)" }

    // MARK: The row to remember

    private var rowToRemember: some View {
        let row = viewModel.engine.target
        return RainbowGrid(count: row.count) { index in
            if row.indices.contains(index) { RainbowCrystal(color: row[index]) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sıra, soldan sağa: " + row.map { "\($0.name) \($0.shapeName)" }.joined(separator: ", "))
        .accessibilityIdentifier("rainbow-row")
    }

    // MARK: Places

    private var places: some View {
        RainbowGrid(count: viewModel.engine.slots.count) { index in
            place(index)
        }
    }

    @ViewBuilder private func place(_ index: Int) -> some View {
        let engine = viewModel.engine
        if engine.slots.indices.contains(index) {
            let color = engine.slots[index]
            let isNext = engine.nextSlot == index
            // Rahat Keşif draws the wanted shape in the next place, so it is said too.
            let wanted = engine.stage == .order && viewModel.showsShape && engine.target.indices.contains(index)
                ? ", \(engine.target[index].shapeName) şekli" : ""
            let state = color.map(words) ?? (isNext ? "boş, sırada" + wanted : "boş")
            if engine.stage == .clues {
                Button { viewModel.takeBack(index) } label: { face(index) }
                    .buttonStyle(.plain)
                    .disabled(color == nil)
                    .accessibilityLabel("\(index + 1). yer: \(state)\(color == nil ? "" : ". Geri almak için dokun")")
                    .accessibilityIdentifier("rainbow-slot-\(index)")
            } else {
                face(index)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(index + 1). yer: \(state)")
                    .accessibilityIdentifier("rainbow-slot-\(index)")
            }
        }
    }

    /// A crystal in its place, or an empty place with its number; the one being filled is marked.
    @ViewBuilder private func face(_ index: Int) -> some View {
        let engine = viewModel.engine
        if engine.slots.indices.contains(index), let color = engine.slots[index] {
            RainbowCrystal(color: color)
        } else {
            let isNext = engine.nextSlot == index
            VStack(spacing: 2) {
                if isNext, engine.stage == .order, viewModel.showsShape, engine.target.indices.contains(index) {
                    // Rahat Keşif: the shape that belongs here.
                    Image(systemName: RainbowPalette.symbol(engine.target[index], filled: false))
                        .font(.system(size: 20, weight: .bold))
                } else if isNext {
                    Text("?").font(PofudukFont.headline)
                }
                Text("\(index + 1)").font(PofudukFont.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(PofudukColor.accent.opacity(isNext ? 0.16 : 0.05),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isNext ? PofudukColor.accent : PofudukColor.inkSecondary,
                        style: StrokeStyle(lineWidth: isNext ? 2.5 : 1, dash: [5, 4])))
            .contentShape(Rectangle())
        }
    }

    // MARK: Crystals to choose from

    private var tray: some View {
        let choices = viewModel.engine.choices
        return RainbowGrid(count: choices.count) { index in
            if choices.indices.contains(index) { crystalButton(choices[index]) }
        }
    }

    private func crystalButton(_ color: RainbowColor) -> some View {
        let placed = viewModel.engine.isPlaced(color)
        let tried = viewModel.engine.tried.contains(color)
        // A used or wrong crystal stays, faded and marked: not told by colour alone.
        return Button { settled { viewModel.pick(color) } } label: {
            RainbowCrystal(color: color)
                .opacity(placed || tried ? 0.35 : 1)
                .overlay(alignment: .topTrailing) {
                    if placed || tried {
                        Image(systemName: tried ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(PofudukColor.ink)
                            .background(.background, in: Circle())
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(placed || tried)
        .accessibilityLabel(words(color) + (tried ? ", yanlış" : placed ? ", yerinde" : ""))
        .accessibilityIdentifier("rainbow-color-\(color.rawValue)")
    }

    // MARK: Clues

    private var clueList: some View {
        VStack(spacing: 4) {
            ForEach(viewModel.engine.clues.indices, id: \.self) { index in
                clueRow(index)
            }
        }
    }

    @ViewBuilder private func clueRow(_ index: Int) -> some View {
        let engine = viewModel.engine
        if engine.clues.indices.contains(index) {
            let clue = engine.clues[index]
            let broken = engine.broken == clue
            Button { viewModel.hear(clue) } label: {
                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        ForEach(clue.colors) { color in
                            Image(systemName: RainbowPalette.symbol(color))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(RainbowPalette.ink(color))
                                .frame(width: 22, height: 22)
                                .background(RainbowPalette.color(color), in: Circle())
                        }
                    }
                    Text(clue.text)
                        .font(PofudukFont.body)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: broken ? "xmark.circle.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .bold))
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
                .background(PofudukColor.accent.opacity(broken ? 0.22 : 0.07),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(broken ? PofudukColor.ink : .clear, lineWidth: 2))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(broken ? "Tutmuyor: \(clue.text)" : clue.text)
            .accessibilityHint("Dinlemek için dokun")
            .accessibilityIdentifier("rainbow-clue-\(index)")
        }
    }
}
