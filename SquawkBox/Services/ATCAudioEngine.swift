import Foundation
import AVFoundation
import MediaPlayer
import Observation

/// Plays several live ATC streams at once (e.g. Tower + Approach), each with its own
/// volume, and keeps playing in the background with lock-screen controls.
@MainActor
@Observable
final class ATCAudioEngine {
    enum ChannelStatus: Equatable { case connecting, live, stalled, failed(String) }

    @Observable
    final class Channel: Identifiable {
        let feed: ATCFeed
        var status: ChannelStatus = .connecting
        var volume: Float { didSet { player.volume = isMuted ? 0 : volume } }
        var isMuted = false { didSet { player.volume = isMuted ? 0 : volume } }
        /// Flight that caused this channel to auto-tune, if any.
        var autoTunedFor: UUID?
        let player: AVPlayer
        @ObservationIgnored var observations: [NSKeyValueObservation] = []
        var id: String { feed.id }

        init(feed: ATCFeed, volume: Float) {
            let item = AVPlayerItem(url: feed.streamURL)
            item.preferredForwardBufferDuration = 2
            let player = AVPlayer(playerItem: item)
            player.automaticallyWaitsToMinimizeStalling = true
            player.volume = volume
            self.player = player
            self.feed = feed
            self.volume = volume
        }
    }

    private(set) var channels: [Channel] = []
    private(set) var isPaused = false

    @ObservationIgnored private var sessionConfigured = false
    @ObservationIgnored private var remoteCommandsConfigured = false

    var isPlaying: Bool { !channels.isEmpty && !isPaused }

    func isPlaying(_ feed: ATCFeed) -> Bool { channels.contains { $0.id == feed.id } }

    func channel(for feed: ATCFeed) -> Channel? { channels.first { $0.id == feed.id } }

    // MARK: Control

    func toggle(_ feed: ATCFeed) {
        if isPlaying(feed) { stop(feed) } else { play(feed) }
    }

    func play(_ feed: ATCFeed, autoTunedFor flightID: UUID? = nil) {
        guard !isPlaying(feed) else { return }
        configureSession()
        let limit = max(AppSettings.shared.maxSimultaneousFeeds, 1)
        while channels.count >= limit {
            let autoTuned = channels.first(where: { $0.autoTunedFor != nil })
            guard let oldest = autoTuned ?? channels.first else { break }
            stop(oldest.feed)
        }
        let channel = Channel(feed: feed, volume: 0.9)
        channel.autoTunedFor = flightID
        observe(channel)
        channels.append(channel)
        isPaused = false
        channel.player.play()
        updateNowPlaying()
    }

    func stop(_ feed: ATCFeed) {
        guard let index = channels.firstIndex(where: { $0.id == feed.id }) else { return }
        let channel = channels.remove(at: index)
        channel.player.pause()
        channel.player.replaceCurrentItem(with: nil)
        channel.observations.removeAll()
        if channels.isEmpty { deactivateSession() }
        updateNowPlaying()
    }

    func stopAll() {
        channels.map(\.feed).forEach(stop)
    }

    func pauseAll() {
        channels.forEach { $0.player.pause() }
        isPaused = true
        updateNowPlaying()
    }

    func resumeAll() {
        configureSession()
        // Live streams: jump back to the live edge instead of playing stale audio.
        for channel in channels {
            let item = AVPlayerItem(url: channel.feed.streamURL)
            item.preferredForwardBufferDuration = 2
            channel.player.replaceCurrentItem(with: item)
            channel.status = .connecting
            channel.player.play()
        }
        isPaused = false
        updateNowPlaying()
    }

    func togglePause() { isPaused ? resumeAll() : pauseAll() }

    /// Replace the auto-tuned channels for a flight with a new set of feeds.
    func autoTune(flightID: UUID, to feeds: [ATCFeed]) {
        let wanted = Set(feeds.map(\.id))
        for channel in channels where channel.autoTunedFor == flightID && !wanted.contains(channel.id) {
            stop(channel.feed)
        }
        for feed in feeds where !isPlaying(feed) { play(feed, autoTunedFor: flightID) }
    }

    func retry(_ feed: ATCFeed) {
        guard let channel = channel(for: feed) else { return }
        channel.player.replaceCurrentItem(with: AVPlayerItem(url: feed.streamURL))
        channel.status = .connecting
        channel.player.play()
    }

    // MARK: Observation

    private func observe(_ channel: Channel) {
        let statusObs = channel.player.observe(\.timeControlStatus, options: [.new]) { [weak channel] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                guard let channel else { return }
                switch status {
                case .playing: channel.status = .live
                case .waitingToPlayAtSpecifiedRate: channel.status = channel.status == .live ? .stalled : .connecting
                case .paused: break
                @unknown default: break
                }
            }
        }
        let itemObs = channel.player.observe(\.currentItem?.status, options: [.new]) { [weak channel] player, _ in
            let failed = player.currentItem?.status == .failed
            let message = player.currentItem?.error?.localizedDescription ?? "Stream unavailable"
            Task { @MainActor in
                if failed { channel?.status = .failed(message) }
            }
        }
        channel.observations = [statusObs, itemObs]
    }

    // MARK: Audio session & Now Playing

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = AppSettings.shared.mixWithOtherAudio ? [.mixWithOthers] : []
        try? session.setCategory(.playback, mode: .spokenAudio, options: options)
        try? session.setActive(true)
        sessionConfigured = true
        configureRemoteCommands()
    }

    func refreshSessionOptions() {
        guard sessionConfigured else { return }
        configureSession()
    }

    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func configureRemoteCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resumeAll() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pauseAll() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePause() }
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stopAll() }
            return .success
        }
    }

    private func updateNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        guard !channels.isEmpty else {
            center.nowPlayingInfo = nil
            return
        }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: channels.map(\.feed.name).joined(separator: " + "),
            MPMediaItemPropertyArtist: "SquawkBox · Live ATC",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPaused ? 0.0 : 1.0,
        ]
    }
}
