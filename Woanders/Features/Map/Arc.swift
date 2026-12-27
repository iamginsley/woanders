import MapKit
import WoandersCore

/// The curve between the actual and the simulated location.
enum Arc {
    static func points(from start: Coordinate, to end: Coordinate, steps: Int = 48) -> [CLLocationCoordinate2D] {
        let a = MKMapPoint(start.clLocation), b = MKMapPoint(end.clLocation)
        let c = control(a, b)
        return (0...steps).map { step in
            let t = Double(step) / Double(steps), u = 1 - t
            return MKMapPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
                              y: u * u * a.y + 2 * u * t * c.y + t * t * b.y).coordinate
        }
    }

    static func midpoint(from start: Coordinate, to end: Coordinate) -> CLLocationCoordinate2D {
        points(from: start, to: end, steps: 2)[1]
    }

    /// Both places with room around them.
    static func rect(from start: Coordinate, to end: Coordinate) -> MKMapRect {
        let rect = points(from: start, to: end, steps: 8).map(MKMapPoint.init)
            .reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 1, height: 1))) }
        let margin = max(rect.width, rect.height, 4_000) * 0.25
        return rect.insetBy(dx: -margin, dy: -margin)
    }

    static func distance(from start: Coordinate, to end: Coordinate) -> CLLocationDistance {
        MKMapPoint(start.clLocation).distance(to: MKMapPoint(end.clLocation))
    }

    static func distanceLabel(meters: Double) -> String {
        let locale = Locale(identifier: "de_AT")
        if meters < 950 { return "\(Int((meters / 10).rounded()) * 10) m" }
        let digits = meters < 100_000 ? 1 : 0
        return (meters / 1_000).formatted(.number.precision(.fractionLength(digits)).locale(locale)) + " km"
    }

    /// Bends northwards, by a third of the distance. Map points grow to the south.
    private static func control(_ a: MKMapPoint, _ b: MKMapPoint) -> MKMapPoint {
        let bend = hypot(b.x - a.x, b.y - a.y) * 0.66
        return MKMapPoint(x: (a.x + b.x) / 2, y: max(0, (a.y + b.y) / 2 - bend))
    }
}
