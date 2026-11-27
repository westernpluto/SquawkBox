import SwiftUI

struct FeedDirectoryList: View {
    var search: String
    var includesMixer = false

    @Environment(FeedCatalog.self) private var catalog
    @Environment(ATCAudioEngine.self) private var audio

    private var query: String { search.trimmingCharacters(in: .whitespaces).uppercased() }

    private var airports: [String] {
        let all = catalog.airportsWithFeeds
        guard !query.isEmpty else { return all }
        return all.filter { icao in
            icao.contains(query) || catalog.feeds(atAirport: icao).contains { $0.name.uppercased().contains(query) }
        }
    }

    var body: some View {
        List {
            if includesMixer && !audio.channels.isEmpty {
                Section("On Air") {
                    ForEach(audio.channels) { channel in
                        ChannelStrip(channel: channel)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                    }
                }
            }

            if query.count == 4, query.allSatisfy({ $0.isLetter || $0.isNumber }) {
                Section {
                    Button {
                        Task { await catalog.discover(icao: query) }
                    } label: {
                        HStack {
                            Label("Search LiveATC for \(query) feeds", systemImage: "magnifyingglass")
                            if catalog.probing.contains(query) { Spacer(); ProgressView() }
                        }
                    }
                }
            }

            let customFeeds = catalog.custom.filter { $0.airportICAO == nil }
            if !customFeeds.isEmpty && query.isEmpty {
                Section("My Feeds") {
                    ForEach(customFeeds) { feed in
                        FeedRow(feed: feed, detail: feed.streamURL.host() ?? "Custom")
                            .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in offsets.map { customFeeds[$0] }.forEach(catalog.removeCustom) }
                }
            }

            ForEach(airports, id: \.self) { icao in
                Section(icao) {
                    ForEach(catalog.feeds(atAirport: icao)) { feed in
                        FeedRow(feed: feed, detail: feed.facility.title)
                            .listRowSeparator(.hidden)
                            .swipeActions {
                                if catalog.custom.contains(feed) {
                                    Button("Delete", role: .destructive) { catalog.removeCustom(feed) }
                                }
                            }
                    }
                }
            }

            Section {
                Text("Audio streams are provided by LiveATC.net and volunteer feeders. Availability varies; streams may be delayed. For personal, non-commercial listening only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
    }
}

struct AddFeedSheet: View {
    @Environment(FeedCatalog.self) private var catalog
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var source = ""
    @State private var airport = ""
    @State private var facility: ATCFacility = .tower

    private var resolvedURL: URL? {
        let s = source.trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasPrefix("http"), let url = URL(string: s) { return url }
        guard !s.isEmpty, s.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return nil }
        return ATCFeed.liveATCBase.appendingPathComponent(s.lowercased())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("LiveATC mount (kjfk_twr) or stream URL", text: $source)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Name", text: $name)
                } footer: {
                    Text("Any Icecast/Shoutcast MP3 or AAC stream works, including your own SDR feed.")
                }
                Section {
                    TextField("Airport ICAO (optional)", text: $airport)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Picker("Facility", selection: $facility) {
                        ForEach(ATCFacility.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("Tie the feed to an airport so SquawkBox can suggest it for flights using that airport.")
                }
            }
            .navigationTitle("Add Feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Label("Close", systemImage: "xmark") }
                }
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Button(action: save) { Label("Save", systemImage: "checkmark") }
                        .disabled(resolvedURL == nil)
                }
            }
        }
    }

    private func save() {
        guard let url = resolvedURL else { return }
        let icao = airport.trimmingCharacters(in: .whitespaces).uppercased()
        let title = name.isEmpty ? source : name
        let location = catalog.allFeeds.first { $0.airportICAO == icao && $0.location != nil }?.location
        var feed = ATCFeed.custom(name: title, url: url, airport: icao.isEmpty ? nil : icao, facility: facility)
        feed.location = location
        catalog.addCustom(feed)
        dismiss()
    }
}
