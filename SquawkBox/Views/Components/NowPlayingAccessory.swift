import SwiftUI

/// Mini player in the tab view's bottom accessory (a system container, so it already
/// adapts to the vertical tab bar and the camera on iPhone Duo).
struct NowPlayingAccessory: View {
    var openRadio: () -> Void
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: audio.isPlaying ? "waveform" : "antenna.radiowaves.left.and.right")
                .symbolEffect(.variableColor.iterative, isActive: audio.isPlaying)
                .foregroundStyle(Color.squawkAmber)
            Button(action: openRadio) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if !audio.channels.isEmpty {
                Button { audio.togglePause() } label: {
                    Label(audio.isPaused ? "Resume" : "Pause", systemImage: audio.isPaused ? "play.fill" : "pause.fill")
                        .labelStyle(.iconOnly)
                }
                Button { audio.stopAll() } label: {
                    Label("Stop", systemImage: "stop.fill").labelStyle(.iconOnly)
                }
            }
        }
        .padding(.horizontal)
    }

    private var title: String {
        if audio.channels.isEmpty { return "No ATC playing" }
        return audio.channels.map(\.feed.name).joined(separator: " + ")
    }
}
