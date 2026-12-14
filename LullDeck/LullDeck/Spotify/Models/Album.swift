import Foundation

/// An album as it appears in search results, artist discographies and tracks.
/// `label`, `popularity` and `available_markets` were removed in February 2026, so they aren't modeled.
nonisolated struct AlbumSummary: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let uri: String
    /// `album`, `single` or `compilation`; used to group a discography (`album_group` was removed).
    let albumType: String?
    let releaseDate: String?
    let totalTracks: Int?
    let images: [CoverImage]?
    let artists: [ArtistSummary]
    let externalUrls: ExternalURLs?

    /// "1998" from "1998-04-20", "1998-04" or "1998".
    var releaseYear: String? {
        releaseDate.map { String($0.prefix(4)) }
    }
}

/// `GET /albums/{id}`: the summary fields plus the first page of tracks.
nonisolated struct Album: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let uri: String
    let albumType: String?
    let releaseDate: String?
    let totalTracks: Int?
    let images: [CoverImage]?
    let artists: [ArtistSummary]
    let externalUrls: ExternalURLs?
    let copyrights: [Copyright]?
    let tracks: Page<Track>

    struct Copyright: Decodable, Sendable, Hashable {
        let text: String
        let type: String?
    }

    var releaseYear: String? {
        releaseDate.map { String($0.prefix(4)) }
    }

    static func == (lhs: Album, rhs: Album) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
