import MapKit
import WoandersCore

enum Transport: String, CaseIterable {
    case car, bicycle, walking

    var title: String {
        switch self {
        case .car: "Auto"
        case .bicycle: "Rad"
        case .walking: "Zu Fuß"
        }
    }

    /// Selectable speeds in km/h.
    var speeds: ClosedRange<Double> {
        switch self {
        case .car: 10...200
        case .bicycle: 5...50
        case .walking: 2...15
        }
    }

    var speedStep: Double {
        switch self {
        case .car: 10
        case .bicycle: 5
        case .walking: 1
        }
    }

    /// The nearest selectable speed.
    func speed(near value: Double) -> Double {
        min(max((value / speedStep).rounded() * speedStep, speeds.lowerBound), speeds.upperBound)
    }

    fileprivate var mapKitType: MKDirectionsTransportType {
        switch self {
        case .car: .automobile
        case .bicycle: .cycling
        case .walking: .walking
        }
    }
}

/// The way between two neighboring places of a trip.
struct RouteLeg: Equatable, Sendable {
    var coordinates: [Coordinate]
    /// Seconds Apple Maps expects for it.
    var expectedTime: TimeInterval
}

protocol RouteService: Sendable {
    /// Returns nil if no way connects the places.
    func leg(from start: Coordinate, to end: Coordinate, by transport: Transport) async throws -> RouteLeg?
}

struct AppleRouteService: RouteService {
    func leg(from start: Coordinate, to end: Coordinate, by transport: Transport) async throws -> RouteLeg? {
        let request = MKDirections.Request()
        request.source = Self.item(start)
        request.destination = Self.item(end)
        request.transportType = transport.mapKitType
        do {
            guard let route = try await MKDirections(request: request).calculate().routes.first else { return nil }
            var points = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: route.polyline.pointCount)
            route.polyline.getCoordinates(&points, range: NSRange(location: 0, length: points.count))
            // The line begins at the nearest road, the trip at the place itself.
            return RouteLeg(coordinates: [start] + points.compactMap { Coordinate($0) } + [end],
                            expectedTime: route.expectedTravelTime)
        } catch let error as MKError where error.code == .directionsNotFound || error.code == .placemarkNotFound {
            return nil
        }
    }

    private static func item(_ coordinate: Coordinate) -> MKMapItem {
        MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
    }
}
