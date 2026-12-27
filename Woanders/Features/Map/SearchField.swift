import SwiftUI
import WoandersCore

/// Search with its results right below. Arrow keys, Return and Escape work as in a menu.
struct SearchField: View {
    @Bindable var model: MapViewModel
    @FocusState private var isFocused: Bool
    @State private var highlighted = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.inkSecondary).accessibilityHidden(true)
                TextField(placeholder, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isFocused)
                    .accessibilityLabel("Adresse oder Ort suchen")
                    .onSubmit { Task { await submit() } }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onExitCommand {
                        model.query = ""
                        isFocused = false
                    }
                if !model.query.isEmpty {
                    Button("Suche leeren", systemImage: "xmark") { model.query = "" }.buttonStyle(IconButtonStyle())
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .frame(height: Theme.fieldHeight)
            if !model.trimmedQuery.isEmpty {
                Divider()
                results.padding(6)
            }
        }
        .panel(radius: Theme.fieldRadius)
        // A running trip has a fixed route.
        .disabled(model.isTripUnderway)
        .opacity(model.isTripUnderway ? 0.6 : 1)
        .onChange(of: model.query) { highlighted = 0 }
        .onChange(of: model.isSearchFocused) { _, wanted in
            if wanted {
                isFocused = true
                model.isSearchFocused = false
            }
        }
    }

    private var placeholder: String {
        if model.isTripUnderway { return "Fahrt läuft" }
        return model.trip == nil ? "Wohin?" : "Zwischenstopp suchen"
    }

    private var suggestions: [SearchSuggestion] { Array(model.search.suggestions.prefix(6)) }

    @ViewBuilder private var results: some View {
        if let coordinate = model.coordinateFromQuery {
            Button { Task { await model.submitSearch() } } label: {
                PlaceLabel(title: "Koordinaten", detail: coordinate.formatted)
            }
            .buttonStyle(RowButtonStyle(isHighlighted: true))
        } else if suggestions.isEmpty {
            Text(emptyMessage).foregroundStyle(.inkSecondary).padding(10)
        } else {
            VStack(spacing: 2) {
                ForEach(suggestions) { suggestion in
                    Button { Task { await model.choose(suggestion) } } label: {
                        PlaceLabel(title: suggestion.title, detail: suggestion.subtitle)
                    }
                    .buttonStyle(RowButtonStyle(isHighlighted: suggestion.id == highlighted))
                }
            }
        }
    }

    private var emptyMessage: String {
        if model.search.hasFailed { return "Die Suche ist nicht erreichbar. Prüf deine Internetverbindung." }
        return model.search.isSearching ? "Suche läuft …" : "Nichts gefunden. Versuch es mit Ort oder Postleitzahl."
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !suggestions.isEmpty else { return .ignored }
        highlighted = min(max(highlighted + step, 0), suggestions.count - 1)
        return .handled
    }

    private func submit() async {
        if model.coordinateFromQuery == nil, suggestions.indices.contains(highlighted) {
            await model.choose(suggestions[highlighted])
        } else {
            await model.submitSearch()
        }
        isFocused = false
    }
}
