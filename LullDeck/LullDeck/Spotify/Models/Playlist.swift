import Foundation

nonisolated struct PlaylistOwner: Decodable, Sendable, Hashable {
    let id: String
    let displayName: String?
}

/// A playlist as listed by search or `GET /me/playlists`.
nonisolated struct PlaylistSummary: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let uri: String
    let description: String?
    let owner: PlaylistOwner
    let images: [CoverImage]?
    let isPublic: Bool?
    let collaborative: Bool?
    let snapshotId: String?
    /// Number of entries. February 2026 renamed `tracks {total}` to `items {total}`; both are read.
    let itemCount: Int?
    let externalUrls: ExternalURLs?

    // Keys are camelCase because the decoder converts from snake_case first.
    enum CodingKeys: String, CodingKey {
        case id, name, uri, description, owner, images, collaborative, snapshotId, externalUrls, items, tracks
        case isPublic = "public"
    }

    private struct CountRef: Decodable { let total: Int? }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        uri = try container.decode(String.self, forKey: .uri)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        owner = try container.decode(PlaylistOwner.self, forKey: .owner)
        images = try container.decodeIfPresent([CoverImage].self, forKey: .images)
        isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic)
        collaborative = try container.decodeIfPresent(Bool.self, forKey: .collaborative)
        snapshotId = try container.decodeIfPresent(String.self, forKey: .snapshotId)
        externalUrls = try container.decodeIfPresent(ExternalURLs.self, forKey: .externalUrls)
        // A full playlist embeds a whole page under `items`; it still has `total`, so CountRef fits both.
        let newCount = try? container.decodeIfPresent(CountRef.self, forKey: .items)
        let legacyCount = try? container.decodeIfPresent(CountRef.self, forKey: .tracks)
        itemCount = (newCount ?? legacyCount)?.total
    }
}

/// One entry of `GET /playlists/{id}/items`. The track is under `item` (new) or `track` (legacy).
/// `track` is nil for entries LullDeck doesn't play (episodes) or that Spotify returns empty.
nonisolated struct PlaylistItem: Decodable, Sendable, Hashable {
    let addedAt: Date?
    let isLocal: Bool?
    let track: Track?

    enum CodingKeys: String, CodingKey {
        case addedAt, isLocal, item, track
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocal)
        let stamp = try container.decodeIfPresent(String.self, forKey: .addedAt)
        addedAt = stamp.flatMap { try? Date($0, strategy: .iso8601) }
        track = (try? container.decodeIfPresent(Track.self, forKey: .item))
            ?? (try? container.decodeIfPresent(Track.self, forKey: .track))
    }
}
