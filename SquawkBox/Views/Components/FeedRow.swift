import SwiftUI

/// A tappable row that starts / stops an ATC feed.
struct FeedRow: View {
    var feed: ATCFeed
    var detail: String

    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        let channel = audio.channel(for: feed)
        Button {
            audio.toggle(feed)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: feed.facility.systemImage)
                    .font(.title3)
                    .frame(width: 32)
                    .foregroundStyle(channel != nil ? Color.squawkAmber : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feed.name).font(.body.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let channel {
                    ChannelStatusView(status: channel.status)
                }
                Image(systemName: channel != nil ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.squawkAmber)
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(feed.name), \(channel != nil ? "playing" : "not playing")")
        .accessibilityHint(channel != nil ? "Stops this feed" : "Plays this feed")
    }
}

struct ChannelStatusView: View {
    var status: ATCAudioEngine.ChannelStatus

    var body: some View {
        switch status {
        case .connecting:
            ProgressView().controlSize(.small)
        case .live:
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative)
                .foregroundStyle(.green)
                .accessibilityLabel("Live")
        case .stalled:
            Image(systemName: "waveform.slash").foregroundStyle(.orange).accessibilityLabel("Buffering")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).accessibilityLabel("Unavailable")
        }
    }
}
