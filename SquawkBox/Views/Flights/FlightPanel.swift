import SwiftUI

/// The arrangement's secondary view: a strip of tracked flights and the selected flight's details.
struct FlightPanel: View {
    @Binding var showingAddFlight: Bool
    @Environment(FlightTracker.self) private var tracker

    var body: some View {
        if tracker.flights.isEmpty {
            ContentUnavailableView {
                Label("No Flights Tracked", systemImage: "airplane.circle")
            } description: {
                Text("Track a flight by number (UA1, BAW117), registration (N12345) or ICAO hex, then listen to the controllers working it.")
            } actions: {
                Button("Track a Flight") { showingAddFlight = true }
                    .buttonStyle(.glassProminent)
            }
        } else {
            VStack(spacing: 0) {
                FlightStrip()
                Divider()
                if let flight = tracker.selectedFlight {
                    FlightDetailView(flight: flight)
                        .id(flight.id)
                } else {
                    ContentUnavailableView("Select a Flight", systemImage: "hand.tap")
                }
            }
        }
    }
}

/// Horizontally scrolling chips for switching flights.
struct FlightStrip: View {
    @Environment(FlightTracker.self) private var tracker

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tracker.flights) { flight in
                    let selected = flight.id == tracker.selectedFlightID
                    Button {
                        tracker.selectedFlightID = flight.id
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: flight.phase.systemImage)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(flight.displayName).font(.subheadline.bold())
                                Text(flight.subtitle).font(.caption2).foregroundStyle(.secondary)
                            }
                            if tracker.isFollowingOnRadio(flight.id) {
                                Image(systemName: "waveform").symbolEffect(.variableColor.iterative)
                                    .foregroundStyle(Color.squawkAmber)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(selected ? Glass.regular.tint(Color.squawkAmber.opacity(0.35)).interactive() : Glass.regular.interactive(),
                                 in: .capsule)
                    .contextMenu {
                        Button("Listen to ATC", systemImage: "headphones") { tracker.listen(to: flight.id) }
                        Button("Stop Tracking", systemImage: "trash", role: .destructive) { tracker.remove(flight.id) }
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
    }
}
