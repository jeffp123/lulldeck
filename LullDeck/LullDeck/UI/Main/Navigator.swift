import Foundation
import Observation

/// A page the detail column can push.
nonisolated enum Route: Hashable, Sendable {
    case album(id: String)
    case artist(id: String)
    case playlist(id: String)

    /// The page for a Spotify URI, if LullDeck has one.
    init?(uri: String) {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return nil }
        let id = String(parts[2])
        switch parts[1] {
        case "album": self = .album(id: id)
        case "artist": self = .artist(id: id)
        case "playlist": self = .playlist(id: id)
        default: return nil
        }
    }
}

/// The sidebar's places.
nonisolated enum SidebarItem: Hashable, Sendable {
    case search
    case likedSongs
    case savedAlbums
    case followedArtists
    case playlist(id: String)
}

/// Where the main window is: sidebar selection plus the pushed pages.
@Observable
final class Navigator {
    var sidebar: SidebarItem? = .search {
        didSet { if sidebar != oldValue { path = [] } }
    }
    var path: [Route] = []
    /// Bumped to ask the search field to take focus (⌘F).
    private(set) var searchFocusRequest = 0

    func open(_ route: Route) {
        guard path.last != route else { return }
        path.append(route)
    }

    func open(uri: String) {
        if let route = Route(uri: uri) { open(route) }
    }

    func focusSearch() {
        sidebar = .search
        path = []
        searchFocusRequest += 1
    }
}
