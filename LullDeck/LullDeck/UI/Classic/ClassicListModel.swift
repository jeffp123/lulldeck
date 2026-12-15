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

        /// Playlists match by ID, so a renamed playlist is still the same source.
        static func == (lhs: Source, rhs: Source) -> Bool {
            switch (lhs, rhs) {
            case (.queue, .queue), (.likedSongs, .likedSongs): true
            case (.playlist(let a, _), .playlist(let b, _)): a == b
            case (.search(let a), .search(let b)): a == b
            default: false
            }
        }

        func hash(into hasher: inout Hasher) {
            switch self {
            case .queue: hasher.combine(0)
            case .likedSongs: hasher.combine(1)
            case .playlist(let id, _): hasher.combine(2); hasher.combine(id)
            case .search(let query): hasher.combine(3); hasher.combine(query)
            }
        }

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

    /// Caps paging so a huge library stays responsive (50 liked songs or 100 playlist entries a page).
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

    /// Switches the list. The old rows go at once, so nothing from the previous source is ever
    /// shown (or played) under the new one's name.
    func show(_ source: Source, model: AppModel) {
        select(source)
        reload(model: model)
    }

    /// Switches the source without loading it. `remembering` is off in tests.
    func select(_ source: Source, remembering: Bool = true) {
        self.source = source
        selection = nil
        loaded = []
        if remembering { remember(source) }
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

    /// Loads the current source again (sign-in, a library change, the queue moving on).
    func reload(model: AppModel) {
        load(pagesFrom: Self.pageLoader(api: model.api))
        if source == .queue {
            Task { try? await model.engine.refreshQueue() }
        }
    }

    // MARK: Loading

    /// One page of a source: its tracks and where the next page starts, if there is one.
    struct PageResult {
        let tracks: [Track]
        let next: Int?
    }

    typealias PageLoader = (Source, Int) async throws -> PageResult

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// Loads the current source page by page and shows each page as it arrives. A newer load
    /// cancels this one, and anything an older load returns late is dropped.
    func load(pagesFrom loadPage: @escaping PageLoader) {
        loadTask?.cancel()
        generation += 1
        let generation = generation
        let source = source
        error = nil
        guard source != .queue else {
            loaded = []
            isLoading = false
            return
        }
        isLoading = true
        loadTask = Task {
            var offset = 0
            var firstPage = true
            do {
                for _ in 0..<Self.maxPages {
                    let page = try await loadPage(source, offset)
                    guard generation == self.generation else { return }
                    // The first page replaces whatever was there (a refresh keeps rows until then).
                    let rows = Self.rows(from: page.tracks, startingAt: firstPage ? 0 : loaded.count)
                    loaded = firstPage ? rows : loaded + rows
                    firstPage = false
                    guard let next = page.next, next > offset else { break }
                    offset = next
                }
            } catch {
                guard generation == self.generation else { return }
                if firstPage { loaded = [] }
                self.error = Self.message(for: error, source: source)
            }
            if generation == self.generation { isLoading = false }
        }
    }

    /// Reads pages from the Web API: 50 liked songs or 100 playlist entries at a time; search is
    /// one page of tracks.
    static func pageLoader(api: WebAPIClient) -> PageLoader {
        { source, offset in
            switch source {
            case .queue:
                return PageResult(tracks: [], next: nil)
            case .search(let query):
                let results = try await api.search(query, types: [.track])
                return PageResult(tracks: results.tracks?.items ?? [], next: nil)
            case .likedSongs:
                let page = try await api.savedTracks(offset: offset)
                return PageResult(tracks: page.items.compactMap(\.track), next: page.hasMore ? page.offset + page.limit : nil)
            case .playlist(let id, _):
                let page = try await api.playlistItems(id: id, offset: offset)
                return PageResult(tracks: page.items.compactMap(\.track), next: page.hasMore ? page.offset + page.limit : nil)
            }
        }
    }

    private static func message(for error: any Error, source: Source) -> String {
        if case .playlist = source, case WebAPIError.http(let status, _) = error, status == 403 || status == 404 {
            return "Spotify doesn't share this playlist's tracks with apps like LullDeck."
        }
        return AppModel.message(for: error)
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

    /// Rows for tracks. A playlist can hold a track twice, so rows are told apart by position.
    static func rows(from tracks: [Track], startingAt start: Int = 0) -> [Row] {
        tracks.enumerated().map { index, track in
            Row(id: "\(start + index):\(track.uri)", uri: track.uri, title: track.name,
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
