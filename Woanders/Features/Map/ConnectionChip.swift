import SwiftUI
import WoandersCore

/// Always shows whether an iPhone is connected. The popover holds the choice between USB and Wi-Fi.
struct ConnectionChip: View {
    let model: MapViewModel
    @State private var isPresented = false

    private var status: DeviceStatus { model.deviceStatus }

    var body: some View {
        Button { isPresented.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).fontWeight(.semibold).lineLimit(1)
                if let transport = status.readyDevice?.transport {
                    Text(transport == .wifi ? "WLAN" : "USB").foregroundStyle(.inkSecondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: Theme.fieldHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(radius: Theme.fieldRadius)
        .help("Verbindung wählen")
        .accessibilityLabel("Verbindung: \(status.message.title)")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) { details }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(status.message.title).font(.headline)
                Text(status.message.advice).foregroundStyle(.inkSecondary)
            }
            SegmentedChoice(label: "Verbindung", options: ConnectionMode.allCases, selection: model.connectionMode,
                            title: \.title) { mode in
                Task { await model.use(mode) }
            }
            Text(model.connectionMode == .usb
                ? "Am zuverlässigsten."
                : "Kabellos im selben WLAN. Steckt das Kabel, nutzt der Mac trotzdem USB.")
                .font(.callout)
                .foregroundStyle(.inkSecondary)
            if model.availableDevices.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone").font(.callout.weight(.semibold)).foregroundStyle(.inkSecondary)
                    ForEach(model.availableDevices, id: \.id) { device in
                        Button { Task { await model.use(device) } } label: {
                            PlaceLabel(title: device.name, detail: device.model)
                        }
                        .buttonStyle(RowButtonStyle(isHighlighted: status.readyDevice?.id == device.id))
                        .accessibilityAddTraits(status.readyDevice?.id == device.id ? .isSelected : [])
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .foregroundStyle(.ink)
    }

    private var title: String {
        switch status {
        case .searching: "Suche iPhone"
        case .ready(let device): device.name
        case .connecting: "Verbinde"
        case .notConnected, .notInWiFi: "Nicht verbunden"
        case .notTrusted, .developerModeOff, .notResponding: "Nicht bereit"
        case .toolUnavailable: "Xcode fehlt"
        }
    }

    private var symbol: String {
        switch status {
        case .searching, .connecting: "iphone"
        case .ready: "checkmark.circle.fill"
        case .notConnected, .notInWiFi: "iphone.slash"
        default: "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .searching, .connecting: .ink
        case .ready: .connected
        default: .problem
        }
    }
}
