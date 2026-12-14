import Foundation
import Observation

/// Search state: the query, the scope chips, results by type and paging (10 per page).
@Observable
final class SearchModel {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "All", tracks = "Tracks", albums = "Albums", artists = "Artists", playlists = "Playlists"
        var id: Self { self }

        var types: [WebAPIClient.SearchType] {
            switch self {
            case .all: WebAPIClient.SearchType.allCases
            case .tracks: [.track]
            case .albums: [.album]
            case .artists: [.artist]
            case .playlists: [.playlist]
            }
        }
    }

    var query = "" {
        didSet { if query != oldValue { scheduleSearch() } }
    }
    var scope: Scope = .all {
        didSet { if scope != oldValue { search(after: .zero) } }
    }

    private(set) var tracks: [Track] = []
    private(set) var albums: [AlbumSummary] = []
    private(set) var artists: [Artist] = []
    private(set) var playlists: [PlaylistSummary] = []
    private(set) var canLoadMore = false
    private(set) var isLoading = false
    private(set) var error: String?
    /// The query the current results belong to.
    private(set) var resultsQuery = ""

    @ObservationIgnored private let api: WebAPIClient
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var nextOffset = 0

    init(api: WebAPIClient) {
        self.api = api
    }

    /// A pasted Spotify link or URI, offered as "Play" or "Open" above the results.
    var pastedURI: String? {
        ContentLink.uri(from: query)
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool {
        tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty
    }

    /// Fetches the next 10 of the current scope (not available in "All").
    func loadMore() {
        guard canLoadMore, !isLoading, scope != .all else { return }
        let query = resultsQuery
        let offset = nextOffset
        searchTask = Task { await fetch(query: query, offset: offset, replacing: false) }
    }

    /// Debounce typing by 250 ms to spare the API quota.
    private func scheduleSearch() {
        search(after: .milliseconds(250))
    }

    private func search(after delay: Duration) {
        searchTask?.cancel()
        let query = trimmedQuery
        guard !query.isEmpty, pastedURI == nil else {
            clear()
            return
        }
        searchTask = Task {
            if delay > .zero {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
            }
            await fetch(query: query, offset: 0, replacing: true)
        }
    }

    private func fetch(query: String, offset: Int, replacing: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let results = try await api.search(query, types: scope.types, offset: offset)
            guard !Task.isCancelled else { return }
            if replacing { clearResults() }
            resultsQuery = query
            tracks = Self.appendingUnique(tracks, results.tracks?.items ?? [], by: \.uri)
            albums = Self.appendingUnique(albums, results.albums?.items ?? [], by: \.id)
            artists = Self.appendingUnique(artists, results.artists?.items ?? [], by: \.id)
            playlists = Self.appendingUnique(playlists, results.playlists?.items ?? [], by: \.id)
            let page: (hasMore: Bool, offset: Int, limit: Int)? = switch scope {
            case .all: nil
            case .tracks: results.tracks.map { ($0.hasMore, $0.offset, $0.limit) }
            case .albums: results.albums.map { ($0.hasMore, $0.offset, $0.limit) }
            case .artists: results.artists.map { ($0.hasMore, $0.offset, $0.limit) }
            case .playlists: results.playlists.map { ($0.hasMore, $0.offset, $0.limit) }
            }
            canLoadMore = page?.hasMore ?? false
            // Null entries still count toward the page, so step by the page size, not the items kept.
            nextOffset = (page?.offset ?? 0) + (page?.limit ?? WebAPIClient.searchPageSize)
            error = nil
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            self.error = AppModel.message(for: error)
        }
    }

    private func clear() {
        clearResults()
        resultsQuery = ""
        error = nil
    }

    private func clearResults() {
        tracks = []
        albums = []
        artists = []
        playlists = []
        canLoadMore = false
        nextOffset = 0
    }

    private static func appendingUnique<T, Key: Hashable>(_ existing: [T], _ new: [T], by key: KeyPath<T, Key>) -> [T] {
        var seen = Set(existing.map { $0[keyPath: key] })
        return existing + new.filter { seen.insert($0[keyPath: key]).inserted }
    }
}
