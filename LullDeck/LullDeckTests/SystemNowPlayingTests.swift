import Foundation
import MediaPlayer
import Testing
@testable import LullDeck

@Suite("System Now Playing")
struct SystemNowPlayingTests {
    private static let item = PlayableItem(
        uri: "spotify:track:t1", name: "Roygbiv",
        creators: [.init(uri: "spotify:artist:a1", name: "Boards of Canada"), .init(uri: "spotify:artist:a2", name: "Guest")],
        albumName: "Music Has the Right to Children", albumURI: "spotify:album:al1",
        covers: [:], durationMs: 151_000)

    private func state(_ status: PlaybackStatus, positionMs: Int = 10_000, speed: Double = 1) -> PlaybackState {
        var state = PlaybackState()
        state.status = status
        state.item = Self.item
        state.position = PlaybackPosition(positionMs: positionMs, speed: speed, receivedAt: Fixtures.now)
        return state
    }

    @Test func describesThePlayingTrack() throws {
        let info = try #require(NowPlayingInfo.make(state(.playing), at: Fixtures.now.addingTimeInterval(2)))
        #expect(info[MPMediaItemPropertyTitle] as? String == "Roygbiv")
        #expect(info[MPMediaItemPropertyArtist] as? String == "Boards of Canada, Guest")
        #expect(info[MPMediaItemPropertyAlbumTitle] as? String == "Music Has the Right to Children")
        #expect(info[MPMediaItemPropertyPlaybackDuration] as? Double == 151)
        #expect(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 12)
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)
    }

    @Test func pausedTrackHasRateZero() throws {
        let info = try #require(NowPlayingInfo.make(state(.paused, speed: 0), at: Fixtures.now.addingTimeInterval(5)))
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
        #expect(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 10)
        #expect(NowPlayingInfo.playbackState(state(.paused)) == .paused)
    }

    @Test func nothingPlayingClearsTheInfo() {
        #expect(NowPlayingInfo.make(PlaybackState(), at: Fixtures.now) == nil)
        #expect(NowPlayingInfo.playbackState(PlaybackState()) == .stopped)
        #expect(NowPlayingInfo.playbackState(state(.buffering)) == .playing)
    }
}
