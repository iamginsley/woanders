import SwiftUI

struct MapScreen: View {
    let model: MapViewModel
    @State private var panelHeight: CGFloat = 190

    var body: some View {
        MapCanvas(model: model, bottomInset: panelHeight + 24)
            .overlay(alignment: .bottom) {
                ControlPanel(model: model)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { panelHeight = $0 }
                    .frame(maxWidth: 1_000)
                    .padding(24)
            }
            .overlay(alignment: .top) { TopBar(model: model) }
            .ignoresSafeArea()
            .foregroundStyle(.ink)
            .tint(.ink)
            .onChange(of: model.pendingCommand) { _, command in
                // A MacBook moves too, and a reset needs the current place.
                if command != nil { model.macLocation.resume() }
            }
            .task {
                model.macLocation.resume()
                await model.watchDevices()
            }
    }
}

/// Name, search and connection. Everything else lives in the control panel.
private struct TopBar: View {
    let model: MapViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("Woanders")
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .padding(.leading, 72)
                .frame(maxWidth: .infinity, minHeight: Theme.fieldHeight, alignment: .leading)
                // On one line with the window buttons.
                .offset(y: -16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 8) {
                SearchField(model: model)
                StatusBanners(model: model)
            }
            .frame(minWidth: 300, idealWidth: 420, maxWidth: 420)
            HStack(spacing: 8) {
                Button("Echten Standort zeigen", systemImage: "location") { model.showActualLocation() }
                    .buttonStyle(IconButtonStyle())
                    .padding(4)
                    .panel(radius: Theme.fieldRadius)
                    .help("Zeigt, wo dieser Mac und damit dein iPhone wirklich ist")
                ConnectionChip(model: model)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
    }
}
