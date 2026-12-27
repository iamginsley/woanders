import Foundation

public struct Coordinate: Hashable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double

    /// Returns nil for values outside the valid range, including NaN.
    public init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Parses "47.4461,12.3918" or "47.4461 12.3918" (decimal point).
    public init?(parsing text: String) {
        let parts = text.split(whereSeparator: { $0 == "," || $0.isWhitespace })
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else {
            return nil
        }
        self.init(latitude: latitude, longitude: longitude)
    }

    /// Meters along the surface of the earth.
    public func distance(to other: Coordinate) -> Double {
        let radians = Double.pi / 180
        let a = sin((other.latitude - latitude) * radians / 2), b = sin((other.longitude - longitude) * radians / 2)
        let h = a * a + cos(latitude * radians) * cos(other.latitude * radians) * b * b
        return 2 * 6_371_008.8 * asin(min(1, h.squareRoot()))
    }
}
