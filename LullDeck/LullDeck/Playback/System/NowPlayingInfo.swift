import Foundation
import MediaPlayer

/// The Control Center / lock screen view of `PlaybackState`, as `MPNowPlayingInfoCenter` wants it.
nonisolated enum NowPlayingInfo {
    static func make(_ state: PlaybackState, at now: Date) -> [String: Any]? {
        guard let item = state.item else { return nil }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name,
            MPMediaItemPropertyArtist: item.artistNames,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(state.position.positionMs(at: now)) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: state.status == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyExternalContentIdentifier: item.uri,
        ]
        if let album = item.albumName { info[MPMediaItemPropertyAlbumTitle] = album }
        if let duration = item.durationMs { info[MPMediaItemPropertyPlaybackDuration] = Double(duration) / 1000 }
        return info
    }

    static func playbackState(_ state: PlaybackState) -> MPNowPlayingPlaybackState {
        guard state.item != nil else { return .stopped }
        return switch state.status {
        case .playing, .buffering: .playing
        case .paused: .paused
        case .idle: .stopped
        }
    }
}
