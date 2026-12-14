import Foundation

nonisolated enum PlaybackStatus: String, Sendable {
    case idle, playing, paused, buffering

    /// Playing or about to: the states in which sound is (or will be) coming out.
    var isAudible: Bool { self == .playing || self == .buffering }
}

nonisolated enum RepeatMode: String, Sendable, CaseIterable {
    case off, context, track
}

/// Something that can play: a track (or episode) with the metadata attribution needs.
nonisolated struct PlayableItem: Sendable, Hashable {
    struct Creator: Sendable, Hashable {
        let uri: String
        let name: String
    }

    let uri: String
    let name: String
    let creators: [Creator]
    let albumName: String?
    let albumURI: String?
    /// Cover art by Soloist size name: `small`, `default`, `large`, `xlarge`.
    let covers: [String: URL]
    let durationMs: Int?

    var artistNames: String {
        creators.map(\.name).joined(separator: ", ")
    }

    /// The largest cover available, falling back through the smaller sizes.
    var largestCover: URL? {
        covers["xlarge"] ?? covers["large"] ?? covers["default"] ?? covers["small"]
    }
}

/// The album, playlist or collection that playback runs through.
nonisolated struct PlaybackContext: Sendable, Hashable {
    let uri: String
    let entityType: String?
    let name: String?
}

/// A position anchor. Soloist only sends one when it changes, so the UI interpolates.
nonisolated struct PlaybackPosition: Sendable, Hashable {
    let positionMs: Int
    /// 1 while advancing, 0 when stopped.
    let speed: Double
    /// When LullDeck received the anchor (local clock).
    let receivedAt: Date

    static let zero = PlaybackPosition(positionMs: 0, speed: 0, receivedAt: .distantPast)

    func positionMs(at now: Date) -> Int {
        guard speed > 0 else { return positionMs }
        return positionMs + Int(now.timeIntervalSince(receivedAt) * 1000 * speed)
    }
}

nonisolated enum QueueSource: String, Sendable {
    case context, queue, autoplay, unknown
}

nonisolated struct QueueEntry: Sendable, Hashable, Identifiable {
    let uid: String
    let source: QueueSource
    let item: PlayableItem

    var id: String { uid }
}

/// Everything the UI shows about playback.
nonisolated struct PlaybackState: Sendable, Equatable {
    var status: PlaybackStatus = .idle
    var item: PlayableItem?
    var context: PlaybackContext?
    var position: PlaybackPosition = .zero
    var volume: Int = 40
    var isActiveDevice = false
    var shuffle = false
    var repeatMode: RepeatMode = .off
}
