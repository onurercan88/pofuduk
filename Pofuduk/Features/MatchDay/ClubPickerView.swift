import SwiftUI
import PofudukCore

/// The favourite club's list, pushed from the "Maç Günü" screen and from the settings. The stadium tells clubs with
/// similar names apart.
struct ClubPickerView: View {
    let selected: Club?
    /// nil = "Takımı kaldır".
    let onSelect: (Club?) -> Void
    @State private var query = ""

    var body: some View {
        let clubs = ClubCatalog.bundled.search(query)
        List {
            if selected != nil, query.isEmpty {
                Section {
                    Button(MatchDayTexts.removeClub, role: .destructive) { onSelect(nil) }
                }
            }
            Section {
                ForEach(clubs, id: \.id) { club in
                    Button { onSelect(club) } label: { row(club) }
                        .accessibilityAddTraits(club.id == selected?.id ? .isSelected : [])
                }
                if clubs.isEmpty {
                    Text(MatchDayTexts.nothingFound).foregroundStyle(PofudukColor.inkSecondary)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: MatchDayTexts.searchPrompt)
        .autocorrectionDisabled()
        .navigationTitle(MatchDayTexts.pickerTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ club: Club) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(club.name).foregroundStyle(PofudukColor.ink)
                // Not `.secondary`: inside a button that is a pale shade of the tint.
                Text(club.stadium.name).font(.caption).foregroundStyle(PofudukColor.inkSecondary)
            }
            Spacer()
            if club.id == selected?.id {
                Image(systemName: "checkmark").foregroundStyle(PofudukColor.accent).accessibilityHidden(true)
            }
        }
    }
}
