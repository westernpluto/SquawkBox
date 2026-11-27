import SwiftUI
import MapKit

/// Live map of tracked flights. Used as the arrangement's primary view.
struct FlightMapView: View {
    enum Focus: Equatable { case selected, flight(UUID) }

    var focus: Focus = .selected
    var showsFloatingControls = true

    @Environment(FlightTracker.self) private var tracker
    @Environment(AppSettings.self) private var settings
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var position: MapCameraPosition = .automatic
    @State private var followsAircraft = true
    @State private var satellite = false

    private var focusedFlight: TrackedFlight? {
        switch focus {
        case .selected: tracker.selectedFlight
        case .flight(let id): tracker.flight(id: id)
        }
    }

    private var visibleFlights: [TrackedFlight] {
        switch focus {
        case .selected: tracker.flights
        case .flight(let id): tracker.flights.filter { $0.id == id }
        }
    }

    var body: some View {
        Map(position: $position) {
            if let flight = focusedFlight {
                if settings.showsPlannedRoute, let route = flight.route {
                    MapPolyline(coordinates: route.origin.location.greatCircle(to: route.destination.location).map(\.coordinate))
                        .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                    Marker(route.origin.shortCode, systemImage: "airplane.departure", coordinate: route.origin.location.coordinate)
                        .tint(.green)
                    Marker(route.destination.shortCode, systemImage: "airplane.arrival", coordinate: route.destination.location.coordinate)
                        .tint(.red)
                }
                if settings.showsTrail, flight.trail.count > 1 {
                    MapPolyline(coordinates: flight.trail.map(\.coordinate))
                        .stroke(Color.squawkAmber, lineWidth: 3)
                }
            }
            ForEach(visibleFlights) { flight in
                if let pos = flight.state?.position {
                    Annotation(flight.displayName, coordinate: pos.coordinate) {
                        Button {
                            tracker.selectedFlightID = flight.id
                            followsAircraft = true
                        } label: {
                            AircraftMarker(heading: flight.state?.trackDegrees ?? 0,
                                           isSelected: flight.id == focusedFlight?.id,
                                           isEmergency: flight.state?.isEmergencySquawk ?? false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(flight.displayName), \(flight.phase.title)")
                    }
                }
            }
        }
        .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) {
            // A user pan stops following; programmatic moves keep following.
            if position.positionedByUser { followsAircraft = false }
        }
        .onChange(of: focusedFlight?.state?.position) { _, _ in recenterIfFollowing() }
        .onChange(of: focusedFlight?.id) { _, _ in followsAircraft = true; recenterIfFollowing(animated: true) }
        .onAppear { recenterIfFollowing() }
        .overlay {
            if showsFloatingControls {
                ReservedRegionAvoidingOverlay(size: CGSize(width: 52, height: 112)) {
                    floatingControls
                }
            }
        }
        .overlay(alignment: .bottom) {
            // In compact height (e.g. iPhone Duo closed, in landscape) the split
            // arrangement shows only this view, so surface the essentials here.
            if verticalSizeClass == .compact, focus == .selected, let flight = focusedFlight {
                CompactFlightHUD(flight: flight)
                    .padding()
            }
        }
    }

    private var floatingControls: some View {
        VStack(spacing: 0) {
            Button {
                followsAircraft = true
                recenterIfFollowing(animated: true)
            } label: {
                Label("Follow Aircraft", systemImage: followsAircraft ? "location.fill" : "location")
                    .labelStyle(.iconOnly)
                    .frame(width: 52, height: 52)
            }
            Divider().frame(width: 32)
            Button {
                satellite.toggle()
            } label: {
                Label("Map Style", systemImage: satellite ? "map" : "globe.americas.fill")
                    .labelStyle(.iconOnly)
                    .frame(width: 52, height: 52)
            }
        }
        .font(.title3)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func recenterIfFollowing(animated: Bool = false) {
        guard followsAircraft else { return }
        let target: MapCameraPosition
        if let pos = focusedFlight?.state?.position {
            let altitude = Double(focusedFlight?.state?.altitudeFeet ?? 30_000)
            let distance = min(max(altitude * 12, 40_000), 900_000)
            target = .camera(MapCamera(centerCoordinate: pos.coordinate, distance: distance,
                                       heading: 0, pitch: 0))
        } else if let route = focusedFlight?.route {
            let a = route.origin.location, b = route.destination.location
            let center = CLLocationCoordinate2D(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
            let span = MKCoordinateSpan(latitudeDelta: min(abs(a.latitude - b.latitude) * 1.6 + 2, 170),
                                        longitudeDelta: min(abs(a.longitude - b.longitude) * 1.6 + 2, 350))
            target = .region(MKCoordinateRegion(center: center, span: span))
        } else {
            target = .automatic
        }
        if animated {
            withAnimation(.smooth) { position = target }
        } else {
            position = target
        }
    }
}

struct AircraftMarker: View {
    var heading: Double
    var isSelected: Bool
    var isEmergency: Bool

    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: isSelected ? 26 : 18, weight: .bold))
            .foregroundStyle(isEmergency ? .red : (isSelected ? Color.squawkAmber : .white))
            .rotationEffect(.degrees(heading - 90))
            .shadow(color: .black.opacity(0.6), radius: 3)
            .padding(6)
            .contentShape(.rect)
    }
}

/// Minimal HUD shown over the map when the panel isn't visible.
struct CompactFlightHUD: View {
    var flight: TrackedFlight
    @Environment(FlightTracker.self) private var tracker

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(flight.displayName).font(.headline)
                Text("\(flight.subtitle) · \(flight.phase.title)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let alt = flight.state?.altitudeFeet {
                Text(Formatters.altitude(alt)).font(.callout.monospacedDigit())
            }
            Button {
                tracker.listen(to: flight.id)
            } label: {
                Label("Listen", systemImage: "headphones")
            }
            .buttonStyle(.glassProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 520)
    }
}
