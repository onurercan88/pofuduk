import SwiftUI
import PofudukCore

/// Province, then district: where the user is driving to.
struct TripDestinationPicker: View {
    let onSelect: (TripDestination) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(TurkishProvinces.search(query)) { province in
                NavigationLink(province.name) {
                    TripDistrictList(province: province) { destination in
                        onSelect(destination)
                        dismiss()
                    }
                }
            }
            .searchable(text: $query, prompt: "İl ara")
            .navigationTitle("İl seç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } } }
        }
    }
}

/// İstanbul's districts are listed; elsewhere the district's name is searched for in Apple Maps.
private struct TripDistrictList: View {
    let province: TurkishProvinces.Province
    let onSelect: (TripDestination) -> Void
    @State private var query = ""
    @State private var found: [TripDestination] = []
    @State private var isSearching = false

    private var builtIn: [TripDestination] { TripDestination.builtInDistricts(of: province) }

    /// The search results on the map. They come from Apple Maps, so they are only listed beside its map.
    private var pins: [TrafficMap.Pin] {
        guard builtIn.isEmpty, query.count >= 2 else { return [] }
        return found.map {
            TrafficMap.Pin(id: $0.title, name: $0.district ?? $0.province, coordinate: $0.coordinate)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !pins.isEmpty {
                TrafficMap(pins: pins).frame(height: 180)
            }
            List {
                Section {
                    row("İl merkezi", TripDestination(province: province))
                }
                Section("İlçeler") {
                    if !builtIn.isEmpty {
                        let wanted = TurkishProvinces.normalize(query)
                        ForEach(builtIn.filter { wanted.isEmpty || TurkishProvinces.normalize($0.title).hasPrefix(wanted) },
                                id: \.title) { row($0.district ?? $0.province, $0) }
                    } else if query.count < 2 {
                        Text("İlçenin adını yaz; Apple Haritalar'da aranır.").foregroundStyle(.secondary)
                    } else if isSearching {
                        ProgressView()
                    } else if found.isEmpty {
                        Text("Sonuç bulunamadı").foregroundStyle(.secondary)
                    } else {
                        ForEach(found, id: \.title) { row($0.district ?? $0.province, $0) }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "İlçe ara")
        .task(id: query) { await search() }
        .navigationTitle(province.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ destination: TripDestination) -> some View {
        Button { onSelect(destination) } label: { Text(title).foregroundStyle(PofudukColor.ink) }
    }

    private func search() async {
        guard builtIn.isEmpty, query.count >= 2 else { return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(350)) // debounce; cancelled when the query changes
        guard !Task.isCancelled else { return }
        let places = await PlaceSearch.search("\(query), \(province.name)")
        guard !Task.isCancelled else { return }
        found = TripDestination.districts(from: places, in: province)
        isSearching = false
    }
}
