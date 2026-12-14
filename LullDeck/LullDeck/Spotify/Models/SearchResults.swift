import Foundation

/// `GET /search`. Each section is present only if its type was requested. At most 10 per page.
nonisolated struct SearchResults: Decodable, Sendable {
    let tracks: Page<Track>?
    let albums: Page<AlbumSummary>?
    let artists: Page<Artist>?
    let playlists: Page<PlaylistSummary>?
}
