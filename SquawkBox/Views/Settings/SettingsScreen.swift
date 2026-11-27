import SwiftUI

struct SettingsScreen: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                FlightAwareKeySection()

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

/// Settings for airline-accurate schedules via FlightAware AeroAPI.
struct FlightAwareKeySection: View {
    @Environment(FlightTracker.self) private var tracker
    @State private var key = Keychain.get(FlightScheduleService.keychainAccount) ?? ""
    @State private var saved = !(Keychain.get(FlightScheduleService.keychainAccount) ?? "").isEmpty
    @State private var testing = false
    @State private var result: String?

    var body: some View {
        Section {
            SecureField("FlightAware AeroAPI key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                Button(saved && !key.isEmpty ? "Update Key" : "Save Key") { save() }
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                if testing { Spacer(); ProgressView() }
                if saved {
                    Spacer()
                    Button("Remove", role: .destructive) {
                        Keychain.set(nil, for: FlightScheduleService.keychainAccount)
                        key = ""; saved = false; result = nil
                    }
                }
            }
            if let result {
                Text(result).font(.caption).foregroundStyle(result.hasPrefix("✓") ? .green : .red)
            }
            Link(destination: URL(string: "https://www.flightaware.com/aeroapi/portal/")!) {
                Label("Get a free personal key", systemImage: "key")
            }
        } header: {
            Text("Airline Schedules")
        } footer: {
            Text("With a FlightAware key, SquawkBox gets each flight's real route, times, status and the exact aircraft from airline schedule data, the same kind of data search engines show. Without one it uses a free crowd-sourced database that can be out of date. Typical use fits within FlightAware's free personal allowance.")
        }
    }

    private func save() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        testing = true
        result = nil
        Task {
            let ok = await FlightScheduleService.shared.test(key: trimmed)
            testing = false
            if ok {
                Keychain.set(trimmed, for: FlightScheduleService.keychainAccount)
                saved = true
                result = "✓ Key works. Updating your flights…"
                await FlightScheduleService.shared.clearCache()
                await tracker.refreshAll()
            } else {
                result = "FlightAware didn't accept that key."
            }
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
