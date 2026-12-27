import Foundation
import Observation
import WoandersCore

struct TripStop: Identifiable, Equatable {
    var place: Place
    /// Seconds to stay.
    var pause: TimeInterval = 300
    var id: UUID { place.id }
}

/// One planned or running trip. Holds the state, `MapViewModel` sends the positions to the iPhone.
@MainActor @Observable
final class Trip {
    enum Phase { case planning, driving, paused }

    enum Route: Equatable {
        case loading
        case ready(path: RoutePath, stopDistances: [Double], expectedTime: TimeInterval)
        case failed(UserMessage)
    }

    let start: Place
    let destination: Place
    private(set) var stops: [TripStop] = []
    private(set) var transport = Transport.car
    /// km/h
    private(set) var speed = 50.0
    private(set) var route = Route.loading
    private(set) var phase = Phase.planning
    private(set) var drive: Drive?

    /// The trip paused because the iPhone was out of reach. Stays until a position arrives again.
    struct Interruption: Equatable {
        let since: Date
        var retryDate: Date
    }

    var interruption: Interruption?

    @ObservationIgnored private let routes: any RouteService
    @ObservationIgnored private var knownLegs: [LegKey: RouteLeg] = [:]
    @ObservationIgnored private var hasOwnSpeed = false

    private struct LegKey: Hashable {
        let start, end: Coordinate
        let transport: Transport
    }

    init(from start: Place, to destination: Place, routes: any RouteService) {
        self.start = start
        self.destination = destination
        self.routes = routes
    }

    // MARK: Planning

    func addStop(_ place: Place) {
        guard phase == .planning else { return }
        stops.append(TripStop(place: place))
    }

    /// The address of a clicked point arrives later.
    func updateStop(_ id: UUID, name: String, detail: String) {
        guard let index = stops.firstIndex(where: { $0.id == id }) else { return }
        stops[index].place.name = name
        stops[index].place.detail = detail
    }

    func setPause(_ pause: TimeInterval, for stop: TripStop) {
        guard phase == .planning, let index = stops.firstIndex(where: { $0.id == stop.id }) else { return }
        stops[index].pause = pause
    }

    func removeStop(_ stop: TripStop) {
        guard phase == .planning else { return }
        stops.removeAll { $0.id == stop.id }
    }

    /// Swaps a stop with the one before it.
    func moveStopForward(_ stop: TripStop) {
        guard phase == .planning, let index = stops.firstIndex(where: { $0.id == stop.id }), index > 0 else { return }
        stops.swapAt(index, index - 1)
    }

    func setTransport(_ transport: Transport) {
        guard phase == .planning, transport != self.transport else { return }
        self.transport = transport
        hasOwnSpeed = false
    }

    /// Works while driving too.
    func changeSpeed(by steps: Double) {
        speed = transport.speed(near: speed + steps * transport.speedStep)
        hasOwnSpeed = true
        drive?.speed = speed / 3.6
    }

    var canGoFaster: Bool { speed < transport.speeds.upperBound }
    var canGoSlower: Bool { speed > transport.speeds.lowerBound }

    /// Computes the way through all stops. A newer call wins over an older one.
    func loadRoute() async {
        let places = [start.coordinate] + stops.map(\.place.coordinate) + [destination.coordinate]
        let transport = transport
        func isCurrent() -> Bool {
            transport == self.transport
                && places == [start.coordinate] + stops.map(\.place.coordinate) + [destination.coordinate]
        }
        route = .loading
        var coordinates: [Coordinate] = [], ends: [Double] = [], time = 0.0
        do {
            for (from, to) in zip(places, places.dropFirst()) {
                let leg = try await leg(from: from, to: to, by: transport)
                guard isCurrent() else { return }
                guard let leg else {
                    route = .failed(UserMessage(title: "Keine Strecke gefunden",
                                                advice: "Wähl einen anderen Ort oder ein anderes Verkehrsmittel."))
                    return
                }
                coordinates += leg.coordinates
                time += leg.expectedTime
                ends.append(RoutePath(coordinates)?.length ?? 0)
            }
        } catch {
            guard isCurrent() else { return }
            route = .failed(UserMessage(title: "Strecke konnte nicht geladen werden",
                                        advice: "Prüf deine Internetverbindung.", details: error.localizedDescription))
            return
        }
        guard let path = RoutePath(coordinates) else { return }
        if !hasOwnSpeed, time > 0 { speed = transport.speed(near: path.length / time * 3.6) }
        route = .ready(path: path, stopDistances: ends.dropLast(), expectedTime: time)
    }

    private func leg(from: Coordinate, to: Coordinate, by transport: Transport) async throws -> RouteLeg? {
        // Apple Maps has no route for a few steps.
        if from.distance(to: to) < 20 {
            return RouteLeg(coordinates: [from, to], expectedTime: from.distance(to: to) / 1.4)
        }
        let key = LegKey(start: from, end: to, transport: transport)
        if let known = knownLegs[key] { return known }
        let leg = try await routes.leg(from: from, to: to, by: transport)
        knownLegs[key] = leg
        return leg
    }

    var path: RoutePath? {
        if case .ready(let path, _, _) = route { path } else { nil }
    }

    /// Seconds until the arrival, planned or remaining.
    var remainingTime: TimeInterval? {
        if let drive { return drive.remainingTime }
        return path.map { $0.length / (speed / 3.6) + stops.reduce(0) { $0 + $1.pause } }
    }

    // MARK: Driving

    var position: Coordinate { drive?.position ?? start.coordinate }

    /// The stop where the trip waits right now.
    var currentStop: TripStop? {
        guard let drive, drive.waiting > 0, stops.indices.contains(drive.reachedStops - 1) else { return nil }
        return stops[drive.reachedStops - 1]
    }

    var progress: Double {
        guard let drive, drive.path.length > 0 else { return 0 }
        return drive.travelled / drive.path.length
    }

    func begin() {
        guard phase == .planning, case .ready(let path, let distances, _) = route else { return }
        let stops = zip(distances, stops).map { Drive.Stop(distance: $0, pause: $1.pause) }
        drive = Drive(path: path, stops: stops, speed: speed / 3.6)
        phase = .driving
    }

    func pause() { if phase == .driving { phase = .paused } }
    func resume() { if phase == .paused { phase = .driving } }
    func skipWaiting() { drive?.skipWaiting() }
    func advance(by seconds: TimeInterval) { drive?.advance(by: seconds) }
}
