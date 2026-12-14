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
