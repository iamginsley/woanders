import SwiftUI

@main
struct WoandersApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private var model: MapViewModel { delegate.model }

    var body: some Scene {
        Window("Woanders", id: "map") {
            MapScreen(model: model).frame(minWidth: 820, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands { LocationCommands(model: model) }
        MenuBarExtra {
            MenuBarMenu(model: model)
        } label: {
            MenuBarIcon(model: model)
        }
    }

    static func makeModel() -> MapViewModel {
        #if DEBUG
        if Demo.isEnabled { return Demo.viewModel() }
        // Unit tests run inside the app: keep them away from real data and devices.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return MapViewModel(devices: DemoDeviceService(), cable: DemoCable(isAttached: false),
                                places: PlaceRepository(fileURL: nil), settings: Demo.freshSettings())
        }
        #endif
        return MapViewModel(devices: DevicectlService(), cable: USBCableMonitor(),
                            places: PlaceRepository(fileURL: PlaceRepository.defaultURL, isNewSession: true),
                            notifications: MacNotificationService())
    }
}

/// Every action of the window is reachable from the menu bar.
struct LocationCommands: Commands {
    let model: MapViewModel

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Ort suchen") { model.isSearchFocused = true }.keyboardShortcut("f")
        }
        CommandMenu("Standort") {
            Button("Standort setzen") { Task { await model.setLocation() } }
                .keyboardShortcut(.return)
                .disabled(!model.canSetLocation)
            Button("Auf echten Standort zurücksetzen") { Task { await model.resetLocation() } }
                .keyboardShortcut("r")
                .disabled(!model.canReset)
            Divider()
            Button("Fahrt planen …") { model.planTrip() }.disabled(!model.canPlanTrip)
            Button("Fahrt starten") { Task { await model.startTrip() } }.disabled(!model.canStartTrip)
            Button("Fahrt pausieren oder fortsetzen") {
                if model.trip?.phase == .paused { model.resumeTrip() } else { model.pauseTrip() }
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(model.trip?.phase != .driving && !model.canResumeTrip)
            Button("Fahrt beenden") { Task { await model.endTrip() } }.disabled(!model.isTripUnderway)
            Divider()
            Button(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") {
                if let place = model.selection { model.places.toggleFavorite(place) }
            }
            .keyboardShortcut("d")
            .disabled(model.selection == nil)
            Picker("Verbindung", selection: Binding(
                get: { model.connectionMode }, set: { mode in Task { await model.use(mode) } })) {
                ForEach(ConnectionMode.allCases, id: \.self) { Text($0.title) }
            }
            Button("Diesen Mac auf der Karte zeigen") { model.showActualLocation() }
                .keyboardShortcut("l")
            Divider()
            Button("Verlauf löschen") { model.places.clearHistory() }
                .disabled(model.places.history.isEmpty)
            #if DEBUG
            if let cable = Demo.cable {
                Divider()
                Button("Beispiel: Kabel an- oder abstecken") { cable.toggle() }
            }
            #endif
        }
    }

    private var isFavorite: Bool {
        model.selection.map(model.places.isFavorite) ?? false
    }
}
