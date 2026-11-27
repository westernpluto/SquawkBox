import SwiftUI

/// The Radio tab: a mixer of what's on air, and a directory of feeds.
///
/// When iPhone Duo is partially folded, the mixer and the directory are placed on
/// opposite sides of the fold (read from the `.division` reserved region), so no
/// slider or row ever sits in the crease.
struct RadioScreen: View {
    @Environment(ATCAudioEngine.self) private var audio
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showingAddFeed = false
    @State private var search = ""

    var body: some View {
        NavigationStack {
            DivisionAwareSplit {
                MixerPane()
            } second: {
                FeedDirectoryList(search: search)
            } flat: { size in
                if horizontalSizeClass == .regular && size.width > 700 {
                    HStack(spacing: 0) {
                        MixerPane().frame(width: size.width * 0.45)
                        Divider()
                        FeedDirectoryList(search: search)
                    }
                } else {
                    FeedDirectoryList(search: search, includesMixer: true)
                }
            }
            .navigationTitle("Radio")
            .searchable(text: $search, prompt: "Airport (e.g. KJFK) or feed")
            .toolbar {
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Button { showingAddFeed = true } label: {
                        Label("Add Feed", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { audio.togglePause() } label: {
                        Label(audio.isPaused ? "Resume All" : "Pause All",
                              systemImage: audio.isPaused ? "play.fill" : "pause.fill")
                    }
                    .disabled(audio.channels.isEmpty)
                }
                .visibilityPriority(.high)
                ToolbarItem(placement: .secondaryAction) {
                    Button(role: .destructive) { audio.stopAll() } label: {
                        Label("Stop All", systemImage: "stop.fill")
                    }
                    .disabled(audio.channels.isEmpty)
                }
                .visibilityPriority(.low)
            }
            .sheet(isPresented: $showingAddFeed) {
                AddFeedSheet()
                    .presentationDetents([.medium, .large])
                    .presentationPlacement(.trailing)
            }
        }
    }
}

/// What's playing, as a grid of channel strips with an even number of columns.
struct MixerPane: View {
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                MixerGrid(width: proxy.size.width)
                    .padding()
            }
        }
    }
}

struct MixerGrid: View {
    var width: CGFloat
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        if audio.channels.isEmpty {
            ContentUnavailableView("Nothing on Air",
                                   systemImage: "antenna.radiowaves.left.and.right.slash",
                                   description: Text("Pick a feed, or tap Listen on a tracked flight to follow it automatically."))
        } else {
            let count = min(evenColumnCount(for: width - 32, minimumColumnWidth: 280), 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 12) {
                ForEach(audio.channels) { channel in
                    ChannelStrip(channel: channel)
                }
            }
        }
    }
}

struct ChannelStrip: View {
    @Bindable var channel: ATCAudioEngine.Channel
    var compact = false
    @Environment(ATCAudioEngine.self) private var audio
    @Environment(FlightTracker.self) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack {
                Image(systemName: channel.feed.facility.systemImage)
                VStack(alignment: .leading, spacing: 0) {
                    Text(channel.feed.name).font(.headline).lineLimit(1)
                    if !compact {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                ChannelStatusView(status: channel.status)
                Button {
                    audio.stop(channel.feed)
                } label: {
                    Label("Stop", systemImage: "xmark.circle.fill").labelStyle(.iconOnly).font(.title3)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    channel.isMuted.toggle()
                } label: {
                    Label(channel.isMuted ? "Unmute" : "Mute",
                          systemImage: channel.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .labelStyle(.iconOnly)
                        .frame(width: 28)
                }
                .buttonStyle(.plain)
                Slider(value: $channel.volume, in: 0...1) { Text("Volume") }
                    .disabled(channel.isMuted)
            }
            if case .failed(let message) = channel.status, !compact {
                HStack {
                    Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
                    Spacer()
                    Button("Retry") { audio.retry(channel.feed) }.font(.caption.bold())
                }
            }
        }
        .padding(compact ? 10 : 14)
        .background(.background.secondary, in: .rect(cornerRadius: 18))
    }

    private var subtitle: String {
        if let id = channel.autoTunedFor, let flight = tracker.flight(id: id) {
            return "Following \(flight.displayName) · \(flight.phase.title)"
        }
        return channel.feed.airportICAO ?? channel.feed.facility.title
    }
}
