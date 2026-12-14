import Foundation
import Testing
@testable import LullDeck

@Suite("Autoplay guard")
struct AutoplayGuardTests {
    private static func entry(_ uri: String, _ source: QueueSource) -> QueueEntry {
        QueueEntry(uid: uri, source: source,
                   item: PlayableItem(uri: uri, name: uri, creators: [], albumName: nil, albumURI: nil,
                                      covers: [:], durationMs: nil))
    }

    @Test func pausesTracksMarkedAutoplay() {
        var guardrail = AutoplayGuard()
        guardrail.queueChanged(upcoming: [Self.entry("t9", .autoplay)], status: .playing)
        guardrail.trackChanged(to: "t9")
        let paused1 = guardrail.shouldPause(currentURI: "t9", status: .buffering)
        #expect(paused1)
        // Only once.
        let paused2 = guardrail.shouldPause(currentURI: "t9", status: .playing)
        #expect(!paused2)
    }

    @Test func pausesUnlistedTrackAfterContextRanDry() {
        var guardrail = AutoplayGuard()
        // Last album track playing: nothing left upcoming.
        guardrail.queueChanged(upcoming: [], status: .playing)
        guardrail.trackChanged(to: "stranger")
        let paused3 = guardrail.shouldPause(currentURI: "stranger", status: .playing)
        #expect(paused3)
    }

    @Test func endOfAlbumResetIsLeftAloneEvenAfterResume() {
        var guardrail = AutoplayGuard()
        guardrail.queueChanged(upcoming: [], status: .playing)
        // Soloist goes idle, then reloads track 1 paused.
        guardrail.trackChanged(to: "t1")
        let paused4 = guardrail.shouldPause(currentURI: "t1", status: .idle)
        #expect(!paused4)
        let paused5 = guardrail.shouldPause(currentURI: "t1", status: .paused)
        #expect(!paused5)
        // Later the user presses play on that track: never paused.
        let paused6 = guardrail.shouldPause(currentURI: "t1", status: .playing)
        #expect(!paused6)
    }

    @Test func userResumeClearsSuspicion() {
        var guardrail = AutoplayGuard()
        guardrail.queueChanged(upcoming: [], status: .playing)
        guardrail.trackChanged(to: "t1")
        guardrail.userResumed()
        let paused7 = guardrail.shouldPause(currentURI: "t1", status: .playing)
        #expect(!paused7)
    }

    @Test func userStartedPlaybackIsLeftAlone() {
        var guardrail = AutoplayGuard()
        guardrail.queueChanged(upcoming: [], status: .playing)
        guardrail.userInitiatedChange()
        guardrail.trackChanged(to: "new-album-track-1")
        let paused8 = guardrail.shouldPause(currentURI: "new-album-track-1", status: .playing)
        #expect(!paused8)
    }

    @Test func normalContextTracksPlayOn() {
        var guardrail = AutoplayGuard()
        guardrail.queueChanged(upcoming: [Self.entry("t2", .context), Self.entry("q1", .queue)], status: .playing)
        guardrail.trackChanged(to: "t2")
        let paused9 = guardrail.shouldPause(currentURI: "t2", status: .playing)
        #expect(!paused9)
    }

    @Test func disabledGuardNeverPauses() {
        var guardrail = AutoplayGuard()
        guardrail.isEnabled = false
        guardrail.queueChanged(upcoming: [Self.entry("t9", .autoplay)], status: .playing)
        guardrail.trackChanged(to: "t9")
        let paused10 = guardrail.shouldPause(currentURI: "t9", status: .playing)
        #expect(!paused10)
    }
}
