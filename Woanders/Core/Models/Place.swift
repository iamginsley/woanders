import CoreLocation
import Foundation
import WoandersCore

struct Place: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var detail: String
    var coordinate: Coordinate

    /// True within about a meter, so a place found twice counts as one.
    func isSameSpot(as other: Place) -> Bool {
        abs(coordinate.latitude - other.coordinate.latitude) < 0.00001
            && abs(coordinate.longitude - other.coordinate.longitude) < 0.00001
    }
}

struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    var place: Place
    var date: Date
    var id: UUID { place.id }
}

/// The last location sent to an iPhone and not reset since.
struct ActiveSimulation: Codable, Hashable, Sendable {
    var place: Place
    var deviceID: String
    /// Set when the iPhone was unplugged or the app was closed: the iPhone cannot be asked
    /// whether it still simulates, so the app must not claim it does.
    var isUnconfirmed = false
}

extension Coordinate {
    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init?(_ location: CLLocationCoordinate2D) {
        self.init(latitude: location.latitude, longitude: location.longitude)
    }

    /// "47,44610° N, 12,39180° O"
    var formatted: String {
        func number(_ value: Double) -> String {
            abs(value).formatted(.number.precision(.fractionLength(5)).locale(Locale(identifier: "de_AT")))
        }
        return "\(number(latitude))° \(latitude < 0 ? "S" : "N"), \(number(longitude))° \(longitude < 0 ? "W" : "O")"
    }
}
