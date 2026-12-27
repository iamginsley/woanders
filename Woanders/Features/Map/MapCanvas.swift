import MapKit
import SwiftUI
import WoandersCore

struct MapCanvas: View {
    @Bindable var model: MapViewModel
    let bottomInset: CGFloat

    private static let world: MKPolygon = {
        let rect = MKMapRect.world
        return MKPolygon(points: [
            MKMapPoint(x: rect.minX, y: rect.minY), MKMapPoint(x: rect.maxX, y: rect.minY),
            MKMapPoint(x: rect.maxX, y: rect.maxY), MKMapPoint(x: rect.minX, y: rect.maxY),
        ], count: 4)
    }()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        MapReader { proxy in
            Map(position: $model.camera) {
                // Apple's muted style is still green. A gray layer below the labels takes the color out.
                MapPolygon(Self.world).foregroundStyle(.mapWash.opacity(colorScheme == .dark ? 0.72 : 0.55)).mapOverlayLevel(level: .aboveRoads)
                if let here = model.macLocation.coordinate {
                    if model.trip == nil, let target = model.arcTarget, Arc.distance(from: here, to: target.coordinate) > 50 {
                        arc(from: here, to: target.coordinate)
                    }
                    Annotation("Hier bist du wirklich", coordinate: here.clLocation) {
                        Circle().fill(.inkSecondary).stroke(.surface, lineWidth: 4).frame(width: 18, height: 18)
                    }
                }
                if let trip = model.trip { tripContent(trip) }
                if let active = model.places.active, !active.isUnconfirmed, !model.isTripUnderway {
                    Annotation(active.place.name, coordinate: active.place.coordinate.clLocation) {
                        Circle().fill(.simulated).stroke(.surface, lineWidth: 4).frame(width: 30, height: 30)
                            .background(Circle().fill(.simulated.opacity(0.25)).frame(width: 66, height: 66))
                            .accessibilityLabel("Simulierter Standort: \(active.place.name)")
                    }
                }
                if let selection = model.selection, !model.isSelectionActive {
                    Annotation(selection.name, coordinate: selection.coordinate.clLocation) {
                        Circle().fill(.surface).stroke(.ink, lineWidth: 4).frame(width: 30, height: 30)
                            .overlay(Circle().fill(.ink).frame(width: 8, height: 8))
                            .accessibilityLabel("Ausgewählter Ort: \(selection.name)")
                    }
                }
            }
            // Calm and nearly gray, so the locations stand out.
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls {
                MapCompass()
                MapZoomStepper()
            }
            .safeAreaPadding(EdgeInsets(top: 64, leading: 0, bottom: bottomInset, trailing: 0))
            .onMapCameraChange { model.visibleRegion = $0.region }
            .onTapGesture { point in
                guard let location = proxy.convert(point, from: .local),
                      let coordinate = Coordinate(location) else { return }
                Task { await model.selectPoint(coordinate) }
            }
            .animation(reduceMotion ? nil : .smooth, value: model.camera)
            .onChange(of: model.macLocation.coordinate) { old, new in
                // First fix after people asked for it.
                if old == nil, new != nil { model.frameActualLocation() }
            }
            .onChange(of: model.macLocation.problem) { _, problem in
                if let problem { model.error = problem }
            }
            .accessibilityLabel("Karte")
        }
    }

    @MapContentBuilder
    private func tripContent(_ trip: Trip) -> some MapContent {
        if let path = trip.drive?.path ?? trip.path {
            MapPolyline(coordinates: path.coordinates.map(\.clLocation))
                .stroke(.ink, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: .aboveLabels)
        }
        ForEach(Array(trip.stops.enumerated()), id: \.element.id) { index, stop in
            Annotation(stop.place.name, coordinate: stop.place.coordinate.clLocation) {
                Text("\(index + 1)")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.surface)
                    .frame(width: 26, height: 26)
                    .background(.ink, in: .circle)
                    .overlay(Circle().strokeBorder(.surface, lineWidth: 2))
                    .accessibilityLabel("Zwischenstopp \(index + 1): \(stop.place.name)")
            }
        }
        if model.isTripUnderway {
            Annotation("", coordinate: trip.position.clLocation) {
                Circle().fill(.simulated).stroke(.surface, lineWidth: 4).frame(width: 30, height: 30)
                    .background(Circle().fill(.simulated.opacity(0.25)).frame(width: 66, height: 66))
                    .accessibilityLabel("Dein iPhone, unterwegs nach \(trip.destination.name)")
            }
        }
    }

    @MapContentBuilder
    private func arc(from here: Coordinate, to target: Coordinate) -> some MapContent {
        MapPolyline(coordinates: Arc.points(from: here, to: target), contourStyle: .straight)
            .stroke(.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.5, 9]))
            .mapOverlayLevel(level: .aboveLabels)
        Annotation("", coordinate: Arc.midpoint(from: here, to: target)) {
            Text(Arc.distanceLabel(meters: Arc.distance(from: here, to: target)))
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(.surface)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.ink, in: .capsule)
                .accessibilityLabel("Entfernung zum echten Standort")
                .accessibilityValue(Arc.distanceLabel(meters: Arc.distance(from: here, to: target)))
        }
    }
}
