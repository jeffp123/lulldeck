import Foundation

/// An entry of `GET /me/tracks`.
nonisolated struct SavedTrack: Decodable, Sendable {
    let addedAt: String?
    let track: Track?
}

/// An entry of `GET /me/albums`. The album object is full; only the summary fields are kept.
nonisolated struct SavedAlbum: Decodable, Sendable {
    let addedAt: String?
    let album: AlbumSummary?
}

/// Cursor-paged list, used by `GET /me/following` (`{"artists": {items, next, cursors: {after}}}`).
nonisolated struct CursorPage<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: LossyList<Item>
    let next: URL?
    let total: Int?
    let cursors: Cursors?

    struct Cursors: Decodable, Sendable {
        let after: String?
    }

    var after: String? { next == nil ? nil : cursors?.after }
}

nonisolated struct FollowedArtists: Decodable, Sendable {
    let artists: CursorPage<Artist>
}

/// `{"snapshot_id": "..."}` from playlist edits.
nonisolated struct PlaylistSnapshot: Decodable, Sendable {
    let snapshotId: String
}
