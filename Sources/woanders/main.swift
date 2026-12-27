import Foundation
import WoandersCore

let usage = """
Woanders, Prototyp

  woanders geraete            Verbundene iPhones anzeigen
  woanders setzen LAT,LON     Standort setzen, z. B. 47.4461,12.3918
  woanders zuruecksetzen      Zum echten Standort zurückkehren
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// The prototype only talks to a paired iPhone on a cable.
func usbDevice(_ simulator: LocationSimulator) throws -> Device {
    let candidates = try simulator.devices().filter { $0.transport == .usb && $0.isPaired }
    guard let device = candidates.first else {
        fail("Kein iPhone per USB gefunden. Schließ es an, entsperre es und tippe auf „Vertrauen“.")
    }
    guard candidates.count == 1 else { fail("Mehrere iPhones per USB verbunden. Lass nur eines angeschlossen.") }
    guard device.isDeveloperModeEnabled else {
        fail("Der Entwicklermodus ist aus. Schalte ihn am iPhone unter Einstellungen > Datenschutz & Sicherheit ein.")
    }
    return device
}

let simulator = LocationSimulator()
let arguments = Array(CommandLine.arguments.dropFirst())

do {
    switch arguments.first {
    case "geraete" where arguments.count == 1:
        let devices = try simulator.devices()
        if devices.isEmpty { print("Keine iPhones gefunden.") }
        for device in devices {
            let transport = switch device.transport {
            case .usb: "USB"
            case .wifi: "WLAN"
            case .unknown: "andere Verbindung"
            case nil: "nicht verbunden"
            }
            print("\(device.name): \(device.model), iOS \(device.osVersion), \(transport), "
                + "Entwicklermodus \(device.isDeveloperModeEnabled ? "an" : "aus")")
        }
    case "setzen" where arguments.count > 1:
        guard let coordinate = Coordinate(parsing: arguments.dropFirst().joined(separator: " ")) else {
            fail("Ungültige Koordinaten. Beispiel: woanders setzen 47.4461,12.3918")
        }
        let device = try usbDevice(simulator)
        try simulator.set(coordinate, on: device.id)
        print("Standort gesetzt auf \(coordinate.latitude), \(coordinate.longitude) (\(device.name)).")
    case "zuruecksetzen" where arguments.count == 1:
        let device = try usbDevice(simulator)
        try simulator.clear(on: device.id)
        print("Simulation beendet, \(device.name) nutzt wieder den echten Standort.")
    default:
        fail(usage)
    }
} catch SimulatorError.deviceLocked {
    fail("Das iPhone ist gesperrt. Entsperre es und versuch es noch einmal.")
} catch SimulatorError.deviceNotFound {
    fail("Das iPhone wurde nicht gefunden. Steck das Kabel neu an.")
} catch SimulatorError.developerModeOff {
    fail("Der Entwicklermodus ist aus. Schalte ihn am iPhone unter Einstellungen > Datenschutz & Sicherheit ein.")
} catch SimulatorError.timedOut {
    fail("Das iPhone antwortet nicht. Entsperre es und prüf das Kabel.")
} catch SimulatorError.toolMissing {
    fail("devicectl fehlt. Installiere Xcode 27 oder neuer.")
} catch SimulatorError.commandFailed(let details) {
    fail("Das iPhone hat den Befehl nicht angenommen.\n\(details)")
} catch {
    fail("Fehler: \(error.localizedDescription)")
}
