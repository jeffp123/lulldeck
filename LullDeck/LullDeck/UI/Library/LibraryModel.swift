import Foundation
import Observation

/// Your playlists (for the sidebar and "Add to Playlist") and what's in your library (hearts).
@Observable
final class LibraryModel {
    private(set) var playlists: [PlaylistSummary] = []
    private(set) var playlistsLoaded = false
    /// Bumped after any library change, so library pages know to reload.
    private(set) var version = 0

    /// Known saved/not-saved state by URI. Missing means not checked yet.
    private var saved: [String: Bool] = [:]

    @ObservationIgnored private let api: WebAPIClient
    @ObservationIgnored private var pendingChecks: Set<String> = []
    @ObservationIgnored var userID: () -> String? = { nil }

    init(api: WebAPIClient) {
        self.api = api
    }

    // MARK: Playlists

    func loadPlaylists() async {
        do {
            playlists = try await api.allMyPlaylists()
            playlistsLoaded = true
        } catch {
            playlistsLoaded = true
        }
    }

    /// Playlists you can add to and edit: your own and collaborative ones.
    var editablePlaylists: [PlaylistSummary] {
        playlists.filter(canEdit)
    }

    func canEdit(_ playlist: PlaylistSummary) -> Bool {
        playlist.owner.id == userID() || playlist.collaborative == true
    }

    func isOwned(_ playlist: PlaylistSummary) -> Bool {
        playlist.owner.id == userID()
    }

    func createPlaylist(name: String, description: String, isPublic: Bool, adding uris: [String]) async throws -> PlaylistSummary {
        let playlist = try await api.createPlaylist(name: name, description: description, isPublic: isPublic)
        if !uris.isEmpty {
            try await api.addToPlaylist(id: playlist.id, uris: uris)
        }
        await loadPlaylists()
        return playlist
    }

    func updatePlaylist(_ playlist: PlaylistSummary, name: String, description: String, isPublic: Bool) async throws {
        try await api.updatePlaylist(id: playlist.id, name: name, description: description, isPublic: isPublic)
        await loadPlaylists()
        version += 1
    }

    /// Deletes a playlist you own, or stops following someone else's.
    func removePlaylist(_ playlist: PlaylistSummary) async throws {
        try await api.removeFromLibrary([playlist.uri])
        playlists.removeAll { $0.id == playlist.id }
    }

    func add(_ uris: [String], to playlist: PlaylistSummary) async throws {
        try await api.addToPlaylist(id: playlist.id, uris: uris)
        version += 1
        await loadPlaylists()
    }

    // MARK: Saved state

    func isSaved(_ uri: String) -> Bool? {
        saved[uri]
    }

    /// Looks up saved state for URIs not checked yet (in batches of 40).
    func checkSaved(_ uris: [String]) async {
        let unknown = Array(Set(uris).subtracting(saved.keys).subtracting(pendingChecks))
        guard !unknown.isEmpty else { return }
        pendingChecks.formUnion(unknown)
        defer { pendingChecks.subtract(unknown) }
        if let result = try? await api.libraryContains(unknown) {
            saved.merge(result) { _, new in new }
        }
    }

    /// Hearts or un-hearts a track or album, follows or unfollows an artist. Updates at once and
    /// rolls back if Spotify refuses.
    func toggleSaved(_ uri: String) async throws {
        let wasSaved = saved[uri] ?? false
        saved[uri] = !wasSaved
        do {
            if wasSaved {
                try await api.removeFromLibrary([uri])
            } else {
                try await api.saveToLibrary([uri])
            }
            version += 1
        } catch {
            saved[uri] = wasSaved
            throw error
        }
    }

    /// Records what a library page already proves (everything listed there is saved).
    func noteSaved(_ uris: [String]) {
        for uri in uris { saved[uri] = true }
    }

    /// Disconnect.
    func reset() {
        playlists = []
        playlistsLoaded = false
        saved = [:]
        version += 1
    }
}
