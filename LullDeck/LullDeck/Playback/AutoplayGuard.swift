import Foundation

/// Decides when to pause because the player started something the user didn't ask for
/// (Spotify's Autoplay: "similar tracks" after an album or playlist ends).
///
/// Rules, from what Phase 0 observed (see REFERENCE.md, "Autoplay guard"):
/// 1. A new track whose queue entry says `source: autoplay` is autoplay.
/// 2. Autoplay tracks aren't always announced: on a context's last track the `upcoming`
///    list goes empty. A new track that wasn't listed, arriving after the list ran dry,
///    is treated as autoplay too.
/// 3. Anything the user started (in LullDeck or from another Spotify app while the
///    context still had tracks left) is left alone.
/// 4. It only acts while sound is playing: at the end of an album Soloist reloads it at
///    track 1 *paused*, which is fine, and a track that arrives paused is never paused later.
nonisolated struct AutoplayGuard: Sendable {
    var isEnabled = true

    private var sources: [String: QueueSource] = [:]
    private var contextExhausted = false
    private var expectingUserChange = false
    /// The track judged to be autoplay; paused as soon as it's audible.
    private(set) var suspectURI: String?

    /// LullDeck itself started or changed playback (play, skip back, play from a list).
    mutating func userInitiatedChange() {
        expectingUserChange = true
        contextExhausted = false
        suspectURI = nil
    }

    /// The user pressed play on whatever is loaded. Never pause that.
    mutating func userResumed() {
        suspectURI = nil
        contextExhausted = false
    }

    /// A fresh `upcoming` list from the player.
    mutating func queueChanged(upcoming: [QueueEntry], status: PlaybackStatus) {
        sources = Dictionary(upcoming.map { ($0.item.uri, $0.source) }, uniquingKeysWith: { first, _ in first })
        let userTracksLeft = upcoming.contains { $0.source == .context || $0.source == .queue }
        if userTracksLeft {
            contextExhausted = false
        } else if status.isAudible {
            contextExhausted = true
        }
    }

    /// The player moved to a new track.
    mutating func trackChanged(to uri: String) {
        defer { expectingUserChange = false }
        if expectingUserChange {
            suspectURI = nil
            return
        }
        switch sources[uri] {
        case .autoplay:
            suspectURI = uri
        case .context, .queue:
            suspectURI = nil
        case .unknown, nil:
            suspectURI = contextExhausted ? uri : nil
        }
    }

    /// Call on every state update. Returns true once, when a suspect track becomes audible.
    mutating func shouldPause(currentURI: String?, status: PlaybackStatus) -> Bool {
        guard let suspect = suspectURI, suspect == currentURI else { return false }
        if status == .paused {
            // Landing on the track paused is Soloist's end-of-context reset, not Autoplay
            // (which starts playing straight away). Don't pause it later when the user hits play.
            suspectURI = nil
            contextExhausted = false
            return false
        }
        guard isEnabled, status.isAudible else { return false }
        suspectURI = nil
        contextExhausted = false
        return true
    }
}
