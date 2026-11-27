import SwiftUI

/// The Flights tab: a map and a flight panel in an `ArrangementView`.
///
/// iPhone Duo behavior (split arrangement):
/// - Portrait (outer display, or inner display folded like a laptop): map on top, panel below,
///   each kept on its own side of the fold.
/// - Landscape / book fold on the inner display: map leading, panel trailing.
/// - Closed and in landscape the split shows only the primary (map) view, so the map
///   carries a compact HUD in compact-height environments.
///
/// Bars come from the NavigationStack's `toolbar`, so the system can present them
/// vertically on the side of the display. Items have both a title and an icon.
struct FlightsScreen: View {
    @Environment(FlightTracker.self) private var tracker
    @Environment(ATCAudioEngine.self) private var audio
    @State private var showingAddFlight = false
    @State private var showingLiveView = false
    @State private var editingRoute = false

    var body: some View {
        NavigationStack {
            ArrangementView {
                FlightMapView(focus: .selected)
                    .splitArrangementLayoutRatio(0.55)
            } secondary: {
                FlightPanel(showingAddFlight: $showingAddFlight)
            }
            .arrangementViewStyle(.split)
            .navigationTitle(tracker.selectedFlight?.displayName ?? "Flights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingAddFlight) {
                AddFlightSheet()
                    .presentationDetents([.medium, .large])
                    // Leading on the inner display keeps the map visible behind the sheet.
                    .presentationPlacement(.leading)
            }
            .sheet(isPresented: $editingRoute) {
                if let id = tracker.selectedFlightID {
                    EditRouteSheet(flightID: id)
                        .presentationDetents([.medium, .large])
                        .presentationPlacement(.leading)
                }
            }
            .fullScreenCover(isPresented: $showingLiveView) {
                if let id = tracker.selectedFlightID {
                    LiveFlightView(flightID: id)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Prominent, always-visible action at the top of a vertical bar.
        ToolbarItem(placement: .topBarPinnedTrailing) {
            Button { showingAddFlight = true } label: {
                Label("Track Flight", systemImage: "plus")
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                if let id = tracker.selectedFlightID { tracker.listen(to: id) }
            } label: {
                Label("Listen to ATC", systemImage: "headphones")
            }
            .disabled(tracker.selectedFlightID == nil)
        }
        .visibilityPriority(.high)
        .axisBehavior(.verticalPreferred)

        ToolbarItem(placement: .secondaryAction) {
            Button { showingLiveView = true } label: {
                Label("Live View", systemImage: "rectangle.inset.filled")
            }
            .disabled(tracker.selectedFlightID == nil)
        }
        .visibilityPriority(.low)

        // Infrequent actions always live in the overflow menu.
        ToolbarOverflowMenu {
            Button {
                Task { await tracker.refreshAll() }
            } label: {
                Label("Refresh Now", systemImage: "arrow.clockwise")
            }
            Button {
                tracker.removeLanded()
            } label: {
                Label("Remove Landed Flights", systemImage: "airplane.arrival")
            }
            if tracker.selectedFlightID != nil {
                Button {
                    editingRoute = true
                } label: {
                    Label("Fix Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            if let id = tracker.selectedFlightID {
                Button(role: .destructive) {
                    tracker.remove(id)
                } label: {
                    Label("Stop Tracking", systemImage: "trash")
                }
            }
        }
    }
}
