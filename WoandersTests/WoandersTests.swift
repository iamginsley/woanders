import Foundation
import Testing
import WoandersCore
@testable import Woanders

private func place(_ name: String, _ latitude: Double, _ longitude: Double) -> Place {
    Place(name: name, detail: "", coordinate: Coordinate(latitude: latitude, longitude: longitude)!)
}

private final class FakeDevices: DeviceService, @unchecked Sendable {
    var error: (any Error)?
    var listError: (any Error)?
    var sent: [Coordinate] = []
    var clears = 0
    func devices() async throws -> [Device] {
        if let listError { throw listError }
        return [DemoDeviceService.device]
    }
    func set(_ coordinate: Coordinate, on deviceID: String) async throws {
        if let error { throw error }
        sent.append(coordinate)
    }
    func clear(on deviceID: String) async throws {
        if let error { throw error }
        clears += 1
    }
}

@MainActor struct PlaceRepositoryTests {
    @Test func historyMovesRepeatedPlacesUpAndStaysShort() {
        let repository = PlaceRepository(fileURL: nil)
        for index in 0..<12 { repository.addToHistory(place("\(index)", Double(index), 0)) }
        #expect(repository.history.count == PlaceRepository.historyLimit)
        repository.addToHistory(place("again", 5, 0))
        #expect(repository.history.count == PlaceRepository.historyLimit)
        #expect(repository.history.first?.place.name == "again")
        #expect(!repository.history.contains { $0.place.name == "5" })
    }

    @Test func favoritesToggleBySpotAndRename() {
        let repository = PlaceRepository(fileURL: nil)
        let home = place("A", 47, 12)
        repository.toggleFavorite(home)
        repository.renameFavorite(home, to: "  ")
        #expect(repository.favorites.first?.name == "A")
        repository.renameFavorite(home, to: "Zuhause")
        #expect(repository.favorites.first?.name == "Zuhause")
        repository.toggleFavorite(place("B", 47, 12))
        #expect(repository.favorites.isEmpty)
    }

    @Test func survivesRestartAndKeepsUnreadableFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "places.json")
        let first = PlaceRepository(fileURL: url)
        first.toggleFavorite(place("A", 47, 12))
        first.active = ActiveSimulation(place: place("B", 48, 13), deviceID: "x")
        let second = PlaceRepository(fileURL: url)
        #expect(second.favorites == first.favorites)
        #expect(second.active == first.active)
        #expect(PlaceRepository(fileURL: url, isNewSession: true).active?.isUnconfirmed == true)

        try Data("broken".utf8).write(to: url)
        #expect(PlaceRepository(fileURL: url).favorites.isEmpty)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path())
        #expect(files.contains { $0.hasSuffix(".backup") })
    }
}

@MainActor struct MapViewModelTests {
    @Test func setAndResetUpdateState() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        let target = place("Ziel", 47, 12)
        model.select(target)
        #expect(!model.canSetLocation)
        await model.refreshDevices()
        await model.setLocation()
        #expect(devices.sent == [target.coordinate])
        #expect(model.isSelectionActive)
        #expect(model.places.history.map(\.place) == [target])
        await model.resetLocation()
        #expect(devices.clears == 1)
        #expect(model.places.active == nil)
    }

    @Test func failuresKeepTheOldState() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        await model.refreshDevices()
        model.select(place("Ziel", 47, 12))
        devices.error = SimulatorError.deviceLocked
        await model.setLocation()
        #expect(model.places.active == nil)
        #expect(model.places.history.isEmpty)
        #expect(model.error?.title == "iPhone ist gesperrt")

        devices.error = nil
        await model.setLocation()
        devices.error = SimulatorError.commandFailed("x")
        await model.resetLocation()
        #expect(model.places.active != nil)
        #expect(model.error?.details == "x")
    }

    @Test func panelAndSwitchFollowTheSimulation() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        await model.refreshDevices()
        #expect(model.panelState == .nothingSelected && model.switchSide == .here)
        model.select(place("A", 47, 12))
        #expect(model.panelState == .selected && model.switchSide == .here)
        await model.setLocation()
        #expect(model.panelState == .active && model.switchSide == .elsewhere)
        model.select(place("B", 48, 13))
        #expect(model.panelState == .otherActive(name: "A") && model.canSetLocation)
        await model.resetLocation()
        #expect(model.panelState == .selected && model.switchSide == .here)
    }

    @Test func pullingTheCableShowsAtOnceAndUnconfirmsTheSimulation() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        await model.refreshDevices()
        model.select(place("Ziel", 47, 12))
        await model.setLocation()
        cable.toggle()
        // devicectl still lists the iPhone as wired, the cable wins.
        await model.refreshDevices()
        #expect(model.deviceStatus == .notConnected(reachableByWiFi: false))
        #expect(!model.canSetLocation && !model.canReset)
        #expect(model.places.active?.isUnconfirmed == true)

        cable.toggle()
        await model.refreshDevices()
        #expect(model.deviceStatus.readyDevice != nil)
        #expect(!model.isSelectionActive)
        #expect(model.panelState == .unconfirmed(name: "Ziel") && model.switchSide == nil)
        await model.setLocation()
        #expect(devices.sent.count == 2)
        #expect(model.places.active?.isUnconfirmed == false)
    }

    @Test func watchingReactsToTheCableWithoutPolling() async throws {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        let watcher = Task { await model.watchDevices() }
        defer { watcher.cancel() }
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.deviceStatus.readyDevice != nil)
        cable.toggle()
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.deviceStatus == .notConnected(reachableByWiFi: false))
    }

    @Test func oneFailedCheckIsForgivenTwoAreNot() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil))
        await model.refreshDevices()
        devices.listError = SimulatorError.timedOut
        await model.refreshDevices()
        #expect(model.deviceStatus.readyDevice != nil)
        await model.refreshDevices()
        #expect(model.deviceStatus == .notResponding)
        devices.listError = SimulatorError.toolMissing
        await model.refreshDevices()
        #expect(model.deviceStatus == .toolUnavailable)
        devices.listError = nil
        await model.refreshDevices()
        #expect(model.deviceStatus.readyDevice != nil)
    }

    @Test func statusCombinesCableAndDevicectl() {
        func device(_ transport: Device.Transport?, paired: Bool = true, developer: Bool = true) -> Device {
            Device(id: "1", name: "", model: "", osVersion: "", transport: transport, isPaired: paired,
                   isDeveloperModeEnabled: developer)
        }
        func status(_ devices: [Device], cable: Bool = true, for seconds: TimeInterval = 0) -> DeviceStatus {
            DeviceStatus(devices: devices, isCableAttached: cable, attachedFor: seconds)
        }
        #expect(status([device(.usb)]) == .ready(device(.usb)))
        #expect(status([device(.usb)], cable: false) == .notConnected(reachableByWiFi: false))
        #expect(status([device(.wifi)], cable: false) == .notConnected(reachableByWiFi: true))
        #expect(status([device(.usb, developer: false)]) == .developerModeOff(device(.usb, developer: false)))
        #expect(status([device(.usb, paired: false)]) == .notTrusted)
        #expect(status([device(.wifi)]) == .connecting)
        #expect(status([], for: 11) == .notResponding)
    }
}

@MainActor @Test func namesPointsAfterTheTownInsteadOfThePostalCode() {
    #expect(PlaceSearchService.pointName("6370", city: "Kitzbühel") == "Kitzbühel")
    #expect(PlaceSearchService.pointName("Hinterstadt 4", city: "Kitzbühel") == "Hinterstadt 4")
    #expect(PlaceSearchService.pointName("6370", city: nil) == "6370")
    #expect(PlaceSearchService.pointName(nil, city: nil) == nil)
}

@Test func arcConnectsBothPlaces() throws {
    let from = try #require(Coordinate(latitude: 47.45, longitude: 12.40))
    let to = try #require(Coordinate(latitude: 47.44, longitude: 12.39))
    let points = Arc.points(from: from, to: to)
    let first = try #require(points.first), last = try #require(points.last)
    #expect(abs(first.latitude - 47.45) < 0.0001 && abs(first.longitude - 12.40) < 0.0001)
    #expect(abs(last.latitude - 47.44) < 0.0001 && abs(last.longitude - 12.39) < 0.0001)
    #expect(Arc.points(from: to, to: to).allSatisfy { $0.latitude.isFinite })
    #expect(Arc.distanceLabel(meters: 345) == "350 m")
    #expect(Arc.distanceLabel(meters: 1_440) == "1,4 km")
    #expect(Arc.distanceLabel(meters: 312_400) == "312 km")
}

@Test func formatsCoordinates() {
    #expect(Coordinate(latitude: 47.4461, longitude: 12.3918)?.formatted == "47,44610° N, 12,39180° O")
    #expect(Coordinate(latitude: -33.8568, longitude: -70.5)?.formatted == "33,85680° S, 70,50000° W")
}
