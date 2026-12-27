import MapKit
import Observation
import WoandersCore

struct SearchSuggestion: Identifiable, Hashable {
    let id: Int
    let title: String
    let subtitle: String
}

/// Address search and reverse geocoding with Apple Maps.
@MainActor @Observable
final class PlaceSearchService: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var suggestions: [SearchSuggestion] = []
    private(set) var isSearching = false
    private(set) var hasFailed = false

    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    @ObservationIgnored private var completions: [MKLocalSearchCompletion] = []

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(query: String, near region: MKCoordinateRegion?) {
        hasFailed = false
        guard !query.isEmpty else {
            completer.cancel()
            completions = []
            suggestions = []
            isSearching = false
            return
        }
        isSearching = true
        if let region { completer.region = region }
        completer.queryFragment = query
    }

    func place(for suggestion: SearchSuggestion) async throws -> Place? {
        guard completions.indices.contains(suggestion.id) else { return nil }
        let request = MKLocalSearch.Request(completion: completions[suggestion.id])
        let item = try await MKLocalSearch(request: request).start().mapItems.first
        guard let item, let coordinate = Coordinate(item.location.coordinate) else { return nil }
        return Place(name: suggestion.title, detail: item.address?.fullAddress.singleLine ?? suggestion.subtitle,
                     coordinate: coordinate)
    }

    /// The address at a point, nil if Apple Maps knows none.
    func address(at coordinate: Coordinate) async -> (name: String, detail: String)? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        let full = item.address?.fullAddress.singleLine ?? ""
        let city = item.addressRepresentations?.cityName
        guard let name = Self.pointName(item.name, city: city) ?? item.address?.shortAddress else { return nil }
        let prefix = name + ", "
        return (name, full.hasPrefix(prefix) ? String(full.dropFirst(prefix.count)) : full)
    }

    /// Away from streets Apple Maps names a point after its postal code, the town says more.
    static func pointName(_ name: String?, city: String?) -> String? {
        guard let name, !name.allSatisfy(\.isNumber) else { return city ?? name }
        return name
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // MapKit calls the delegate on the main thread.
        MainActor.assumeIsolated {
            completions = self.completer.results
            suggestions = completions.enumerated().map {
                SearchSuggestion(id: $0.offset, title: $0.element.title, subtitle: $0.element.subtitle)
            }
            isSearching = false
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            completions = []
            suggestions = []
            isSearching = false
            hasFailed = true
        }
    }
}

private extension String {
    var singleLine: String {
        split(whereSeparator: \.isNewline).joined(separator: ", ")
    }
}
