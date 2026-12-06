import SwiftUI
import PofudukCore

/// Home entry card.
struct TrafficCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoftCard {
                HStack(spacing: 12) {
                    Text("🚗").font(.title).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Yol Durumu").font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                        Text("Yakındaki ilçelere şimdiki sürüş süreleri").font(PofudukFont.caption)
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

/// "Yol Durumu": the drive time now to a few nearby and farther districts, with a comment on the traffic.
struct TrafficView: View {
    @Bindable var viewModel: TrafficViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let origin = viewModel.originName {
                    Section { LabeledContent("Çıkış", value: origin) }
                }
                if let note = viewModel.note {
                    Section { Text(note).foregroundStyle(.secondary) }
                }
                rowsSection(title: "Yakında", rows: viewModel.rows.filter { !$0.destination.isFar })
                rowsSection(title: "Biraz daha uzakta", rows: viewModel.rows.filter { $0.destination.isFar })

                Section {
                    Text("Süreler Apple Haritalar'ın şu anki trafiğe göre tahminidir; yolda farklı çıkabilir. “Normalden” gece yarısı sürüşüne göre uzamayı anlatır. Süreleri alabilmek için konumun yaklaşık 500 metreye yuvarlanmış hali ve ilçe merkezlerinin koordinatları Apple Haritalar'a gönderilir.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Yol Durumu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Yenile") { Task { await viewModel.load() } }.disabled(viewModel.isLoading)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Kapat") { dismiss() } }
            }
            .task { await viewModel.loadIfNeeded() }
        }
    }

    @ViewBuilder
    private func rowsSection(title: String, rows: [TrafficViewModel.Row]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { TrafficRow(row: $0) }
            }
        }
    }
}

private struct TrafficRow: View {
    let row: TrafficViewModel.Row

    var body: some View {
        // Name and time on the first line, the comment and the distance on the second, so the comment gets the
        // whole width ("hafif yoğun · normalden 5 dk uzun" wrapped when the time sat in a column beside it).
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.destination.name).font(.headline).foregroundStyle(PofudukColor.ink)
                Spacer(minLength: 8)
                if let entry = row.entry {
                    Text(entry.timeText).font(.title3.weight(.semibold)).foregroundStyle(PofudukColor.ink)
                } else if row.errorText == nil {
                    ProgressView()
                }
            }
            if let entry = row.entry {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let comment = entry.comment {
                        HStack(spacing: 6) {
                            Circle().fill(color(entry.level)).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(comment).font(.subheadline).foregroundStyle(PofudukColor.ink)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(entry.distanceText).font(.caption).foregroundStyle(.secondary)
                }
                if let tollNote = entry.tollNote {
                    Text(tollNote).font(.caption).foregroundStyle(.secondary)
                }
            } else if let error = row.errorText {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.entry?.accessibilityText ?? "\(row.destination.name): \(row.errorText ?? "süre alınıyor")")
    }

    /// The dot only repeats what the words say, so the colour is never the sole signal.
    private func color(_ level: TrafficLevel?) -> Color {
        guard let level else { return .clear }
        switch level {
        case .free: return .green
        case .moderate: return .orange
        case .heavy: return .red
        }
    }
}
