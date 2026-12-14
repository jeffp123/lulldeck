import Foundation
import Observation

/// What the Classic playlist panel lists: the queue, Liked Songs, one of your playlists, or
/// FIND results. Remembers the source between launches.
@Observable
final class ClassicListModel {
    enum Source: Hashable {
        case queue
        case likedSongs
        case playlist(id: String, name: String)
        case search(String)

        var title: String {
            switch self {
            case .queue: "Queue"
            case .likedSongs: "Liked Songs"
            case .playlist(_, let name): name
            case .search(let query): "Find: \(query)"
            }
        }
    }

    /// One line of the list.
    struct Row: Identifiable, Hashable {
        let id: String
        let uri: String
        let title: String
        let artists: String
        let durationMs: Int?
    }

    private(set) var source: Source
    /// Rows loaded from the Web API (everything but the queue, which comes from the player).
    private(set) var loaded: [Row] = []
    private(set) var isLoading = false
    private(set) var error: String?
    var selection: Row.ID?

    /// Caps paging so a huge library stays responsive (50 per page).
    static let maxPages = 20

    private enum Keys {
        static let source = "classicListSource"
        static let playlistID = "classicListPlaylistID"
        static let playlistName = "classicListPlaylistName"
    }

    init() {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: Keys.source) {
        case "queue": source = .queue
        case "playlist":
            if let id = defaults.string(forKey: Keys.playlistID) {
                source = .playlist(id: id, name: defaults.string(forKey: Keys.playlistName) ?? "Playlist")
            } else {
                source = .likedSongs
            }
        default: source = .likedSongs
        }
    }

    func show(_ source: Source, model: AppModel) async {
        self.source = source
        selection = nil
        remember(source)
        await reload(model: model)
    }

    /// The rows to draw: live from the player for the queue, otherwise what was loaded.
    func rows(model: AppModel) -> [Row] {
        guard source == .queue else { return loaded }
        // Up next as the player tells it, never autoplay (LullDeck doesn't recommend).
        return model.engine.upcoming
            .filter { $0.source == .queue || $0.source == .context }
            .map { Row(id: $0.uid, uri: $0.item.uri, title: $0.item.name,
                       artists: $0.item.artistNames, durationMs: $0.item.durationMs) }
    }

    func reload(model: AppModel) async {
        let source = source
        error = nil
        if source == .queue {
            loaded = []
            try? await model.engine.refreshQueue()
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let tracks = try await Self.fetch(source, api: model.api)
            guard source == self.source else { return }
            loaded = Self.rows(from: tracks)
        } catch {
            guard source == self.source else { return }
            loaded = []
            self.error = error.localizedDescription
        }
    }

    /// Plays a row in its context, so the rest of the list follows.
    func play(_ row: Row, model: AppModel) {
        let engine = model.engine
        switch source {
        case .likedSongs:
            if let account = model.account {
                let collection = "spotify:user:\(account.id):collection"
                model.perform { try await engine.play(contextURI: collection, startingAt: row.uri) }
            } else {
                model.perform { try await engine.play(uri: row.uri) }
            }
        case .playlist(let id, _):
            model.perform { try await engine.play(contextURI: "spotify:playlist:\(id)", startingAt: row.uri) }
        case .search:
            model.perform { try await engine.play(uri: row.uri) }
        case .queue:
            // Jumping within the queue only works through the album or playlist that's playing.
            guard let context = engine.state.context?.uri, !context.isEmpty else { return }
            model.perform { try await engine.play(contextURI: context, startingAt: row.uri) }
        }
    }

    /// -REM removes from Liked Songs or from a playlist you can edit.
    func canRemove(model: AppModel) -> Bool {
        switch source {
        case .likedSongs: true
        case .playlist(let id, _): model.library.playlists.first { $0.id == id }.map(model.library.canEdit) ?? false
        case .queue, .search: false
        }
    }

    func remove(_ row: Row, model: AppModel) async throws {
        switch source {
        case .likedSongs:
            model.library.noteSaved([row.uri])
            try await model.library.toggleSaved(row.uri)
        case .playlist(let id, _):
            let snapshot = model.library.playlists.first { $0.id == id }?.snapshotId
            _ = try await model.api.removeFromPlaylist(id: id, uris: [row.uri], snapshotID: snapshot)
        case .queue, .search:
            return
        }
        loaded.removeAll { $0.uri == row.uri }
        if selection == row.id { selection = nil }
    }

    // MARK: Loading

    private static func fetch(_ source: Source, api: WebAPIClient) async throws -> [Track] {
        switch source {
        case .queue:
            return []
        case .search(let query):
            let results = try await api.search(query, types: [.track])
            return results.tracks?.items ?? []
        case .likedSongs:
            return try await pages { try await api.savedTracks(offset: $0) }.compactMap(\.track)
        case .playlist(let id, _):
            return try await pages { try await api.playlistItems(id: id, offset: $0) }.compactMap(\.track)
        }
    }

    private static func pages<Item>(_ load: (Int) async throws -> Page<Item>) async throws -> [Item] {
        var items: [Item] = []
        var offset = 0
        for _ in 0..<maxPages {
            let page = try await load(offset)
            items += page.items
            offset = page.offset + page.limit
            guard page.hasMore, page.limit > 0 else { break }
        }
        return items
    }

    /// Rows for tracks. A playlist can hold a track twice, so rows are told apart by position.
    static func rows(from tracks: [Track]) -> [Row] {
        tracks.enumerated().map { index, track in
            Row(id: "\(index):\(track.uri)", uri: track.uri, title: track.name,
                artists: track.artistNames, durationMs: track.durationMs)
        }
    }

    private func remember(_ source: Source) {
        let defaults = UserDefaults.standard
        switch source {
        case .queue: defaults.set("queue", forKey: Keys.source)
        case .likedSongs: defaults.set("likedSongs", forKey: Keys.source)
        case .playlist(let id, let name):
            defaults.set("playlist", forKey: Keys.source)
            defaults.set(id, forKey: Keys.playlistID)
            defaults.set(name, forKey: Keys.playlistName)
        case .search:
            break   // FIND results aren't worth restoring; the last real source is.
        }
    }
}
