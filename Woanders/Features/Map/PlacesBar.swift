import SwiftUI

/// Favorites and recent places as chips, the complete list in a popover.
struct PlacesBar: View {
    let model: MapViewModel
    @State private var showsAll = false

    var body: some View {
        HStack(spacing: 8) {
            if favorites.isEmpty && recent.isEmpty {
                Text("Hier erscheinen deine Favoriten und letzten Orte.").foregroundStyle(.inkSecondary)
                Spacer()
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(favorites) { chip($0, symbol: "star.fill") }
                        if !favorites.isEmpty && !recent.isEmpty {
                            Rectangle().fill(.controlSelected).frame(width: 1, height: 20).padding(.horizontal, 4)
                        }
                        ForEach(recent) { chip($0, symbol: "clock") }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                AutoResetControl(model: model)
                Button("Alle Orte") { showsAll.toggle() }
                    .buttonStyle(ChipButtonStyle())
                    .popover(isPresented: $showsAll, arrowEdge: .top) {
                        PlacesList(model: model) { showsAll = false }
                    }
            }
        }
        .frame(minHeight: 32)
    }

    private var favorites: [Place] { model.places.favorites }

    /// A favorite shows up once, not again as a recent place.
    private var recent: [Place] {
        model.places.history.map(\.place).filter { !model.places.isFavorite($0) }.prefix(4).map { $0 }
    }

    private func chip(_ place: Place, symbol: String) -> some View {
        let isSelected = model.selection?.isSameSpot(as: place) == true
        return Button { model.select(place) } label: {
            Label(place.name, systemImage: symbol).imageScale(.small)
        }
        .buttonStyle(ChipButtonStyle(isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PlacesList: View {
    let model: MapViewModel
    let close: () -> Void
    @State private var renaming: Place?
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if !model.places.favorites.isEmpty { header("Favoriten") }
                ForEach(model.places.favorites) { place in
                    row(place, detail: place.detail) {
                        Button("Umbenennen …") {
                            newName = place.name
                            renaming = place
                        }
                        Button("Aus Favoriten entfernen") { model.places.toggleFavorite(place) }
                    }
                }
                if !model.places.history.isEmpty { header("Verlauf") }
                ForEach(model.places.history) { entry in
                    row(entry.place, detail: entry.date.relativeLabel) {
                        Button("Aus Verlauf entfernen") { model.places.removeFromHistory(entry) }
                        Button("Verlauf löschen") { model.places.clearHistory() }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 340)
        .frame(maxHeight: 420)
        .foregroundStyle(.ink)
        .alert("Favorit umbenennen",
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { place in
            TextField("Name", text: $newName)
            Button("Umbenennen") { model.places.renameFavorite(place, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.callout.weight(.semibold)).foregroundStyle(.inkSecondary)
            .padding(.horizontal, 10).padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ place: Place, detail: String, @ViewBuilder actions: @escaping () -> some View) -> some View {
        HStack(spacing: 0) {
            Button {
                model.select(place)
                close()
            } label: {
                PlaceLabel(title: place.name, detail: detail)
            }
            .buttonStyle(RowButtonStyle())
            Menu("Aktionen für \(place.name)", systemImage: "ellipsis") { actions() }
                .menuStyle(.button)
                .buttonStyle(IconButtonStyle())
                .menuIndicator(.hidden)
        }
        .contextMenu { actions() }
    }
}

struct PlaceLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).fontWeight(.medium).lineLimit(1)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(.inkSecondary).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct RowButtonStyle: ButtonStyle {
    var isHighlighted = false
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isHighlighted || isHovered ? Color.control : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

extension Date {
    /// "Heute, 09:12"
    var relativeLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_AT")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: self)
    }
}
