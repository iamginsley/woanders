import SwiftUI
import WoandersCore

/// Filled while the iPhone is somewhere else, so a glance at the menu bar is enough.
struct MenuBarIcon: View {
    let model: MapViewModel

    var body: some View {
        Image(systemName: symbol).accessibilityLabel("Woanders: \(model.simulationSummary)")
    }

    private var symbol: String {
        guard let active = model.places.active else { return "mappin.circle" }
        if model.trip?.phase == .paused { return "pause.circle.fill" }
        return active.isUnconfirmed ? "questionmark.circle.fill" : "mappin.circle.fill"
    }
}

struct MenuBarMenu: View {
    let model: MapViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.simulationSummary)
        Text(connection)
        if let date = model.resetDate { Text("Zurücksetzen um \(date.timeLabel)") }
        Divider()
        Button("Zurücksetzen") { Task { await model.resetFromMenu() } }.disabled(!model.canReset)
        Menu("Automatisch zurücksetzen") {
            ForEach(MapViewModel.resetDelays, id: \.self) { delay in
                Button("In \(delay.durationLabel)") { model.scheduleReset(in: delay) }
            }
            if model.resetDate != nil {
                Divider()
                Button("Ausschalten") { model.scheduleReset(at: nil) }
            }
        }
        .disabled(!model.canScheduleReset)
        if model.isTripUnderway {
            Divider()
            if model.trip?.phase == .paused {
                Button("Weiterfahren") { model.resumeTrip() }.disabled(!model.canResumeTrip)
            } else {
                Button("Fahrt pausieren") { model.pauseTrip() }
            }
            Button("Fahrt beenden") { Task { await model.endTrip() } }
        }
        places("Favorit setzen", model.places.favorites)
        places("Zuletzt", model.places.history.map(\.place).filter { !model.places.isFavorite($0) }.prefix(3).map { $0 })
        Divider()
        Button("Woanders öffnen") {
            openWindow(id: "map")
            NSApp.activate()
        }
        Button("Beenden") { NSApp.terminate(nil) }
    }

    @ViewBuilder private func places(_ title: String, _ places: [Place]) -> some View {
        if !places.isEmpty {
            Section(title) {
                ForEach(places) { place in
                    Button(place.name) { Task { await model.setFromMenu(place) } }.disabled(!model.canSetFromMenu)
                }
            }
        }
    }

    private var connection: String {
        guard let device = model.deviceStatus.readyDevice else { return model.deviceStatus.message.title }
        return "\(device.name) · \(device.transport == .wifi ? "WLAN" : "USB")"
    }
}

extension MapViewModel {
    /// One line on where the iPhone is.
    var simulationSummary: String {
        if let trip, isTripUnderway {
            let state = trip.phase == .paused ? "Angehalten auf dem Weg nach" : "Unterwegs nach"
            return "\(state) \(trip.destination.name)"
        }
        guard let active = places.active else { return "Echter Standort" }
        return active.isUnconfirmed ? "Zuletzt gesetzt: \(active.place.name)" : "iPhone ist in: \(active.place.name)"
    }
}
