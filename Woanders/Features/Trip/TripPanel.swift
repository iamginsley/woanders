import SwiftUI
import WoandersCore

/// Takes the place of the control panel's content while a trip is planned.
struct TripPlanner: View {
    let model: MapViewModel
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fahrt planen").fontWeight(.semibold).foregroundStyle(.inkSecondary)
                    PanelTitle("Nach \(trip.destination.name)")
                    summary
                }
                Spacer()
                Button("Planung schließen", systemImage: "xmark") { model.cancelPlanning() }
                    .buttonStyle(IconButtonStyle())
                    .help("Planung schließen")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Label(trip.start.name, systemImage: "circle.fill").modifier(EndChip())
                    ForEach(Array(trip.stops.enumerated()), id: \.element.id) { index, stop in
                        arrow
                        StopChip(model: model, stop: stop, number: index + 1)
                    }
                    arrow
                    Label(trip.destination.name, systemImage: "mappin").modifier(EndChip())
                    if trip.stops.isEmpty {
                        Text("Für Zwischenstopps auf die Karte klicken oder oben suchen")
                            .foregroundStyle(.inkSecondary)
                            .padding(.leading, 8)
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 16) {
                SegmentedChoice(label: "Verkehrsmittel", options: Transport.allCases, selection: trip.transport,
                                title: \.title) { transport in
                    model.changeTrip { $0.setTransport(transport) }
                }
                .frame(width: 240)
                SpeedControl(trip: trip)
                Spacer()
                Button { Task { await model.startTrip() } } label: {
                    if model.isWorking { ProgressView().controlSize(.small) } else { Text("Fahrt starten") }
                }
                .buttonStyle(ChipButtonStyle(isProminent: true))
                .disabled(!model.canStartTrip)
            }
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.inkSecondary).accessibilityHidden(true)
    }

    @ViewBuilder private var summary: some View {
        switch trip.route {
        case .loading:
            Text("Strecke wird berechnet …").foregroundStyle(.inkSecondary)
        case .ready(let path, _, _):
            Text("\(Arc.distanceLabel(meters: path.length)) · \((trip.remainingTime ?? 0).durationLabel)")
                .monospacedDigit()
                .foregroundStyle(.inkSecondary)
        case .failed(let message):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.problem).accessibilityHidden(true)
                Text("\(message.title). \(message.advice)")
                Button("Erneut versuchen") { model.changeTrip { _ in } }.buttonStyle(ChipButtonStyle())
            }
        }
    }
}

private struct EndChip: ViewModifier {
    func body(content: Content) -> some View {
        content
            .imageScale(.small)
            .fontWeight(.medium)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(.controlSelected))
    }
}

private struct StopChip: View {
    let model: MapViewModel
    let stop: TripStop
    let number: Int

    private static let pauses: [TimeInterval] = [0, 60, 300, 900, 1_800, 3_600]

    var body: some View {
        Menu {
            Picker("Aufenthalt", selection: Binding(
                get: { stop.pause }, set: { pause in model.trip?.setPause(pause, for: stop) })) {
                ForEach(Self.pauses, id: \.self) { Text(Self.label($0)) }
            }
            .pickerStyle(.inline)
            Divider()
            if number > 1 { Button("Früher anfahren") { model.changeTrip { $0.moveStopForward(stop) } } }
            Button("Zwischenstopp entfernen") { model.changeTrip { $0.removeStop(stop) } }
        } label: {
            Text("\(number)  \(stop.place.name) · \(Self.label(stop.pause))")
        }
        .menuStyle(.button)
        .buttonStyle(ChipButtonStyle())
        .fixedSize()
        .accessibilityLabel("Zwischenstopp \(number): \(stop.place.name), \(Self.label(stop.pause))")
    }

    private static func label(_ pause: TimeInterval) -> String {
        pause == 0 ? "ohne Halt" : pause.durationLabel
    }
}

/// Takes the place of the control panel's content while the iPhone is on its way.
struct TripProgress: View {
    let model: MapViewModel
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption).fontWeight(.semibold).foregroundStyle(.inkSecondary)
                    PanelTitle(trip.currentStop?.place.name ?? trip.destination.name)
                    Text(details).monospacedDigit().foregroundStyle(.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ResetButton(model: model)
            }
            Capsule().fill(.control)
                .overlay(alignment: .leading) {
                    GeometryReader { Capsule().fill(.simulated).frame(width: max(6, $0.size.width * trip.progress)) }
                }
                .frame(height: 6)
                .accessibilityElement()
                .accessibilityLabel("Fortschritt der Fahrt")
                .accessibilityValue(trip.progress.formatted(.percent.precision(.fractionLength(0))))
            HStack(spacing: 8) {
                if trip.phase == .paused {
                    Button("Weiterfahren", systemImage: "play.fill") { model.resumeTrip() }
                        .buttonStyle(ChipButtonStyle(isProminent: true))
                        .disabled(!model.canResumeTrip)
                } else {
                    Button("Pause", systemImage: "pause.fill") { model.pauseTrip() }
                        .buttonStyle(ChipButtonStyle(isProminent: true))
                }
                if trip.currentStop != nil {
                    Button("Halt beenden") { trip.skipWaiting() }.buttonStyle(ChipButtonStyle())
                }
                SpeedControl(trip: trip)
                Spacer()
                AutoResetControl(model: model)
                Button("iPhone zeigen") { model.showTrip() }.buttonStyle(ChipButtonStyle())
                Button("Fahrt beenden") { Task { await model.endTrip() } }
                    .buttonStyle(ChipButtonStyle())
                    .help("Beendet die Fahrt, dein iPhone bleibt an dieser Stelle")
            }
        }
    }

    private var caption: String {
        if trip.phase == .paused {
            if trip.interruption != nil { return "Kurz unterbrochen, fährt von selbst weiter nach" }
            return model.deviceStatus.readyDevice == nil ? "Angehalten, Verbindung unterbrochen" : "Pause auf dem Weg nach"
        }
        if let waiting = trip.drive?.waiting, trip.currentStop != nil {
            return "Zwischenstopp, weiter in \(waiting.durationLabel)"
        }
        return "Dein iPhone ist unterwegs nach"
    }

    private var details: String {
        guard let drive = trip.drive else { return "" }
        var text = "Noch \(Arc.distanceLabel(meters: drive.path.length - drive.travelled)) · \(drive.remainingTime.durationLabel)"
        if trip.phase == .driving {
            let arrival = Date.now.addingTimeInterval(drive.remainingTime)
            text += " · Ankunft \(arrival.formatted(.dateTime.hour().minute().locale(Locale(identifier: "de_AT"))))"
        }
        return text
    }
}

private struct SpeedControl: View {
    let trip: Trip

    var body: some View {
        HStack(spacing: 0) {
            Button("Langsamer", systemImage: "minus") { trip.changeSpeed(by: -1) }.disabled(!trip.canGoSlower)
            Text("\(Int(trip.speed)) km/h").fontWeight(.semibold).monospacedDigit().frame(width: 74)
            Button("Schneller", systemImage: "plus") { trip.changeSpeed(by: 1) }.disabled(!trip.canGoFaster)
        }
        .buttonStyle(IconButtonStyle())
        .background(.control, in: .rect(cornerRadius: Theme.controlRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tempo")
        .accessibilityValue("\(Int(trip.speed)) Kilometer pro Stunde")
        .accessibilityAdjustableAction { trip.changeSpeed(by: $0 == .increment ? 1 : -1) }
    }
}

struct PanelTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 34, weight: .heavy, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
    }
}

extension TimeInterval {
    /// "40 Sek.", "14 Min.", "1 Std. 5 Min."
    var durationLabel: String {
        if self < 59.5 { return "\(Int(rounded(.up))) Sek." }
        let minutes = Int((self / 60).rounded())
        if minutes < 60 { return "\(minutes) Min." }
        return minutes % 60 == 0 ? "\(minutes / 60) Std." : "\(minutes / 60) Std. \(minutes % 60) Min."
    }
}
