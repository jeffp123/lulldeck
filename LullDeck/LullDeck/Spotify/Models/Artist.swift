import Foundation

/// The short artist object embedded in tracks and albums.
nonisolated struct ArtistSummary: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let uri: String
    let externalUrls: ExternalURLs?
}

/// A full artist (search results, artist pages). No popularity or related artists by design.
nonisolated struct Artist: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let uri: String
    let images: [CoverImage]?
    let genres: [String]?
    let externalUrls: ExternalURLs?
}
