import Foundation

/// A line through coordinates that knows the position after any number of meters.
public struct RoutePath: Equatable, Sendable {
    public let coordinates: [Coordinate]
    /// Meters from the start to each coordinate.
    private let distances: [Double]

    public var length: Double { distances.last ?? 0 }

    /// Returns nil without at least one coordinate.
    public init?(_ coordinates: [Coordinate]) {
        guard let first = coordinates.first else { return nil }
        var kept = [first], distances = [0.0]
        for coordinate in coordinates.dropFirst() where coordinate != kept[kept.count - 1] {
            distances.append(distances[distances.count - 1] + kept[kept.count - 1].distance(to: coordinate))
            kept.append(coordinate)
        }
        self.coordinates = kept
        self.distances = distances
    }

    public func coordinate(at meters: Double) -> Coordinate {
        guard meters > 0 else { return coordinates[0] }
        guard meters < length else { return coordinates[coordinates.count - 1] }
        // Binary search for the segment, routes have thousands of points.
        var low = 0, high = distances.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if distances[middle] <= meters { low = middle } else { high = middle }
        }
        let share = (meters - distances[low]) / (distances[high] - distances[low])
        let a = coordinates[low], b = coordinates[high]
        return Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * share,
                          longitude: a.longitude + (b.longitude - a.longitude) * share) ?? a
    }
}

/// A movement along a route with stops. Only knows elapsed time, so it is easy to pause and test.
public struct Drive: Equatable, Sendable {
    public struct Stop: Equatable, Sendable {
        /// Meters from the start.
        public let distance: Double
        /// Seconds to stay there.
        public let pause: TimeInterval

        public init(distance: Double, pause: TimeInterval) {
            self.distance = distance
            self.pause = pause
        }
    }

    public let path: RoutePath
    public let stops: [Stop]
    /// Meters per second.
    public var speed: Double
    public private(set) var travelled = 0.0
    /// Stops reached so far, including the one the drive is waiting at.
    public private(set) var reachedStops = 0
    /// Seconds left at the current stop, 0 while moving.
    public private(set) var waiting: TimeInterval = 0

    /// `stops` in the order of the route.
    public init(path: RoutePath, stops: [Stop], speed: Double) {
        self.path = path
        self.stops = stops
        self.speed = speed
    }

    public var position: Coordinate { path.coordinate(at: travelled) }
    public var isFinished: Bool { travelled >= path.length && waiting <= 0 && reachedStops == stops.count }

    /// Seconds until the arrival, with all remaining stops.
    public var remainingTime: TimeInterval {
        let pauses = stops.dropFirst(reachedStops).reduce(0) { $0 + $1.pause }
        return (speed > 0 ? (path.length - travelled) / speed : 0) + waiting + pauses
    }

    /// Moves on. Time left over after a stop is used for driving, and the other way round.
    public mutating func advance(by seconds: TimeInterval) {
        var seconds = seconds
        while seconds > 0, !isFinished {
            if waiting > 0 {
                let used = min(waiting, seconds)
                waiting -= used
                seconds -= used
                continue
            }
            guard speed > 0 else { return }
            let next = reachedStops < stops.count ? min(stops[reachedStops].distance, path.length) : path.length
            let needed = max(0, next - travelled) / speed
            if needed > seconds {
                travelled += speed * seconds
                return
            }
            travelled = max(travelled, next)
            seconds -= needed
            if reachedStops < stops.count {
                waiting = stops[reachedStops].pause
                reachedStops += 1
            }
        }
    }

    /// Ends the current stop early.
    public mutating func skipWaiting() { waiting = 0 }
}
