import MapKit
import Observation
import SwiftUI
import WoandersCore

enum LocationCommand: Equatable {
    case set, reset
}

/// What the control panel has to say about the selected place.
enum PanelState: Equatable {
    case nothingSelected
    /// Selected, the iPhone shows its actual location.
    case selected
    case active
    /// The iPhone simulates another place than the selected one.
    case otherActive(name: String)
    /// Set before the connection broke, nobody knows whether it still holds.
    case unconfirmed(name: String)
}

@MainActor @Observable
final class MapViewModel {
    static let startRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 47.4464, longitude: 12.3918),
        latitudinalMeters: 4_000, longitudinalMeters: 4_000)

    let places: PlaceRepository
    let search = PlaceSearchService()
    let macLocation = MacLocationService()

    var camera: MapCameraPosition
    var visibleRegion: MKCoordinateRegion?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            search.update(query: coordinateFromQuery == nil ? trimmedQuery : "", near: visibleRegion)
        }
    }
    var isSearchFocused = false

    private(set) var selection: Place?
    private(set) var deviceStatus = DeviceStatus.searching
    private(set) var connectionMode: ConnectionMode
    private(set) var availableDevices: [Device] = []
    /// The command running right now, its button shows the progress.
    private(set) var pendingCommand: LocationCommand?
    var isWorking: Bool { pendingCommand != nil }
    var error: UserMessage?

    /// The iPhone was just reset and nothing happened since.
    private(set) var wasJustReset = false

    /// Planned or running trip.
    var trip: Trip?
    @ObservationIgnored var driveTask: Task<Void, Never>?
    @ObservationIgnored var lastSent: Coordinate?
    @ObservationIgnored var failedPositions = 0
    @ObservationIgnored var positionsSinceRecord = 0
    /// When the location resets on its own. Survives a restart of the app.
    var resetDate: Date? { didSet { settings.set(resetDate, forKey: Self.resetKey) } }
    @ObservationIgnored var nextResetAttempt: Date?
    @ObservationIgnored var hasReportedDelay = false
    @ObservationIgnored var sleepPrevention: (any NSObjectProtocol)?
    /// Set when the connection breaks during a simulation, until it is back or reported.
    @ObservationIgnored var lostSince: Date?
    @ObservationIgnored let notifications: any NotificationService
    @ObservationIgnored private var lastLocationRequest = Date.distantPast

    /// How long the iPhone gets to take over the real place before the simulation ends.
    @ObservationIgnored var settleTime = Duration.seconds(2)
    /// Tests move trips themselves.
    @ObservationIgnored var sendsPositionsByClock = true

    @ObservationIgnored let devices: any DeviceService
    @ObservationIgnored let routes: any RouteService
    @ObservationIgnored private let cable: any CableMonitor
    @ObservationIgnored private var attachedSince: Date?
    @ObservationIgnored private var waitingSince: Date? = .now
    @ObservationIgnored private var failedChecks = 0
    @ObservationIgnored private var missedChecks = 0
    @ObservationIgnored private var preferredDeviceID: String?
    @ObservationIgnored private let settings: UserDefaults
    private static let modeKey = "connectionMode", deviceKey = "preferredDevice", resetKey = "resetDate"

    init(devices: any DeviceService, cable: any CableMonitor, places: PlaceRepository,
         routes: any RouteService = AppleRouteService(), settings: UserDefaults = .standard,
         notifications: any NotificationService = SilentNotificationService()) {
        self.notifications = notifications
        resetDate = settings.object(forKey: Self.resetKey) as? Date
        self.routes = routes
        self.settings = settings
        connectionMode = settings.string(forKey: Self.modeKey).flatMap(ConnectionMode.init) ?? .usb
        preferredDeviceID = settings.string(forKey: Self.deviceKey)
        self.devices = devices
        self.cable = cable
        self.places = places
        selection = places.active?.place
        if let start = places.active?.place ?? places.history.first?.place {
            camera = .region(Self.region(around: start.coordinate))
        } else {
            camera = .region(Self.startRegion)
        }
    }

    // MARK: Search

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Pasted coordinates work in the search field too.
    var coordinateFromQuery: Coordinate? { Coordinate(parsing: query) }

    func choose(_ suggestion: SearchSuggestion) async {
        do {
            guard let place = try await search.place(for: suggestion) else {
                error = UserMessage(title: "Kein genauer Punkt für „\(suggestion.title)“", advice: "Wähl ein anderes Ergebnis.")
                return
            }
            select(place)
        } catch {
            self.error = UserMessage(title: "Ort konnte nicht geladen werden", advice: "Prüf deine Internetverbindung.")
        }
    }

    func submitSearch() async {
        if let coordinate = coordinateFromQuery {
            await selectPoint(coordinate, movesCamera: true)
        } else if let first = search.suggestions.first {
            await choose(first)
        }
    }

    // MARK: Selection

    func select(_ place: Place) {
        if trip != nil { return addToTrip(place) }
        wasJustReset = false
        selection = place
        query = ""
        error = nil
        camera = .region(Self.region(around: place.coordinate))
    }

    /// While a trip is planned, every chosen place becomes a stop on the way.
    private func addToTrip(_ place: Place) {
        query = ""
        // A place from the history may be chosen twice, stops need their own identity.
        changeTrip { $0.addStop(Place(id: trip?.stops.contains { $0.id == place.id } == true ? UUID() : place.id,
                                      name: place.name, detail: place.detail, coordinate: place.coordinate)) }
    }

    /// Selects a point at once and fills in its address when Apple Maps answers.
    func selectPoint(_ coordinate: Coordinate, movesCamera: Bool = false) async {
        let point = Place(name: "Punkt auf der Karte", detail: "", coordinate: coordinate)
        if let trip {
            guard trip.phase == .planning else { return }
            addToTrip(point)
            if let address = await search.address(at: coordinate) {
                trip.updateStop(point.id, name: address.name, detail: address.detail)
            }
            return
        }
        if movesCamera {
            select(point)
        } else {
            selection = point
            wasJustReset = false
            query = ""
            error = nil
        }
        guard let address = await search.address(at: coordinate), selection?.id == point.id else { return }
        selection?.name = address.name
        selection?.detail = address.detail
    }

    /// The place the arc on the map leads to.
    var arcTarget: Place? { selection ?? places.active?.place }

    func showActualLocation() {
        error = nil
        macLocation.request()
        frameActualLocation()
    }

    /// Shows the actual location, together with the selected place if there is one.
    func frameActualLocation() {
        if macLocation.problem != nil {
            error = macLocation.problem
        } else if let here = macLocation.coordinate {
            camera = arcTarget.map { .rect(Arc.rect(from: here, to: $0.coordinate)) }
                ?? .region(Self.region(around: here))
        }
    }

    // MARK: Device

    /// The selected place is simulated, and nothing has interrupted that since.
    var isSelectionActive: Bool {
        guard let selection, let active = places.active, !active.isUnconfirmed else { return false }
        return active.place.isSameSpot(as: selection)
    }

    var panelState: PanelState {
        guard let active = places.active else { return selection == nil ? .nothingSelected : .selected }
        if active.isUnconfirmed { return .unconfirmed(name: active.place.name) }
        return isSelectionActive ? .active : .otherActive(name: active.place.name)
    }

    var canSetLocation: Bool {
        selection != nil && trip == nil && deviceStatus.readyDevice != nil && !isWorking && !isSelectionActive
    }

    var canReset: Bool { deviceStatus.readyDevice != nil && !isWorking }

    /// Reacts to the cable at once and checks every two seconds on top.
    func watchDevices() async {
        async let cableChanges: Void = followCable()
        async let polling: Void = poll()
        _ = await (cableChanges, polling)
    }

    private func followCable() async {
        for await _ in cable.changes() { await refreshDevices() }
    }

    private func poll() async {
        macLocation.resume()
        while !Task.isCancelled {
            await refreshDevices()
            await runAutomation()
            // A MacBook moves too, and a reset needs the current place.
            if places.active != nil, Date.now.timeIntervalSince(lastLocationRequest) > 300 {
                lastLocationRequest = .now
                macLocation.resume()
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func refreshDevices() async {
        // A pulled cable shows immediately, without waiting for devicectl.
        if !updateCable() {
            if connectionMode == .usb, deviceStatus.readyDevice != nil || deviceStatus == .connecting {
                apply(.notConnected(reachableByWiFi: false))
            } else if deviceStatus.readyDevice?.transport == .usb {
                apply(.connecting)
            }
        }
        let mode = connectionMode
        do {
            let list = try await devices.devices()
            // Changed while devicectl was running: the next check decides.
            guard mode == connectionMode else { return }
            failedChecks = 0
            let isAttached = updateCable()
            availableDevices = DeviceStatus.candidates(list, mode: mode, isCableAttached: isAttached)
                .filter { $0.isPaired && $0.isDeveloperModeEnabled }
            let since = mode == .usb ? attachedSince : waitingSince
            let status = DeviceStatus(devices: list, mode: mode, isCableAttached: isAttached,
                                      waitedFor: since.map { Date.now.timeIntervalSince($0) } ?? 0,
                                      preferredID: preferredDeviceID)
            // Wi-Fi drops out for a moment now and then, a single miss is no disconnect.
            if deviceStatus.readyDevice?.transport == .wifi, status.readyDevice == nil {
                missedChecks += 1
                if missedChecks < 2 { return }
            }
            missedChecks = 0
            apply(status)
        } catch SimulatorError.toolMissing {
            apply(.toolUnavailable)
        } catch {
            // One failed check happens, two in a row are a problem.
            failedChecks += 1
            if failedChecks >= 2 {
                apply(mode == .wifi || updateCable() ? .notResponding : .notConnected(reachableByWiFi: false))
            }
        }
    }

    @discardableResult
    private func updateCable() -> Bool {
        let isAttached = cable.isIPhoneAttached()
        if !isAttached { attachedSince = nil } else if attachedSince == nil { attachedSince = .now }
        return isAttached
    }

    func use(_ mode: ConnectionMode) async {
        guard mode != connectionMode else { return }
        connectionMode = mode
        settings.set(mode.rawValue, forKey: Self.modeKey)
        waitingSince = .now
        missedChecks = 0
        await refreshDevices()
    }

    /// Several iPhones can be in the same Wi-Fi, so the choice is remembered.
    func use(_ device: Device) async {
        preferredDeviceID = device.id
        settings.set(device.id, forKey: Self.deviceKey)
        await refreshDevices()
    }

    private func apply(_ status: DeviceStatus) {
        guard status != deviceStatus else { return }
        let old = deviceStatus
        deviceStatus = status
        if status.readyDevice != nil {
            waitingSince = nil
        } else if waitingSince == nil {
            waitingSince = .now
        }
        // The new status explains itself, an older error would only confuse.
        if status.readyDevice?.id != old.readyDevice?.id { error = nil }
        // Moving between cable and Wi-Fi is an interruption too.
        if let lost = old.readyDevice, places.active?.deviceID == lost.id,
           status.readyDevice?.id != lost.id || status.readyDevice?.transport != lost.transport {
            places.active?.isUnconfirmed = true
        }
        if let lost = old.readyDevice, status.readyDevice?.id != lost.id {
            if places.active?.deviceID == lost.id { lostSince = .now }
            pauseTrip(isInterruption: true)
        }
        if status.readyDevice != nil { lostSince = nil }
        if status.readyDevice?.id != old.readyDevice?.id, old != .searching || status.isProblem {
            AccessibilityNotification.Announcement(status.message.title).post()
        }
    }

    func setLocation() async {
        guard canSetLocation, let place = selection else { return }
        await simulate(place)
    }

    private func simulate(_ place: Place) async {
        guard !isWorking, let device = deviceStatus.readyDevice else { return }
        await perform(.set) {
            try await self.devices.set(place.coordinate, on: device.id)
            // The address may have arrived in the meantime.
            let current = self.selection?.id == place.id ? self.selection ?? place : place
            // Pulled right after the command: the iPhone may have dropped it again.
            let now = self.deviceStatus.readyDevice
            let isUnconfirmed = now?.id != device.id || now?.transport != device.transport
            self.places.active = ActiveSimulation(place: current, deviceID: device.id, isUnconfirmed: isUnconfirmed)
            self.places.addToHistory(current)
        }
    }

    func resetLocation() async {
        guard canReset, let device = deviceStatus.readyDevice else { return }
        // No position may follow after the reset.
        pauseTrip()
        await perform(.reset) {
            // iOS may keep reporting the last simulated place until its next own fix. So the last
            // place it gets is the real one: the Mac is close to an iPhone on its cable or Wi-Fi.
            if let here = self.macLocation.coordinate {
                try await self.devices.set(here, on: device.id)
                self.places.active?.isUnconfirmed = true
                try? await Task.sleep(for: self.settleTime)
            }
            try await self.devices.clear(on: device.id)
            self.trip = nil
            // Another iPhone keeps its simulation.
            if self.places.active?.deviceID == device.id {
                self.places.active = nil
                self.scheduleReset(at: nil)
            }
            self.wasJustReset = true
            AccessibilityNotification.Announcement("Zurückgesetzt, dein iPhone nutzt den echten Standort").post()
        }
    }

    func perform(_ command: LocationCommand, _ action: () async throws -> Void) async {
        pendingCommand = command
        wasJustReset = false
        error = nil
        defer { pendingCommand = nil }
        do {
            try await action()
        } catch {
            await refreshDevices()
            // If the connection is gone, its status already says so.
            if deviceStatus.readyDevice != nil { self.error = UserMessage(error) }
        }
    }

    private static func region(around coordinate: Coordinate) -> MKCoordinateRegion {
        MKCoordinateRegion(center: coordinate.clLocation, latitudinalMeters: 2_000, longitudinalMeters: 2_000)
    }
}
