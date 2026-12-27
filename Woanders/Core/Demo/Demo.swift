#if DEBUG
import Foundation
import WoandersCore

/// Sample data for screenshots and tests, never touches a real iPhone.
///
/// Launch flags: `-WoandersDemo`, plus `-WoandersActive`, `-WoandersDisconnected`
/// `-WoandersNoLocation`, `-WoandersTrip` (planned), `-WoandersDrive` (running) or `-WoandersQuery "Text"`.
@MainActor
enum Demo {
    static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
    static var isEnabled: Bool { has("-WoandersDemo") }

    private(set) static var cable: DemoCable?

    /// Never reads or changes the real settings.
    static func freshSettings() -> UserDefaults {
        let name = "com.iamginsley.woanders.demo"
        let settings = UserDefaults(suiteName: name)!
        settings.removePersistentDomain(forName: name)
        return settings
    }

    static func viewModel() -> MapViewModel {
        func place(_ name: String, _ detail: String, _ latitude: Double, _ longitude: Double) -> Place {
            Place(name: name, detail: detail, coordinate: Coordinate(latitude: latitude, longitude: longitude)!)
        }
        let center = place("Hinterstadt", "6370 Kitzbühel, Österreich", 47.44620, 12.39190)
        let lake = place("Schwarzsee", "6370 Kitzbühel, Österreich", 47.45640, 12.36800)
        let station = place("Bahnhof Kitzbühel", "6370 Kitzbühel, Österreich", 47.45330, 12.39130)

        let repository = PlaceRepository(fileURL: nil)
        repository.toggleFavorite(center)
        repository.toggleFavorite(lake)
        repository.addToHistory(lake, date: .now.addingTimeInterval(-86_400))
        repository.addToHistory(station, date: .now.addingTimeInterval(-3_600))
        if has("-WoandersActive") {
            repository.active = ActiveSimulation(place: center, deviceID: DemoDeviceService.device.id)
        }
        let cable = DemoCable(isAttached: !has("-WoandersDisconnected"))
        self.cable = cable
        let model = MapViewModel(devices: DemoDeviceService(), cable: cable, places: repository,
                                 settings: Demo.freshSettings())
        model.select(center)
        if !has("-WoandersNoLocation") { model.macLocation.simulate(Coordinate(latitude: 47.4530, longitude: 12.4080)!) }
        model.query = UserDefaults.standard.string(forKey: "WoandersQuery") ?? ""
        if has("-WoandersTrip") || has("-WoandersDrive") {
            repository.active = ActiveSimulation(place: center, deviceID: DemoDeviceService.device.id)
            model.select(place("Hahnenkammbahn", "6370 Kitzbühel, Österreich", 47.44270, 12.38800))
            model.planTrip()
            model.changeTrip { $0.addStop(lake) }
            if has("-WoandersDrive") {
                Task {
                    while !model.canStartTrip { try? await Task.sleep(for: .milliseconds(200)) }
                    await model.startTrip()
                }
            }
        }
        return model
    }
}

struct DemoDeviceService: DeviceService {
    static let device = Device(id: "demo", name: "Beispiel-iPhone", model: "iPhone 17 Pro", osVersion: "27.2.1",
                               transport: .usb, isPaired: true, isDeveloperModeEnabled: true)

    func devices() async throws -> [Device] { [Self.device] }
    func set(_ coordinate: Coordinate, on deviceID: String) async throws {}
    func clear(on deviceID: String) async throws {}
}

/// A cable that can be plugged from the menu.
final class DemoCable: CableMonitor, @unchecked Sendable {
    private let lock = NSLock()
    private var isAttached: Bool
    private var continuation: AsyncStream<Void>.Continuation?

    init(isAttached: Bool) { self.isAttached = isAttached }

    func isIPhoneAttached() -> Bool { lock.withLock { isAttached } }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in lock.withLock { self.continuation = continuation } }
    }

    func toggle() {
        let continuation = lock.withLock {
            isAttached.toggle()
            return self.continuation
        }
        continuation?.yield()
    }
}
#endif
