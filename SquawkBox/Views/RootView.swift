import SwiftUI

/// Top-level navigation. A system TabView: on iPhone Duo the system presents its bar
/// vertically on the side of the outer display, and adapts it on the inner display.
struct RootView: View {
    enum AppTab: Hashable { case flights, radio, settings }

    @State private var section: AppTab = .flights
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        TabView(selection: $section) {
            Tab("Flights", systemImage: "airplane", value: AppTab.flights) {
                FlightsScreen()
            }
            Tab("Radio", systemImage: "antenna.radiowaves.left.and.right", value: AppTab.radio) {
                RadioScreen()
            }
            .badge(audio.channels.count)
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsScreen()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewBottomAccessory {
            NowPlayingAccessory(openRadio: { section = .radio })
        }
    }
}
