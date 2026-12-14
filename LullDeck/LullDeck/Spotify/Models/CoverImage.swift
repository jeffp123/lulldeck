import Foundation

/// An image object (cover art, artist photo). Spotify lists them largest first.
nonisolated struct CoverImage: Decodable, Sendable, Hashable {
    let url: URL
    let width: Int?
    let height: Int?
}

/// `external_urls`: the link back to Spotify that attribution requires ("Open in Spotify").
nonisolated struct ExternalURLs: Decodable, Sendable, Hashable {
    let spotify: URL?
}

extension Array where Element == CoverImage {
    /// The smallest image at least `points` wide, or the largest available.
    nonisolated func best(forWidth points: Int) -> CoverImage? {
        let sized = sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        return sized.first { ($0.width ?? 0) >= points } ?? sized.last
    }
}
