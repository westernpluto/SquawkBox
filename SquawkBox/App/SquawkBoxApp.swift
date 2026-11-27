import SwiftUI

@main
struct SquawkBoxApp: App {
    @State private var tracker = FlightTracker()
    @State private var audio = ATCAudioEngine()
    @State private var catalog = FeedCatalog()
    @State private var location = LocationProvider()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        // A single WindowGroup that supports multiple scenes. On iPhone Duo the scene
        // moves between the outer and inner displays and resizes as the device opens,
        // closes and folds, so every layout below is driven by the scene's size,
        // size classes and reserved regions, never by the device model or screen size.
        WindowGroup {
            RootView()
                .environment(tracker)
                .environment(audio)
                .environment(catalog)
                .environment(location)
                .environment(AppSettings.shared)
                .tint(.squawkAmber)
                .task {
                    tracker.audio = audio
                    tracker.catalog = catalog
                    tracker.startPolling()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: tracker.startPolling()
            case .background: tracker.stopPolling()
            default: break
            }
        }
    }
}

extension Color {
    static let squawkAmber = Color("AccentColor")
}
