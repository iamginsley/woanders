import AppKit
import SwiftUI
import WoandersCore

/// Connection problems and the latest error, right below the search field.
struct StatusBanners: View {
    let model: MapViewModel

    var body: some View {
        // Search results need the room while people type.
        if model.trimmedQuery.isEmpty {
            if model.deviceStatus.isProblem || model.deviceStatus == .connecting {
                let message = model.deviceStatus.message
                Banner(message: message, isBusy: model.deviceStatus == .connecting) {}
            }
            if let error = model.error {
                Banner(message: error, isBusy: false) {
                    if let details = error.details {
                        Button("Details kopieren") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(details, forType: .string)
                        }
                        .buttonStyle(ChipButtonStyle())
                    }
                    Button("Schließen", systemImage: "xmark") { model.error = nil }.buttonStyle(IconButtonStyle())
                }
            }
        }
    }
}

private struct Banner<Actions: View>: View {
    let message: UserMessage
    let isBusy: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.problem).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(message.title).fontWeight(.semibold)
                Text(message.advice).foregroundStyle(.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            actions
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .panel(radius: Theme.fieldRadius)
    }
}

/// Always shows whether an iPhone is connected. Details open in a popover.
struct ConnectionChip: View {
    let status: DeviceStatus
    @State private var isPresented = false

    var body: some View {
        Button { isPresented.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).fontWeight(.semibold).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(height: Theme.fieldHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(radius: Theme.fieldRadius)
        .help(status.message.title)
        .accessibilityLabel("Verbindung: \(status.message.title)")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(status.message.title).font(.headline)
                Text(status.message.advice).foregroundStyle(.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 280, alignment: .leading)
        }
    }

    private var title: String {
        switch status {
        case .searching: "Suche iPhone"
        case .ready(let device): device.name
        case .connecting: "Verbinde"
        case .notConnected: "Nicht verbunden"
        case .notTrusted, .developerModeOff, .notResponding: "Nicht bereit"
        case .toolUnavailable: "Xcode fehlt"
        }
    }

    private var symbol: String {
        switch status {
        case .searching, .connecting: "iphone"
        case .ready: "checkmark.circle.fill"
        case .notConnected: "iphone.slash"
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
