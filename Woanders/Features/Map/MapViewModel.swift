import MapKit
import Observation
import SwiftUI
import WoandersCore

enum SwitchSide: Equatable {
    case here, elsewhere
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
    /// The side of the switch a running command is heading for.
    private(set) var pendingSide: SwitchSide?
    var isWorking: Bool { pendingSide != nil }
    var error: UserMessage?

    @ObservationIgnored private let devices: any DeviceService
    @ObservationIgnored private let cable: any CableMonitor
    @ObservationIgnored private var attachedSince: Date?
    @ObservationIgnored private var failedChecks = 0

    init(devices: any DeviceService, cable: any CableMonitor, places: PlaceRepository) {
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
        selection = place
        query = ""
        error = nil
        camera = .region(Self.region(around: place.coordinate))
    }

    /// Selects a point at once and fills in its address when Apple Maps answers.
    func selectPoint(_ coordinate: Coordinate, movesCamera: Bool = false) async {
        let point = Place(name: "Punkt auf der Karte", detail: "", coordinate: coordinate)
        if movesCamera {
            select(point)
        } else {
            selection = point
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

    /// nil while it is unknown where the iPhone is.
    var switchSide: SwitchSide? {
        guard let active = places.active else { return .here }
        return active.isUnconfirmed ? nil : .elsewhere
    }

    var canSetLocation: Bool {
        selection != nil && deviceStatus.readyDevice != nil && !isWorking && !isSelectionActive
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
        while !Task.isCancelled {
            await refreshDevices()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func refreshDevices() async {
        // A pulled cable shows immediately, without waiting for devicectl.
        if !updateCable(), deviceStatus.readyDevice != nil || deviceStatus == .connecting {
            apply(.notConnected(reachableByWiFi: false))
        }
        do {
            let list = try await devices.devices()
            failedChecks = 0
            // Look again: the cable may have changed while devicectl was running.
            let isAttached = updateCable()
            apply(DeviceStatus(devices: list, isCableAttached: isAttached,
                               attachedFor: attachedSince.map { Date.now.timeIntervalSince($0) } ?? 0))
        } catch SimulatorError.toolMissing {
            apply(.toolUnavailable)
        } catch {
            // One failed check happens, two in a row are a problem.
            failedChecks += 1
            if failedChecks >= 2 { apply(updateCable() ? .notResponding : .notConnected(reachableByWiFi: false)) }
        }
    }

    @discardableResult
    private func updateCable() -> Bool {
        let isAttached = cable.isIPhoneAttached()
        if !isAttached { attachedSince = nil } else if attachedSince == nil { attachedSince = .now }
        return isAttached
    }

    private func apply(_ status: DeviceStatus) {
        guard status != deviceStatus else { return }
        let old = deviceStatus
        deviceStatus = status
        // The new status explains itself, an older error would only confuse.
        if status.readyDevice?.id != old.readyDevice?.id { error = nil }
        if let lost = old.readyDevice, status.readyDevice?.id != lost.id, places.active?.deviceID == lost.id {
            places.active?.isUnconfirmed = true
        }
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
        await perform(.elsewhere) {
            try await self.devices.set(place.coordinate, on: device.id)
            // The address may have arrived in the meantime.
            let current = self.selection?.id == place.id ? self.selection ?? place : place
            // Pulled right after the command: the iPhone may have dropped it again.
            let isUnconfirmed = self.deviceStatus.readyDevice?.id != device.id
            self.places.active = ActiveSimulation(place: current, deviceID: device.id, isUnconfirmed: isUnconfirmed)
            self.places.addToHistory(current)
        }
    }

    func resetLocation() async {
        guard canReset, let device = deviceStatus.readyDevice else { return }
        await perform(.here) {
            try await self.devices.clear(on: device.id)
            // Another iPhone keeps its simulation.
            if self.places.active?.deviceID == device.id { self.places.active = nil }
        }
    }

    private func perform(_ side: SwitchSide, _ action: () async throws -> Void) async {
        pendingSide = side
        error = nil
        defer { pendingSide = nil }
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
