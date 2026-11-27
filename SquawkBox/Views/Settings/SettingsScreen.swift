import SwiftUI

struct SettingsScreen: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Tracking") {
                    Picker("Refresh every", selection: $settings.refreshInterval) {
                        Text("3 seconds").tag(3.0)
                        Text("5 seconds").tag(5.0)
                        Text("10 seconds").tag(10.0)
                        Text("30 seconds").tag(30.0)
                    }
                    Toggle("Show flown track", isOn: $settings.showsTrail)
                    Toggle("Show planned route", isOn: $settings.showsPlannedRoute)
                }
                Section {
                    Stepper("Up to \(settings.maxSimultaneousFeeds) feeds at once",
                            value: $settings.maxSimultaneousFeeds, in: 1...6)
                    Toggle("Auto-tune new flights", isOn: $settings.autoTuneByDefault)
                    Toggle("Mix with other audio", isOn: $settings.mixWithOtherAudio)
                        .onChange(of: settings.mixWithOtherAudio) { _, _ in audio.refreshSessionOptions() }
                } header: {
                    Text("Radio")
                } footer: {
                    Text("Mixing lets you hear ATC over music or podcasts.")
                }
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.versionString)
                    Link(destination: URL(string: "https://github.com/westernpluto/SquawkBox")!) {
                        Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Link(destination: URL(string: "https://www.liveatc.net")!) {
                        Label("LiveATC.net", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    Link(destination: URL(string: "https://adsb.lol")!) {
                        Label("adsb.lol (flight data, ODbL)", systemImage: "airplane")
                    }
                    Link(destination: URL(string: "https://www.adsbdb.com")!) {
                        Label("adsbdb.com (routes & aircraft)", systemImage: "list.bullet.rectangle")
                    }
                }
                Section {
                    Text("Not for navigation or operational use. ATC audio and positions may be delayed or incomplete.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

extension Bundle {
    var versionString: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}
