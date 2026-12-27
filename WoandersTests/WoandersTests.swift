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
    var list = [DemoDeviceService.device]
    var sent: [Coordinate] = []
    var clears = 0
    func devices() async throws -> [Device] {
        if let listError { throw listError }
        return list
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
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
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
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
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
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
        await model.refreshDevices()
        #expect(model.panelState == .nothingSelected)
        model.select(place("A", 47, 12))
        #expect(model.panelState == .selected)
        await model.setLocation()
        #expect(model.panelState == .active)
        model.select(place("B", 48, 13))
        #expect(model.panelState == .otherActive(name: "A") && model.canSetLocation)
        await model.resetLocation()
        #expect(model.panelState == .selected)
    }

    @Test func resetAlwaysReachesTheIPhoneAndConfirms() async {
        let devices = FakeDevices()
        let model = MapViewModel(devices: devices, cable: DemoCable(isAttached: true),
                                 places: PlaceRepository(fileURL: nil), settings: Demo.freshSettings())
        await model.refreshDevices()
        // The app knows of no simulation, another tool may have started one.
        await model.resetLocation()
        #expect(devices.clears == 1 && model.wasJustReset)
        model.select(place("A", 47, 12))
        #expect(!model.wasJustReset)
        devices.error = SimulatorError.deviceLocked
        await model.resetLocation()
        #expect(!model.wasJustReset && model.error != nil)
    }

    @Test func resetLeavesTheRealPlaceBehind() async {
        let devices = FakeDevices()
        let model = MapViewModel(devices: devices, cable: DemoCable(isAttached: true),
                                 places: PlaceRepository(fileURL: nil), settings: Demo.freshSettings())
        model.settleTime = .zero
        let here = Coordinate(latitude: 47.5, longitude: 12.4)!
        model.macLocation.simulate(here)
        await model.refreshDevices()
        model.select(place("A", 47, 12))
        await model.setLocation()
        await model.resetLocation()
        #expect(devices.sent.last == here && devices.clears == 1 && model.places.active == nil)
    }

    @Test func pullingTheCableShowsAtOnceAndUnconfirmsTheSimulation() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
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
        #expect(model.panelState == .unconfirmed(name: "Ziel"))
        await model.setLocation()
        #expect(devices.sent.count == 2)
        #expect(model.places.active?.isUnconfirmed == false)
    }

    @Test func watchingReactsToTheCableWithoutPolling() async throws {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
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
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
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
        func status(_ devices: [Device], _ mode: ConnectionMode = .usb, cable: Bool = true,
                    for seconds: TimeInterval = 0) -> DeviceStatus {
            DeviceStatus(devices: devices, mode: mode, isCableAttached: cable, waitedFor: seconds)
        }
        #expect(status([device(.usb)]) == .ready(device(.usb)))
        #expect(status([device(.usb)], cable: false) == .notConnected(reachableByWiFi: false))
        #expect(status([device(.wifi)], cable: false) == .notConnected(reachableByWiFi: true))
        #expect(status([device(.usb, developer: false)]) == .developerModeOff(device(.usb, developer: false)))
        #expect(status([device(.usb, paired: false)]) == .notTrusted)
        #expect(status([device(.wifi)]) == .connecting)
        #expect(status([], for: 11) == .notResponding)
        #expect(status([device(.wifi)], .wifi, cable: false) == .ready(device(.wifi)))
        #expect(status([device(.usb)], .wifi) == .ready(device(.usb)))
        // Right after pulling the cable devicectl may still say "wired".
        #expect(status([device(.usb)], .wifi, cable: false) == .connecting)
        #expect(status([device(nil)], .wifi, cable: false, for: 11) == .notInWiFi)
    }

    private func device(_ id: String, _ transport: Device.Transport) -> Device {
        Device(id: id, name: id, model: "", osVersion: "", transport: transport, isPaired: true,
               isDeveloperModeEnabled: true)
    }

    @Test func wifiModeSurvivesPullingTheCableButUnconfirms() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: true)
        devices.list = [device("a", .usb)]
        let settings = Demo.freshSettings()
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil), settings: settings)
        await model.use(.wifi)
        model.select(place("Ziel", 47, 12))
        await model.setLocation()
        cable.toggle()
        await model.refreshDevices()
        #expect(model.deviceStatus == .connecting)
        devices.list = [device("a", .wifi)]
        await model.refreshDevices()
        #expect(model.deviceStatus.readyDevice?.transport == .wifi)
        #expect(model.places.active?.isUnconfirmed == true)
        await model.setLocation()

        // One miss is forgiven, the second is not.
        devices.list = []
        await model.refreshDevices()
        #expect(model.panelState == .active)
        await model.refreshDevices()
        #expect(model.deviceStatus.readyDevice == nil)
        #expect(MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                             settings: settings).connectionMode == .wifi)
    }

    @Test func chosenIPhoneStaysChosen() async {
        let devices = FakeDevices(), cable = DemoCable(isAttached: false)
        devices.list = [device("a", .wifi), device("b", .wifi)]
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 settings: Demo.freshSettings())
        await model.use(.wifi)
        #expect(model.deviceStatus.readyDevice?.id == "a" && model.availableDevices.count == 2)
        await model.use(device("b", .wifi))
        #expect(model.deviceStatus.readyDevice?.id == "b")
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

/// Straight ways at 10 m/s.
private final class FakeRoutes: RouteService, @unchecked Sendable {
    var isBlocked = false
    var requests = 0
    func leg(from start: Coordinate, to end: Coordinate, by transport: Transport) async throws -> RouteLeg? {
        requests += 1
        return isBlocked ? nil : RouteLeg(coordinates: [start, end], expectedTime: start.distance(to: end) / 10)
    }
}

@MainActor struct TripTests {
    private let devices = FakeDevices(), cable = DemoCable(isAttached: true), routes = FakeRoutes()

    /// The iPhone is at A, B lies about 1112 m to the north.
    private func plannedModel() async throws -> (MapViewModel, Trip) {
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil), routes: routes,
                                 settings: Demo.freshSettings())
        model.sendsPositionsByClock = false
        await model.refreshDevices()
        model.select(place("A", 47, 12))
        await model.setLocation()
        model.select(place("B", 47.01, 12))
        model.planTrip()
        let trip = try #require(model.trip)
        await trip.loadRoute()
        return (model, trip)
    }

    @Test func drivesThroughStopsToTheDestination() async throws {
        let (model, trip) = try await plannedModel()
        #expect(trip.speed == 40)
        // A chosen place becomes a stop, the destination stays.
        model.select(place("Halt", 47.005, 12))
        await trip.loadRoute()
        #expect(trip.stops.count == 1 && model.selection?.name == "B")
        await model.startTrip()
        #expect(model.isTripUnderway && !model.canSetLocation)
        await model.moveTrip(by: 60)
        #expect(trip.currentStop?.place.name == "Halt")
        #expect(abs((devices.sent.last?.latitude ?? 0) - 47.005) < 0.00001)
        // Standing still sends nothing.
        let sent = devices.sent.count
        await model.moveTrip(by: 1)
        #expect(devices.sent.count == sent)
        trip.skipWaiting()
        await model.moveTrip(by: 600)
        #expect(model.trip == nil && model.panelState == .active && model.places.active?.place.name == "B")
        #expect(devices.sent.last?.latitude == 47.01)
    }

    @Test func pauseSpeedAndEnd() async throws {
        let (model, trip) = try await plannedModel()
        await model.startTrip()
        await model.moveTrip(by: 10)
        model.pauseTrip()
        let position = trip.position
        await model.moveTrip(by: 10)
        #expect(trip.position == position && model.places.active?.place.coordinate == position)
        trip.changeSpeed(by: 2)
        #expect(trip.speed == 60 && trip.drive?.speed == 60 / 3.6)
        model.resumeTrip()
        await model.moveTrip(by: 1)
        #expect(trip.position != position)
        let last = trip.position
        await model.endTrip()
        #expect(model.trip == nil && model.places.active?.place.coordinate == last)
    }

    @Test func resetEndsTheTrip() async throws {
        let (model, _) = try await plannedModel()
        await model.startTrip()
        await model.resetLocation()
        await model.moveTrip(by: 5)
        #expect(model.trip == nil && model.places.active == nil && devices.clears == 1)
    }

    @Test func lostConnectionPausesAndCanGoOn() async throws {
        let (model, trip) = try await plannedModel()
        await model.startTrip()
        await model.moveTrip(by: 5)
        cable.toggle()
        await model.refreshDevices()
        #expect(trip.phase == .paused && model.places.active?.isUnconfirmed == true && !model.canResumeTrip)
        cable.toggle()
        await model.refreshDevices()
        model.resumeTrip()
        await model.moveTrip(by: 1)
        #expect(trip.phase == .driving && model.places.active?.isUnconfirmed == false)
        // A single lost position is fine, three in a row are not.
        devices.error = SimulatorError.timedOut
        await model.moveTrip(by: 1)
        #expect(trip.phase == .driving)
        await model.moveTrip(by: 1)
        await model.moveTrip(by: 1)
        #expect(trip.phase == .paused && model.error != nil)
    }

    @Test func reportsMissingRoutesAndReusesKnownOnes() async throws {
        let (model, trip) = try await plannedModel()
        let requests = routes.requests
        await trip.loadRoute()
        #expect(routes.requests == requests)
        routes.isBlocked = true
        trip.setTransport(.walking)
        await trip.loadRoute()
        guard case .failed = trip.route else { Issue.record("expected a failure"); return }
        #expect(!model.canStartTrip)
    }

    @Test func needsAStartAndADifferentDestination() async {
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil), routes: routes,
                                 settings: Demo.freshSettings())
        model.macLocation.simulate(Coordinate(latitude: 47, longitude: 12)!)
        model.select(place("gleich", 47, 12))
        model.planTrip()
        #expect(model.trip == nil && model.error != nil)
        model.select(place("weiter", 47.1, 12))
        model.planTrip()
        #expect(model.trip?.start.name == "Echter Standort")
    }
}

@MainActor private final class FakeNotifications: NotificationService {
    var titles: [String] = []
    func prepare() {}
    func post(title: String, body: String) { titles.append(title) }
}

@MainActor struct AutomationTests {
    private let devices = FakeDevices(), cable = DemoCable(isAttached: true), notifications = FakeNotifications()
    private let settings = Demo.freshSettings()

    /// The iPhone is at A.
    private func activeModel() async -> MapViewModel {
        let model = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil),
                                 routes: FakeRoutes(), settings: settings, notifications: notifications)
        model.sendsPositionsByClock = false
        await model.refreshDevices()
        model.select(place("A", 47, 12))
        await model.setLocation()
        return model
    }

    private func drive(_ model: MapViewModel) async throws -> Trip {
        model.select(place("B", 47.01, 12))
        model.planTrip()
        let trip = try #require(model.trip)
        await trip.loadRoute()
        await model.startTrip()
        return trip
    }

    @Test func resetsOnTimeOnce() async {
        let model = await activeModel()
        model.scheduleReset(at: .now.addingTimeInterval(600))
        await model.runAutomation()
        #expect(devices.clears == 0)
        await model.runAutomation(now: .now.addingTimeInterval(601))
        #expect(devices.clears == 1 && model.places.active == nil && model.resetDate == nil)
        #expect(notifications.titles == ["Zurückgesetzt"])
        model.scheduleReset(at: .now)
        #expect(model.resetDate == nil)
    }

    @Test func missedResetIsCaughtUpWhenTheIPhoneIsBack() async {
        let model = await activeModel()
        model.scheduleReset(at: .now)
        cable.toggle()
        await model.refreshDevices()
        await model.runAutomation(now: .now.addingTimeInterval(1))
        await model.runAutomation(now: .now.addingTimeInterval(2))
        #expect(notifications.titles == ["Zurücksetzen noch nicht möglich"] && devices.clears == 0)
        cable.toggle()
        await model.refreshDevices()
        // A failure is retried after a minute, not every two seconds.
        devices.error = SimulatorError.deviceLocked
        await model.runAutomation(now: .now.addingTimeInterval(3))
        devices.error = nil
        await model.runAutomation(now: .now.addingTimeInterval(5))
        #expect(devices.clears == 0)
        await model.runAutomation(now: .now.addingTimeInterval(70))
        #expect(devices.clears == 1 && model.resetDate == nil)
    }

    @Test func resetDateSurvivesARestart() async {
        let model = await activeModel()
        let date = Date.now.addingTimeInterval(600)
        model.scheduleReset(at: date)
        let next = MapViewModel(devices: devices, cable: cable, places: PlaceRepository(fileURL: nil), settings: settings)
        #expect(abs((next.resetDate ?? .distantPast).timeIntervalSince(date)) < 1)
        model.scheduleReset(at: nil)
    }

    @Test func pickedTimeIsAlwaysInTheFuture() throws {
        let calendar = Calendar.current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 22, minute: 30)))
        let later = try #require(calendar.date(from: DateComponents(year: 2020, month: 1, day: 1, hour: 23, minute: 0)))
        let earlier = try #require(calendar.date(from: DateComponents(year: 2020, month: 1, day: 1, hour: 8, minute: 0)))
        #expect(MapViewModel.nextDate(matching: later, after: now) == now.addingTimeInterval(1_800))
        #expect(MapViewModel.nextDate(matching: earlier, after: now) == now.addingTimeInterval(9.5 * 3_600))
    }

    @Test func tripGoesOnAfterAShortInterruption() async throws {
        let model = await activeModel()
        let trip = try await drive(model)
        cable.toggle()
        await model.refreshDevices()
        await model.runAutomation()
        #expect(trip.phase == .paused && notifications.titles.isEmpty)
        await model.runAutomation(now: .now.addingTimeInterval(21))
        await model.runAutomation(now: .now.addingTimeInterval(23))
        #expect(notifications.titles == ["Fahrt angehalten"])
        cable.toggle()
        await model.refreshDevices()
        await model.runAutomation()
        #expect(trip.phase == .driving)
        await model.moveTrip(by: 1)
        #expect(trip.interruption == nil && model.places.active?.isUnconfirmed == false)
        await model.moveTrip(by: 1_000)
        #expect(notifications.titles.last == "Angekommen")
    }

    @Test func manualPauseAndLongInterruptionStayPaused() async throws {
        let model = await activeModel()
        let trip = try await drive(model)
        model.pauseTrip()
        await model.runAutomation(now: .now.addingTimeInterval(60))
        #expect(trip.phase == .paused)
        model.resumeTrip()
        cable.toggle()
        await model.refreshDevices()
        await model.runAutomation(now: .now.addingTimeInterval(601))
        cable.toggle()
        await model.refreshDevices()
        await model.runAutomation(now: .now.addingTimeInterval(602))
        #expect(trip.phase == .paused && trip.interruption == nil)
    }

    @Test func failedPositionsAreRetriedAfterAWhile() async throws {
        let model = await activeModel()
        let trip = try await drive(model)
        devices.error = SimulatorError.deviceLocked
        for _ in 0..<3 { await model.moveTrip(by: 1) }
        await model.runAutomation()
        #expect(trip.phase == .paused && model.error != nil)
        await model.runAutomation(now: .now.addingTimeInterval(11))
        #expect(trip.phase == .driving && model.error != nil)
        await model.moveTrip(by: 1)
        #expect(trip.phase == .paused)
        devices.error = nil
        await model.runAutomation(now: .now.addingTimeInterval(25))
        await model.moveTrip(by: 1)
        #expect(trip.phase == .driving && model.error == nil && trip.interruption == nil)
    }

    @Test func menuSetsPlacesButNotDuringATrip() async throws {
        let model = await activeModel()
        await model.setFromMenu(place("C", 48, 13))
        #expect(model.places.active?.place.name == "C" && model.simulationSummary == "iPhone ist in: C")
        _ = try await drive(model)
        await model.setFromMenu(place("D", 49, 13))
        #expect(model.isTripUnderway && model.simulationSummary == "Unterwegs nach B")
        await model.resetFromMenu()
        #expect(model.simulationSummary == "Echter Standort")
        devices.error = SimulatorError.timedOut
        await model.setFromMenu(place("E", 50, 13))
        #expect(notifications.titles.count == 1)
    }
}

@Test func formatsDurations() {
    #expect(TimeInterval(40).durationLabel == "40 Sek." && TimeInterval(59.8).durationLabel == "1 Min.")
    #expect(TimeInterval(3_600).durationLabel == "1 Std." && TimeInterval(3_900).durationLabel == "1 Std. 5 Min.")
}
