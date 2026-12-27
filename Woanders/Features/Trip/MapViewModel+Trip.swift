import Accessibility
import Foundation
import MapKit
import SwiftUI
import WoandersCore

extension MapViewModel {
    /// The trip has left planning, so the iPhone moves or rests on the way.
    var isTripUnderway: Bool { trip.map { $0.phase != .planning } ?? false }

    /// Not for the place where the iPhone is, or was before the connection broke.
    var canPlanTrip: Bool {
        guard let selection, trip == nil, !isWorking else { return false }
        return places.active?.place.isSameSpot(as: selection) != true
    }

    var canStartTrip: Bool {
        trip?.phase == .planning && trip?.path != nil && deviceStatus.readyDevice != nil && !isWorking
    }

    var canResumeTrip: Bool { trip?.phase == .paused && deviceStatus.readyDevice != nil && !isWorking }

    // MARK: Planning

    /// Plans from where the iPhone is, simulated or not, to the selected place.
    func planTrip() {
        guard canPlanTrip, let destination = selection else { return }
        error = nil
        let start: Place
        if let active = places.active?.place {
            start = active
        } else if let here = macLocation.coordinate {
            start = Place(name: "Echter Standort", detail: "", coordinate: here)
        } else {
            macLocation.request()
            error = UserMessage(title: "Startpunkt noch unbekannt",
                                advice: "Erlaube den Standort deines Macs oder setz zuerst einen Startort.")
            return
        }
        guard start.coordinate.distance(to: destination.coordinate) > 30 else {
            error = UserMessage(title: "Start und Ziel sind gleich", advice: "Wähl ein Ziel, das weiter weg ist.")
            return
        }
        trip = Trip(from: start, to: destination, routes: routes)
        reloadRoute()
    }

    func cancelPlanning() {
        guard trip?.phase == .planning else { return }
        trip = nil
    }

    /// Changes the plan and computes the route again.
    func changeTrip(_ change: (Trip) -> Void) {
        guard let trip, trip.phase == .planning else { return }
        change(trip)
        reloadRoute()
    }

    private func reloadRoute() {
        guard let trip else { return }
        Task {
            await trip.loadRoute()
            if self.trip === trip, trip.phase == .planning { showTrip() }
        }
    }

    /// The whole route while planning, the iPhone while driving.
    func showTrip() {
        guard let trip else { return }
        if isTripUnderway {
            camera = .region(MKCoordinateRegion(center: trip.position.clLocation,
                                                latitudinalMeters: 1_500, longitudinalMeters: 1_500))
        } else if let path = trip.path {
            let rect = path.coordinates.reduce(MKMapRect.null) {
                $0.union(MKMapRect(origin: MKMapPoint($1.clLocation), size: MKMapSize(width: 1, height: 1)))
            }
            let margin = max(rect.width, rect.height, 2_000) * 0.15
            camera = .rect(rect.insetBy(dx: -margin, dy: -margin))
        }
    }

    // MARK: Driving

    func startTrip() async {
        guard canStartTrip, let trip, let device = deviceStatus.readyDevice else { return }
        notifications.prepare()
        await perform(.set) {
            try await self.devices.set(trip.start.coordinate, on: device.id)
            guard self.trip === trip else { return }
            trip.begin()
            self.lastSent = trip.position
            self.recordPosition()
            self.showTrip()
            self.runClock()
        }
    }

    /// An interruption lets the trip go on by itself, after `retryDelay` seconds at the earliest.
    func pauseTrip(isInterruption: Bool = false, retryDelay: TimeInterval = 0) {
        guard let trip, trip.phase == .driving else { return }
        driveTask?.cancel()
        trip.pause()
        trip.interruption = isInterruption
            ? .init(since: trip.interruption?.since ?? .now, retryDate: .now.addingTimeInterval(retryDelay)) : nil
        recordPosition()
    }

    func resumeTrip(isAutomatic: Bool = false) {
        guard canResumeTrip else { return }
        lastSent = nil
        // On its own, one more failure is enough to pause again, and the error stays until it works.
        failedPositions = isAutomatic ? 2 : 0
        if !isAutomatic {
            error = nil
            trip?.interruption = nil
        }
        trip?.resume()
        runClock()
    }

    /// Ends the trip, the iPhone stays where it is.
    func endTrip() async {
        guard isTripUnderway, let trip else { return }
        pauseTrip()
        self.trip = nil
        guard var place = places.active?.place else { return }
        select(place)
        guard let address = await search.address(at: trip.position), places.active?.place.id == place.id else { return }
        place.name = address.name
        place.detail = address.detail
        places.active?.place = place
        if selection?.id == place.id { select(place) }
    }

    /// One position per second. The Mac must not fall asleep meanwhile.
    private func runClock() {
        driveTask?.cancel()
        guard sendsPositionsByClock else { return }
        driveTask = Task { [weak self] in
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Simulated trip")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let now = clock.now
                // After an interruption the iPhone must not jump ahead.
                let elapsed = min((now - last) / .seconds(1), 3)
                last = now
                await self?.moveTrip(by: elapsed)
                guard self?.trip?.phase == .driving else { return }
            }
        }
    }

    func moveTrip(by seconds: TimeInterval) async {
        guard let trip, trip.phase == .driving else { return }
        guard let device = deviceStatus.readyDevice else { return pauseTrip(isInterruption: true) }
        trip.advance(by: seconds)
        let position = trip.position
        if position != lastSent || places.active?.isUnconfirmed == true {
            do {
                try await devices.set(position, on: device.id)
                if failedPositions > 0, self.trip === trip { error = nil }
                failedPositions = 0
            } catch {
                guard self.trip === trip, trip.phase == .driving else { return }
                failedPositions += 1
                // A single position may get lost, the next one follows in a second.
                if failedPositions >= 3 {
                    pauseTrip(isInterruption: true, retryDelay: 10)
                    places.active?.isUnconfirmed = true
                    self.error = UserMessage(error)
                }
                return
            }
            // Paused, ended or reset while the command was running.
            guard self.trip === trip, trip.phase == .driving else { return }
            lastSent = position
            trip.interruption = nil
            positionsSinceRecord += 1
            if positionsSinceRecord >= 15 || places.active?.isUnconfirmed == true { recordPosition() }
            followTrip()
        }
        if trip.drive?.isFinished == true { arrive(on: device.id) }
    }

    /// Keeps the stored location close to the real one, in case the app quits on the way.
    private func recordPosition() {
        guard let trip, isTripUnderway else { return }
        positionsSinceRecord = 0
        let deviceID = deviceStatus.readyDevice?.id ?? places.active?.deviceID ?? ""
        let place = Place(name: "Unterwegs nach \(trip.destination.name)", detail: "", coordinate: trip.position)
        places.active = ActiveSimulation(place: place, deviceID: deviceID,
                                         isUnconfirmed: deviceStatus.readyDevice == nil)
    }

    private func arrive(on deviceID: String) {
        guard let destination = trip?.destination else { return }
        trip = nil
        places.active = ActiveSimulation(place: destination, deviceID: deviceID)
        places.addToHistory(destination)
        select(destination)
        AccessibilityNotification.Announcement("Angekommen: \(destination.name)").post()
        notifications.post(title: "Angekommen", body: "Dein iPhone ist jetzt in: \(destination.name)")
    }

    /// Moves the map along until people move it themselves.
    private func followTrip() {
        guard let trip, let region = visibleRegion, !camera.positionedByUser else { return }
        let position = trip.position.clLocation
        if abs(position.latitude - region.center.latitude) > region.span.latitudeDelta * 0.2
            || abs(position.longitude - region.center.longitude) > region.span.longitudeDelta * 0.3 {
            camera = .region(MKCoordinateRegion(center: position, span: region.span))
        }
    }
}
