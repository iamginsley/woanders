import SwiftUI
import WoandersCore

/// The heart of the app: the selected place and the switch between here and elsewhere.
struct ControlPanel: View {
    let model: MapViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 24) {
                place.frame(maxWidth: .infinity, alignment: .leading)
                if case .otherActive = model.panelState {
                    Button("Dorthin wechseln") { Task { await model.setLocation() } }
                        .buttonStyle(ChipButtonStyle(isProminent: true))
                        .disabled(!model.canSetLocation)
                }
                LocationSwitch(model: model)
            }
            PlacesBar(model: model)
        }
        .padding(24)
        .panel(radius: Theme.panelRadius)
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).fontWeight(.semibold).foregroundStyle(.inkSecondary)
            HStack(spacing: 6) {
                Text(model.selection?.name ?? "Wohin soll dein iPhone?")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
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
        switch model.panelState {
        case .nothingSelected: "Such oben einen Ort oder klick auf die Karte"
        case .selected: "Ausgewählt, noch nicht aktiv"
        case .active: "Dein iPhone ist jetzt in"
        case .otherActive(let name): "Ausgewählt. Dein iPhone ist noch in: \(name)"
        case .unconfirmed(let name): "Verbindung war unterbrochen. Zuletzt gesetzt: \(name)"
        }
    }
}

/// Two positions, "Hier" and "Woanders". Neither is on while the state is unknown.
private struct LocationSwitch: View {
    let model: MapViewModel
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            half("Hier", .here, hint: "Beendet die Simulation", isEnabled: model.canReset) {
                await model.resetLocation()
            }
            half("Woanders", .elsewhere, hint: "Setzt dein iPhone an den ausgewählten Ort",
                 isEnabled: model.canSetLocation || model.canReset && model.switchSide == .elsewhere) {
                await model.setLocation()
            }
        }
        .padding(4)
        .background(.control, in: .rect(cornerRadius: 20))
        .frame(width: 320)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.switchSide)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Standort des iPhones")
    }

    private func half(_ title: String, _ side: SwitchSide, hint: String, isEnabled: Bool,
                      action: @escaping () async -> Void) -> some View {
        let isOn = model.switchSide == side
        return Button {
            guard !isOn else { return }
            Task { await action() }
        } label: {
            ZStack {
                Text(title).opacity(model.pendingSide == side ? 0 : 1)
                if model.pendingSide == side { ProgressView().controlSize(.small) }
            }
            .font(.title3.weight(.bold))
            .foregroundStyle(isOn && side == .elsewhere ? .onSimulated : isOn ? .ink : .inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background {
                if isOn {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(side == .elsewhere ? .simulated : .controlSelected)
                        .matchedGeometryEffect(id: "knob", in: namespace)
                }
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(hint)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
