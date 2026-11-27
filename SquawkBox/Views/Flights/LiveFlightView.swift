import SwiftUI

/// Full-screen "live" view for one flight, built on an overlay `ArrangementView`:
/// - Flat display: the controls float over the map.
/// - iPhone Duo partially folded: the map sits in the top/leading half and the
///   controls in the bottom/trailing half, like a video player and its controls.
///
/// Like a full-screen video player, this view opts out of the vertical bar so the
/// map keeps the full width.
struct LiveFlightView: View {
    var flightID: UUID

    @Environment(FlightTracker.self) private var tracker
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let flight = tracker.flight(id: flightID) {
                    ArrangementView {
                        LiveControls(flight: flight)
                    } secondary: {
                        FlightMapView(focus: .flight(flightID), showsFloatingControls: true)
                            .ignoresSafeArea()
                    }
                    .arrangementViewStyle(.overlay)
                    .navigationTitle(flight.displayName)
                } else {
                    ContentUnavailableView("Flight Removed", systemImage: "airplane.circle")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
                }
            }
        }
        .toolbarVerticalBehavior(.disabled)
    }
}

private struct LiveControls: View {
    var flight: TrackedFlight
    @Environment(FlightTracker.self) private var tracker
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(flight.phase.title, systemImage: flight.phase.systemImage).font(.headline)
                    Spacer()
                    Text(flight.subtitle).font(.headline).foregroundStyle(.secondary)
                }
                HStack(spacing: 20) {
                    stat("ALT", Formatters.altitude(flight.state?.altitudeFeet))
                    stat("GS", Formatters.speed(flight.state?.groundSpeedKnots))
                    stat("HDG", Formatters.heading(flight.state?.trackDegrees))
                    stat("V/S", Formatters.verticalRate(flight.state?.verticalRateFPM))
                }
                if audio.channels.isEmpty {
                    Button {
                        tracker.listen(to: flight.id)
                    } label: {
                        Label("Listen to This Flight", systemImage: "headphones").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                } else {
                    ForEach(audio.channels) { channel in
                        ChannelStrip(channel: channel, compact: true)
                    }
                }
            }
            .padding(20)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .frame(maxWidth: 640)
            .padding()
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
