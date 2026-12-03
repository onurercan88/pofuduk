#if DEBUG
import SwiftUI
import WidgetKit
import PofudukCore

/// CI screenshots of the complication views for fresh, old and missing data (`-pofuduk.watchScenario complications`).
/// A watch face can't be set up in a CI simulator, so this only checks the layout: the sizes are approximate and the
/// corner family's curved text is drawn flat. The real faces and the Smart Stack are checked on a watch.
struct ComplicationGallery: View {
    private struct Row: Identifiable {
        let id: String
        let title: String
        let scenario: WatchScenario?
    }

    private let rows = [
        Row(id: "gallery-fresh", title: "Güncel", scenario: .rainyAfternoon),
        Row(id: "gallery-stale", title: "Eski veri (3 saat)", scenario: .stale),
        Row(id: "gallery-expired", title: "6 saatten eski", scenario: .expired),
        Row(id: "gallery-nodata", title: "Veri yok", scenario: nil)
    ]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(rows) { row in
                let shown = row.scenario?.make()
                section(row.title, WatchComplicationContent(glance: shown?.glance, at: shown?.now ?? Date()))
                    .id(row.id)
            }
        }
        .padding(.bottom, 8)
    }

    private func section(_ title: String, _ content: WatchComplicationContent) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(PofudukColor.inkSecondary)
            HStack(spacing: 10) {
                CircularComplicationView(content: content).frame(width: 52, height: 52)
                CornerComplicationView(content: content)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(.white.opacity(0.15)))
            }
            Text(content.inlineText).font(.system(size: 9)).foregroundStyle(PofudukColor.inkSecondary)
            RectangularComplicationView(content: content)
                .padding(8)
                .frame(width: 168, height: 62, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.15)))
            InlineComplicationView(content: content)
                .font(.footnote)
                .lineLimit(1)
        }
    }
}
#endif
