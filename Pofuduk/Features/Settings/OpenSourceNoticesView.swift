import SwiftUI

/// The licences that have to travel with the app, from `Resources/Licenses`. LiteRT's own list is long (36,000 lines), so it is
/// shown line by line.
struct OpenSourceNoticesView: View {
    @State private var lines: [String] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(lines.indices, id: \.self) { i in
                    Text(lines[i].isEmpty ? " " : lines[i]).font(.footnote)
                }
            }
            .padding()
        }
        .navigationTitle("Açık kaynak bildirimleri")
        .navigationBarTitleDisplayMode(.inline)
        .task { lines = await Self.read() }
    }

    nonisolated private static func read() async -> [String] {
        guard let folder = Bundle.main.url(forResource: "Licenses", withExtension: nil) else { return [] }
        return ["bildirimler.txt", "LiteRT-LICENSE.txt", "LiteRT-THIRD_PARTY_NOTICE.txt"].flatMap { name in
            let text = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
            return text.components(separatedBy: "\n") + ["", ""]
        }
    }
}
