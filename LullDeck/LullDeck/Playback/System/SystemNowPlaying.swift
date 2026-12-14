import AppKit
import MediaPlayer
import os

/// Publishes what's playing to Control Center and answers media keys (play/pause, next, previous,
/// seek) through `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
final class SystemNowPlaying {
    private let model: AppModel
    private var loop: ObservationLoop?
    private var artwork: (url: URL, image: NSImage)?
    private var artworkTask: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "nowplaying")

    init(model: AppModel) {
        self.model = model
    }

    func start() {
        registerCommands()
        loop = ObservationLoop { [weak self] in self?.publish() }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    // MARK: Publishing

    private func publish() {
        let state = model.engine.state
        let center = MPNowPlayingInfoCenter.default()
        guard var info = NowPlayingInfo.make(state, at: .now) else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        let coverURL = state.item?.largestCover
        if let artwork, artwork.url == coverURL {
            info[MPMediaItemPropertyArtwork] = Self.mediaArtwork(artwork.image)
        } else if let coverURL {
            loadArtwork(coverURL)
        }
        center.nowPlayingInfo = info
        center.playbackState = NowPlayingInfo.playbackState(state)
    }

    /// Cover art (the Developer Policy asks for it wherever something plays) loads once per URL.
    private func loadArtwork(_ url: URL) {
        guard artworkTask == nil || artwork?.url != url else { return }
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            defer { self?.artworkTask = nil }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = NSImage(data: data), !Task.isCancelled, let self else { return }
            artwork = (url, image)
            if model.engine.state.item?.largestCover == url,
               var info = MPNowPlayingInfoCenter.default().nowPlayingInfo {
                info[MPMediaItemPropertyArtwork] = Self.mediaArtwork(image)
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    /// The request handler may run off the main thread, so it only touches the (immutable) image.
    private nonisolated static func mediaArtwork(_ image: NSImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: Media keys

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()
        let model = model
        let engine = model.engine
        Self.add(center.togglePlayPauseCommand) { togglePlayPause(model) }
        Self.add(center.playCommand) { model.perform { try await engine.resume() } }
        Self.add(center.pauseCommand) { model.perform { try await engine.pause() } }
        Self.add(center.nextTrackCommand) { model.perform { try await engine.skipNext() } }
        Self.add(center.previousTrackCommand) { model.perform { try await engine.skipPrevious() } }
        Self.addSeek(center.changePlaybackPositionCommand) { ms in model.perform { try await engine.seek(toMs: ms) } }
        // No skip-interval, rating, like or shuffle-by-suggestion commands: nothing that recommends.
    }

    /// Handlers can arrive on any thread; the action always runs on the main actor.
    private nonisolated static func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable () -> Void) {
        command.isEnabled = true
        command.addTarget { _ in
            Task { @MainActor in action() }
            return .success
        }
    }

    private nonisolated static func addSeek(_ command: MPChangePlaybackPositionCommand,
                                            _ action: @escaping @MainActor @Sendable (Int) -> Void) {
        command.isEnabled = true
        command.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let ms = Int(event.positionTime * 1000)
            Task { @MainActor in action(ms) }
            return .success
        }
    }
}
