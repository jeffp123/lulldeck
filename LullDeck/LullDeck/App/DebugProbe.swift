#if DEBUG
import Foundation
import os

/// Debug builds only: live checks of the Web API calls LullDeck depends on, logged at launch.
/// Turn on with `defaults write <bundle id> LullDeckProbe -bool YES`. Prints no secrets.
enum DebugProbe {
    private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "probe")

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "LullDeckProbe") }

    static func run(_ model: AppModel) async {
        let api = model.api
        func note(_ text: String) { log.notice("PROBE \(text, privacy: .public)") }
        do {
            let results = try await api.search("boards of canada", types: [.album, .artist], offset: 0)
            note("search albums=\(results.albums?.items.count ?? -1) artists=\(results.artists?.items.count ?? -1)")
            if let summary = results.albums?.items.first {
                let album = try await api.album(id: summary.id)
                let tracks = try await api.allTracks(of: album)
                note("album '\(album.name)' tracks=\(tracks.count) limit=\(album.tracks.limit) copyrights=\(album.copyrights?.count ?? 0)")
            }
            // Which page sizes each paged endpoint accepts (search dropped to 10 in Feb 2026).
            let artistID = results.artists?.items.first?.id ?? ""
            let albumID = results.albums?.items.first?.id ?? ""
            for (path, query) in [("/artists/\(artistID)/albums", ["include_groups": "album,single,compilation"]),
                                  ("/albums/\(albumID)/tracks", [:]),
                                  ("/me/playlists", [:]), ("/me/tracks", [:]), ("/me/albums", [:]),
                                  ("/me/following", ["type": "artist"])] {
                var accepted: [Int] = []
                for limit in [50, 20, 11, 10] {
                    var q = query
                    q["limit"] = String(limit)
                    if (try? await api.send("GET", path, query: q)) != nil { accepted.append(limit) }
                }
                note("limits \(path.replacingOccurrences(of: artistID, with: "{id}").replacingOccurrences(of: albumID, with: "{id}")) accepted=\(accepted)")
            }
            if let artist = results.artists?.items.first {
                let full = try await api.artist(id: artist.id)
                let albums = try await api.artistAlbums(id: artist.id)
                let groups = Dictionary(grouping: albums) { $0.albumType ?? "nil" }.mapValues(\.count)
                note("artist '\(full.name)' discography=\(albums.count) groups=\(groups)")
            }
            let devices = try await api.devices()
            note("devices \(devices.map { "\($0.name)/\($0.type ?? "?")/active=\($0.isActive ?? false)/id=\($0.id != nil)" })")
        } catch {
            note("ERROR \(error)")
        }
    }
}
#endif
