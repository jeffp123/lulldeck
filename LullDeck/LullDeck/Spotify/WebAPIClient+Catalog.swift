import Foundation

/// Search and catalog reads (Phase 2).
extension WebAPIClient {
    nonisolated enum SearchType: String, Sendable, CaseIterable {
        case track, album, artist, playlist
    }

    /// Search returns at most 10 items per type per page (February 2026); page with `offset`.
    static let searchPageSize = 10

    func search(_ query: String, types: [SearchType], offset: Int = 0) async throws -> SearchResults {
        try await get("/search", query: [
            "q": query,
            "type": types.map(\.rawValue).joined(separator: ","),
            "limit": String(Self.searchPageSize),
            "offset": String(offset),
        ])
    }

    func album(id: String) async throws -> Album {
        try await get("/albums/\(id)", cached: true)
    }

    func albumTracks(id: String, offset: Int) async throws -> Page<Track> {
        try await get("/albums/\(id)/tracks", query: ["limit": "50", "offset": String(offset)], cached: true)
    }

    /// The album's tracks beyond the first page embedded in `GET /albums/{id}`.
    func allTracks(of album: Album) async throws -> [Track] {
        var tracks = album.tracks.items
        var page = album.tracks
        while page.hasMore {
            page = try await albumTracks(id: album.id, offset: page.offset + page.limit)
            tracks += page.items
        }
        return tracks
    }

    func artist(id: String) async throws -> Artist {
        try await get("/artists/\(id)", cached: true)
    }

    /// `GET /artists/{id}/albums` accepts at most 10 per page (verified Dec 14, 2026: 11 or more
    /// returns 400 "Invalid limit", although the migration guide doesn't say so).
    static let artistAlbumsPageSize = 10

    /// The discography, up to `cap` releases: the first page, then the rest in parallel.
    /// `album_group` is gone, so callers group by `albumType`.
    func artistAlbums(id: String, cap: Int = 200) async throws -> [AlbumSummary] {
        let size = Self.artistAlbumsPageSize
        func page(_ offset: Int) async throws -> Page<AlbumSummary> {
            try await get("/artists/\(id)/albums",
                          query: ["include_groups": "album,single,compilation",
                                  "limit": String(size), "offset": String(offset)],
                          cached: true)
        }
        let first = try await page(0)
        let total = min(first.total, cap)
        let offsets = Array(stride(from: size, to: total, by: size))
        let rest = try await withThrowingTaskGroup(of: (Int, [AlbumSummary]).self) { group in
            for offset in offsets {
                group.addTask { (offset, try await page(offset).items) }
            }
            var pages: [Int: [AlbumSummary]] = [:]
            for try await (offset, items) in group { pages[offset] = items }
            return offsets.flatMap { pages[$0] ?? [] }
        }
        return first.items + rest
    }

    func playlist(id: String) async throws -> PlaylistSummary {
        try await get("/playlists/\(id)")
    }

    func playlistItems(id: String, offset: Int) async throws -> Page<PlaylistItem> {
        try await get("/playlists/\(id)/items", query: ["limit": "100", "offset": String(offset)])
    }

    // MARK: Player

    func devices() async throws -> [Device] {
        try await get("/me/player/devices", as: DeviceList.self).devices.elements
    }

    /// Starts `contextURI` at `offsetURI` on the named device. Soloist's own `play` has no offset,
    /// so this is how an album or playlist starts from the track the user picked.
    func startPlayback(onDeviceNamed name: String, contextURI: String, offsetURI: String) async throws {
        var device: Device?
        // Soloist registers with Spotify a moment after `activate`.
        for attempt in 0..<4 {
            device = try await devices().first { $0.name == name && $0.id != nil }
            if device != nil { break }
            if attempt < 3 { try await Task.sleep(for: .milliseconds(500)) }
        }
        guard let id = device?.id else {
            throw WebAPIError.http(status: 404, message: "\(name) isn't listed among your Spotify devices yet.")
        }
        struct Body: Encodable, Sendable {
            struct Offset: Encodable, Sendable { let uri: String }
            let context_uri: String
            let offset: Offset
        }
        try await send("PUT", "/me/player/play", query: ["device_id": id],
                       body: Body(context_uri: contextURI, offset: .init(uri: offsetURI)))
    }
}
