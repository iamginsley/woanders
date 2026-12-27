import SwiftUI
import WoandersCore

/// The heart of the app: the selected place, and the buttons to set and reset the location.
struct ControlPanel: View {
    let model: MapViewModel

    var body: some View {
        Group {
            if let trip = model.trip {
                if trip.phase == .planning {
                    TripPlanner(model: model, trip: trip)
                } else {
                    TripProgress(model: model, trip: trip)
                }
            } else {
                placePanel
            }
        }
        .padding(24)
        .panel(radius: Theme.panelRadius)
    }

    private var placePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 24) {
                place.frame(maxWidth: .infinity, alignment: .leading)
                if model.canPlanTrip {
                    Button("Hinfahren …") { model.planTrip() }
                        .buttonStyle(ChipButtonStyle())
                        .help("Plant eine Fahrt auf echten Straßen")
                }
                HStack(spacing: 10) {
                    ResetButton(model: model)
                    SetButton(model: model)
                }
            }
            PlacesBar(model: model)
        }
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                if model.panelState == .active { Circle().fill(.simulated).frame(width: 9, height: 9) }
                Text(caption).fontWeight(.semibold).foregroundStyle(.inkSecondary)
            }
            HStack(spacing: 6) {
                PanelTitle(model.selection?.name ?? "Wohin soll dein iPhone?")
                if let selection = model.selection {
                    let isFavorite = model.places.isFavorite(selection)
                    Button(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
                           systemImage: isFavorite ? "star.fill" : "star") {
                        model.places.toggleFavorite(selection)
                    }
                    .buttonStyle(IconButtonStyle())
                    .help(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
                }
            }
            if let selection = model.selection {
                Text([selection.detail, selection.coordinate.formatted].filter { !$0.isEmpty }.joined(separator: " · "))
                    .monospacedDigit()
                    .foregroundStyle(.inkSecondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
    }

    private var caption: String {
        if model.wasJustReset { return "Zurückgesetzt. Hängt das iPhone noch am alten Ort, starte es neu" }
        return switch model.panelState {
        case .nothingSelected: "Such oben einen Ort oder klick auf die Karte"
        case .selected: "Ausgewählt, noch nicht aktiv"
        case .active: "Dein iPhone ist jetzt in"
        case .otherActive(let name): "Ausgewählt. Dein iPhone ist noch in: \(name)"
        case .unconfirmed(let name): "Verbindung war unterbrochen. Zuletzt gesetzt: \(name)"
        }
    }
}

/// Puts the iPhone at the selected place. Says so once it is there.
private struct SetButton: View {
    let model: MapViewModel

    var body: some View {
        Button { Task { await model.setLocation() } } label: {
            CommandLabel(title: model.isSelectionActive ? "Gesetzt" : "Setzen",
                         symbol: model.isSelectionActive ? "checkmark" : "mappin.and.ellipse",
                         isRunning: model.pendingCommand == .set)
        }
        .buttonStyle(LargeButtonStyle(fill: .ink, text: .surface))
        .disabled(!model.canSetLocation)
        .help("Setzt dein iPhone an den ausgewählten Ort")
    }
}

/// Sends the reset every time, even if the app believes the iPhone is at its actual location already.
struct ResetButton: View {
    let model: MapViewModel

    var body: some View {
        Button { Task { await model.resetLocation() } } label: {
            CommandLabel(title: "Zurücksetzen", symbol: "arrow.counterclockwise", isRunning: model.pendingCommand == .reset)
        }
        .buttonStyle(LargeButtonStyle(fill: .reset, text: .white))
        .disabled(!model.canReset)
        .help("Beendet jede Simulation, dein iPhone nutzt wieder den echten Standort")
    }
}

private struct CommandLabel: View {
    let title: String
    let symbol: String
    let isRunning: Bool

    var body: some View {
        Label(title, systemImage: symbol)
            .opacity(isRunning ? 0 : 1)
            .overlay { if isRunning { ProgressView().controlSize(.small) } }
    }
}
