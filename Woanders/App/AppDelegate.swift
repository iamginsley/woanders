import AppKit

/// Keeps the app alive in the menu bar and asks before it quits with a simulation running.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = WoandersApp.makeModel()
    private var hasDecided = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.watchDevices() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !hasDecided, let active = model.places.active, !isLoggingOut else { return .terminateNow }
        sender.activate()
        let alert = NSAlert()
        alert.messageText = active.isUnconfirmed ? "Dein iPhone steht vielleicht noch woanders" : "Dein iPhone steht noch woanders"
        let place = "Zuletzt gesetzt: \(active.place.name)."
        if model.canReset {
            alert.informativeText = "\(place) Nach dem Beenden setzt Woanders es nicht mehr automatisch zurück."
            alert.addButton(withTitle: "Zurücksetzen und beenden")
            alert.addButton(withTitle: "Abbrechen").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "Trotzdem beenden")
            switch alert.runModal() {
            case .alertFirstButtonReturn: resetAndQuit()
            case .alertThirdButtonReturn: return .terminateNow
            default: break
            }
        } else {
            alert.informativeText = "\(place) Es ist gerade nicht erreichbar und lässt sich deshalb nicht zurücksetzen."
            alert.addButton(withTitle: "Abbrechen").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "Trotzdem beenden")
            if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        }
        return .terminateCancel
    }

    private func resetAndQuit() {
        Task {
            await model.resetLocation()
            if model.places.active == nil {
                hasDecided = true
                NSApp.terminate(nil)
            } else {
                let alert = NSAlert()
                alert.messageText = model.error?.title ?? "Zurücksetzen hat nicht geklappt"
                alert.informativeText = model.error?.advice ?? "Prüf die Verbindung und versuch es noch einmal."
                alert.runModal()
            }
        }
    }

    /// Never hold up a restart or log out.
    private var isLoggingOut: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
    }
}
