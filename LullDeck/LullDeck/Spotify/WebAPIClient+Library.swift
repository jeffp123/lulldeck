import Foundation

/// Your library and playlists (Phase 3). Shapes verified against the reference pages, Dec 14, 2026.
extension WebAPIClient {
    /// `/me/library` and `/me/library/contains` take at most 40 URIs per call.
    static let libraryBatchSize = 40
    /// Playlist add and remove take at most 100 items per call.
    static let playlistBatchSize = 100

    // MARK: Library

    func savedTracks(offset: Int) async throws -> Page<SavedTrack> {
        try await get("/me/tracks", query: ["limit": "50", "offset": String(offset)])
    }

    func savedAlbums(offset: Int) async throws -> Page<SavedAlbum> {
        try await get("/me/albums", query: ["limit": "50", "offset": String(offset)])
    }

    func followedArtists(after: String?) async throws -> CursorPage<Artist> {
        var query = ["type": "artist", "limit": "50"]
        if let after { query["after"] = after }
        return try await get("/me/following", query: query, as: FollowedArtists.self).artists
    }

    /// Save tracks, albums, artists (follow) or playlists (follow).
    func saveToLibrary(_ uris: [String]) async throws {
        for batch in uris.chunked(into: Self.libraryBatchSize) {
            try await send("PUT", "/me/library", query: ["uris": batch.joined(separator: ",")])
        }
    }

    /// Remove tracks or albums, unfollow artists, or remove (delete, if yours) playlists.
    func removeFromLibrary(_ uris: [String]) async throws {
        for batch in uris.chunked(into: Self.libraryBatchSize) {
            try await send("DELETE", "/me/library", query: ["uris": batch.joined(separator: ",")])
        }
    }

    /// Which of these URIs are in the library, keyed by URI.
    func libraryContains(_ uris: [String]) async throws -> [String: Bool] {
        var result: [String: Bool] = [:]
        for batch in uris.chunked(into: Self.libraryBatchSize) {
            let flags: [Bool] = try await get("/me/library/contains", query: ["uris": batch.joined(separator: ",")])
            for (uri, saved) in zip(batch, flags) { result[uri] = saved }
        }
        return result
    }

    // MARK: Your playlists

    func myPlaylists(offset: Int) async throws -> Page<PlaylistSummary> {
        try await get("/me/playlists", query: ["limit": "50", "offset": String(offset)])
    }

    func allMyPlaylists(maxPages: Int = 20) async throws -> [PlaylistSummary] {
        var playlists: [PlaylistSummary] = []
        var offset = 0
        for _ in 0..<maxPages {
            let page = try await myPlaylists(offset: offset)
            playlists += page.items
            guard page.hasMore else { break }
            offset = page.offset + page.limit
        }
        return playlists
    }

    private struct PlaylistDetails: Encodable, Sendable {
        let name: String?
        let description: String?
        let `public`: Bool?
    }

    func createPlaylist(name: String, description: String, isPublic: Bool) async throws -> PlaylistSummary {
        let data = try await send("POST", "/me/playlists",
                                  body: PlaylistDetails(name: name, description: description, public: isPublic))
        return try decode(PlaylistSummary.self, data, "/me/playlists")
    }

    func updatePlaylist(id: String, name: String?, description: String?, isPublic: Bool?) async throws {
        try await send("PUT", "/playlists/\(id)",
                       body: PlaylistDetails(name: name, description: description, public: isPublic))
    }

    @discardableResult
    func addToPlaylist(id: String, uris: [String], position: Int? = nil) async throws -> String? {
        struct Body: Encodable, Sendable {
            let uris: [String]
            let position: Int?
        }
        var snapshot: String?
        var insertAt = position
        for batch in uris.chunked(into: Self.playlistBatchSize) {
            let data = try await send("POST", "/playlists/\(id)/items", body: Body(uris: batch, position: insertAt))
            snapshot = (try? decode(PlaylistSnapshot.self, data, "add"))?.snapshotId
            insertAt = insertAt.map { $0 + batch.count }
        }
        return snapshot
    }

    /// Removes every occurrence of each URI.
    @discardableResult
    func removeFromPlaylist(id: String, uris: [String], snapshotID: String?) async throws -> String? {
        struct Body: Encodable, Sendable {
            struct Item: Encodable, Sendable { let uri: String }
            let items: [Item]
            let snapshot_id: String?
        }
        var snapshot = snapshotID
        for batch in uris.chunked(into: Self.playlistBatchSize) {
            let data = try await send("DELETE", "/playlists/\(id)/items",
                                      body: Body(items: batch.map(Body.Item.init), snapshot_id: snapshot))
            snapshot = (try? decode(PlaylistSnapshot.self, data, "remove"))?.snapshotId ?? snapshot
        }
        return snapshot
    }

    /// Moves `length` items starting at `from` to before position `insertBefore` (positions as before the move).
    @discardableResult
    func reorderPlaylist(id: String, from: Int, length: Int = 1, insertBefore: Int,
                         snapshotID: String?) async throws -> String? {
        struct Body: Encodable, Sendable {
            let range_start: Int
            let insert_before: Int
            let range_length: Int
            let snapshot_id: String?
        }
        let data = try await send("PUT", "/playlists/\(id)/items",
                                  body: Body(range_start: from, insert_before: insertBefore,
                                             range_length: length, snapshot_id: snapshotID))
        return (try? decode(PlaylistSnapshot.self, data, "reorder"))?.snapshotId
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data, _ context: String) throws -> T {
        do {
            return try Self.makeDecoder().decode(type, from: data)
        } catch {
            throw WebAPIError.decoding("\(context): \(error)")
        }
    }
}

extension Array {
    nonisolated func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
