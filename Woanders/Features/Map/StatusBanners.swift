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
                Banner(message: message, isBusy: model.deviceStatus == .connecting) {
                    if model.deviceStatus == .notConnected(reachableByWiFi: true) {
                        Button("WLAN nutzen") { Task { await model.use(.wifi) } }.buttonStyle(ChipButtonStyle())
                    }
                }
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
