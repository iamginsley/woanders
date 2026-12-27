import Foundation
import WoandersCore

enum DeviceStatus: Equatable {
    case searching
    case ready(Device)
    /// The cable is in, but the iPhone is not usable yet.
    case connecting
    case notTrusted
    case developerModeOff(Device)
    /// The cable has been in for a while and the iPhone still does not answer.
    case notResponding
    case notConnected(reachableByWiFi: Bool)
    /// `devicectl` is missing, usually because Xcode is not installed.
    case toolUnavailable

    /// How long an iPhone may take after plugging in before people get advice.
    static let connectingLimit: TimeInterval = 10

    var readyDevice: Device? {
        if case .ready(let device) = self { device } else { nil }
    }

    /// Something is wrong and needs the person's attention.
    var isProblem: Bool {
        switch self {
        case .searching, .ready, .connecting: false
        default: true
        }
    }

    /// Combines what `devicectl` lists with what is physically on the cable.
    init(devices: [Device], isCableAttached: Bool, attachedFor seconds: TimeInterval) {
        guard isCableAttached else {
            self = .notConnected(reachableByWiFi: devices.contains { $0.transport == .wifi && $0.isPaired })
            return
        }
        let wired = devices.filter { $0.transport == .usb }
        if let device = wired.first(where: { $0.isPaired && $0.isDeveloperModeEnabled }) {
            self = .ready(device)
        } else if let device = wired.first(where: \.isPaired) {
            self = .developerModeOff(device)
        } else if !wired.isEmpty {
            self = .notTrusted
        } else {
            self = seconds < Self.connectingLimit ? .connecting : .notResponding
        }
    }
}

struct UserMessage: Equatable {
    var title: String
    var advice: String
    /// Technical output, offered for copying only.
    var details: String?
}

extension DeviceStatus {
    var message: UserMessage {
        switch self {
        case .searching:
            UserMessage(title: "iPhone wird gesucht", advice: "Das dauert nur einen Moment.")
        case .ready(let device):
            UserMessage(title: "Verbunden über USB", advice: "\(device.name), \(device.model), iOS \(device.osVersion)")
        case .connecting:
            UserMessage(title: "iPhone wird verbunden", advice: "Entsperre es, falls es gesperrt ist.")
        case .notTrusted:
            UserMessage(title: "iPhone vertraut diesem Mac nicht",
                        advice: "Entsperre dein iPhone und tippe auf „Vertrauen“.")
        case .developerModeOff:
            UserMessage(title: "Entwicklermodus ist aus",
                        advice: "Schalte ihn am iPhone unter Einstellungen > Datenschutz & Sicherheit ein.")
        case .notResponding:
            UserMessage(title: "iPhone antwortet nicht",
                        advice: "Entsperre es und tippe auf „Vertrauen“. Hilft das nicht, steck das Kabel neu an.")
        case .notConnected(reachableByWiFi: true):
            UserMessage(title: "iPhone nicht angesteckt",
                        advice: "Es ist im WLAN erreichbar, Woanders braucht aber noch das USB-Kabel.")
        case .notConnected(reachableByWiFi: false):
            UserMessage(title: "Kein iPhone verbunden", advice: "Schließ dein iPhone per USB an und entsperre es.")
        case .toolUnavailable:
            UserMessage(title: "Xcode fehlt", advice: "Installiere Xcode 27 oder neuer und öffne es einmal.")
        }
    }
}

extension UserMessage {
    init(_ error: any Error) {
        switch error as? SimulatorError {
        case .deviceLocked:
            self.init(title: "iPhone ist gesperrt", advice: "Entsperre es und versuch es noch einmal.")
        case .deviceNotFound:
            self.init(title: "iPhone nicht gefunden", advice: "Steck das Kabel neu an und versuch es noch einmal.")
        case .developerModeOff:
            self.init(title: "Entwicklermodus ist aus",
                      advice: "Schalte ihn am iPhone unter Einstellungen > Datenschutz & Sicherheit ein.")
        case .timedOut:
            self.init(title: "iPhone antwortet nicht",
                      advice: "Entsperre es, prüf das Kabel und versuch es noch einmal.")
        case .toolMissing:
            self.init(title: "Xcode fehlt", advice: "Installiere Xcode 27 oder neuer und öffne es einmal.")
        case .commandFailed(let details):
            self.init(title: "iPhone hat den Befehl abgelehnt",
                      advice: "Versuch es noch einmal. Hilft das nicht, starte das iPhone neu.", details: details)
        case nil:
            self.init(title: "Unerwarteter Fehler", advice: "Versuch es noch einmal.", details: "\(error)")
        }
    }
}
