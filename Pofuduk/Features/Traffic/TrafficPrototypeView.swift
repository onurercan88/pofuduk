import SwiftUI
import UIKit
import PofudukCore

/// Prototype screen (Settings › Trafik denemesi): measure the drive times from the current place, on the
/// phone, in the morning rush hour and at night, and copy the result.
struct TrafficPrototypeView: View {
    let place: Place?
    @State private var model = TrafficPrototypeViewModel()

    var body: some View {
        List {
            Section {
                if let place {
                    LabeledContent("Başlangıç", value: place.displayName)
                } else {
                    Text("Önce ana ekranda bir konum bul.").foregroundStyle(.secondary)
                }
                Button {
                    guard let place else { return }
                    Task { await model.run(from: place) }
                } label: {
                    HStack {
                        Text(model.isRunning ? "Ölçülüyor…" : "Ölç")
                        if model.isRunning {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(place == nil || model.isRunning)
                if !model.rows.isEmpty {
                    Button("Sonuçları kopyala") { UIPasteboard.general.string = model.reportText() }
                }
                if let note = model.note {
                    Text(note).font(.footnote).foregroundStyle(.orange)
                }
            } footer: {
                Text("Deneme sürümü. Başlangıç ve hedef ilçe merkezlerinin koordinatları sürüş süresi için Apple Haritalar'a gönderilir. Sabah yoğun saatte ve gece ayrı ayrı ölç, sonuçları kopyala.")
            }

            ForEach(model.rows) { row in
                Section {
                    TrafficRowView(row: row)
                } header: {
                    Text("\(row.destination.name) · \(row.destination.isFar ? "uzak" : "yakın")")
                }
            }
        }
        .navigationTitle("Trafik denemesi")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TrafficRowView: View {
    let row: TrafficPrototypeViewModel.Row

    var body: some View {
        if row.now == nil, let error = row.error {
            Text(error).foregroundStyle(.red)
        } else {
            LabeledContent("Şimdi (tarihsiz)", value: row.now.durationText)
            LabeledContent("Gece 03:00 kalkışı", value: row.night.durationText)
            LabeledContent("Şimdi, ücretli yol yok", value: row.nowNoToll.durationAndDistanceText)
            if let reading = row.reading {
                LabeledContent("Yol · ortalama hız",
                               value: "\(Int(reading.distanceKm.rounded())) km · \(Int(reading.averageSpeedKmh.rounded())) km/sa")
                if let level = reading.level, let delay = reading.delaySeconds {
                    LabeledContent("Gecesine göre",
                                   value: delay >= 60 ? "\(level.turkishName) (+\(TrafficDurationFormatter.format(seconds: delay)))" : level.turkishName)
                }
            }
            if let error = row.error {
                Text(error).font(.footnote).foregroundStyle(.orange)
            }
        }
    }
}
