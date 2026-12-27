import CoreLocation
import Observation
import WoandersCore

/// Location of this Mac. The iPhone hangs on its cable, so this stands in for the actual location.
@MainActor @Observable
final class MacLocationService: NSObject, CLLocationManagerDelegate {
    private(set) var coordinate: Coordinate?
    private(set) var problem: UserMessage?

    @ObservationIgnored private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return manager
    }()

    /// Uses a permission given earlier, never asks.
    func resume() {
        #if DEBUG
        if isSimulated { return }
        #endif
        if manager.authorizationStatus == .authorizedAlways { manager.requestLocation() }
    }

    /// Asks for permission the first time, so call it only when people ask for the location.
    func request() {
        problem = nil
        switch manager.authorizationStatus {
        case .denied, .restricted: problem = Self.denied
        case .notDetermined: manager.requestWhenInUseAuthorization()
        default: manager.requestLocation()
        }
    }

    #if DEBUG
    @ObservationIgnored private var isSimulated = false

    func simulate(_ coordinate: Coordinate) {
        self.coordinate = coordinate
        isSimulated = true
    }
    #endif

    private static let denied = UserMessage(
        title: "Standortfreigabe fehlt",
        advice: "Erlaube sie in den Systemeinstellungen unter Datenschutz & Sicherheit > Ortungsdienste.")

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if self.manager.authorizationStatus == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let latest = locations.last.flatMap { Coordinate($0.coordinate) }
        MainActor.assumeIsolated { if let latest { coordinate = latest } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let isDenied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated {
            guard coordinate == nil else { return }
            problem = isDenied ? Self.denied : UserMessage(
                title: "Echter Standort nicht gefunden", advice: "Schalte WLAN am Mac ein und versuch es noch einmal.")
        }
    }
}
