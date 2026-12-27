import Foundation
import WoandersCore

enum ConnectionMode: String, CaseIterable {
    case usb, wifi

    var title: String { self == .usb ? "USB" : "WLAN" }
}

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
    case notInWiFi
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
    /// `seconds` is how long the app has been waiting for an iPhone on this connection.
    init(devices: [Device], mode: ConnectionMode, isCableAttached: Bool, waitedFor seconds: TimeInterval,
         preferredID: String? = nil) {
        let candidates = Self.candidates(devices, mode: mode, isCableAttached: isCableAttached)
        let device = candidates.first { $0.id == preferredID } ?? candidates.first
        if let device {
            self = !device.isPaired ? .notTrusted : device.isDeveloperModeEnabled ? .ready(device) : .developerModeOff(device)
        } else if mode == .usb, !isCableAttached {
            self = .notConnected(reachableByWiFi: devices.contains { $0.transport == .wifi && $0.isPaired })
        } else if seconds < Self.connectingLimit {
            self = .connecting
        } else {
            self = mode == .usb ? .notResponding : .notInWiFi
        }
    }

    /// iPhones usable on this connection, the ready ones first. With the cable in, the Mac always
    /// uses it, so Wi-Fi mode accepts both.
    static func candidates(_ devices: [Device], mode: ConnectionMode, isCableAttached: Bool) -> [Device] {
        let usable = devices.filter {
            switch $0.transport {
            case .usb: isCableAttached
            case .wifi: mode == .wifi && $0.isPaired
            default: false
            }
        }
        func rank(_ device: Device) -> Int { device.isPaired ? (device.isDeveloperModeEnabled ? 0 : 1) : 2 }
        return usable.sorted { (rank($0), $0.name, $0.id) < (rank($1), $1.name, $1.id) }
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
            UserMessage(title: device.transport == .wifi ? "Verbunden über WLAN" : "Verbunden über USB",
                        advice: "\(device.name), \(device.model), iOS \(device.osVersion)")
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
                        advice: "Steck das Kabel an oder verbinde dich über WLAN.")
        case .notConnected(reachableByWiFi: false):
            UserMessage(title: "Kein iPhone verbunden", advice: "Schließ dein iPhone per USB an und entsperre es.")
        case .notInWiFi:
            UserMessage(title: "iPhone nicht im WLAN gefunden",
                        advice: "Entsperre es. Es muss im selben WLAN sein und war mindestens einmal per Kabel verbunden.")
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
            self.init(title: "iPhone nicht gefunden", advice: "Prüf die Verbindung und versuch es noch einmal.")
        case .developerModeOff:
            self.init(title: "Entwicklermodus ist aus",
                      advice: "Schalte ihn am iPhone unter Einstellungen > Datenschutz & Sicherheit ein.")
        case .timedOut:
            self.init(title: "iPhone antwortet nicht",
                      advice: "Entsperre es, prüf die Verbindung und versuch es noch einmal.")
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
