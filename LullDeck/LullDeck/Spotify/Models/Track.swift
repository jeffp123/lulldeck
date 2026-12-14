import Foundation

/// A track. `id` is nil for local files, so lists should identify tracks by `uri`.
nonisolated struct Track: Decodable, Sendable, Hashable {
    let id: String?
    let name: String
    let uri: String
    let durationMs: Int
    let explicit: Bool?
    let isPlayable: Bool?
    let isLocal: Bool?
    let trackNumber: Int?
    let discNumber: Int?
    let artists: [ArtistSummary]
    /// Absent on album track listings, where the album is the parent.
    let album: AlbumSummary?
    let externalUrls: ExternalURLs?

    /// "Boards of Canada, Aphex Twin"
    var artistNames: String {
        artists.map(\.name).joined(separator: ", ")
    }
}
