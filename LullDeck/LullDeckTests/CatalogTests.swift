import Foundation
import Testing
@testable import LullDeck

@Suite("Catalog")
struct CatalogTests {
    @Test func discographyPagesByTenInParallelAndKeepsOrder() async throws {
        let transport = RoutedTransport { url in
            let offset = Int(url.value("offset") ?? "0") ?? 0
            #expect(url.value("limit") == "10")
            let items = (offset..<min(offset + 10, 23)).map { Fixtures.albumJSON($0) }.joined(separator: ",")
            return .ok(#"{"items": [\#(items)], "total": 23, "limit": 10, "offset": \#(offset), "next": null}"#)
        }
        let albums = try await Fixtures.client(transport).artistAlbums(id: "a1")
        #expect(albums.map(\.id) == (0..<23).map { "al\($0)" })
        #expect(transport.urls.count == 3)
    }

    @Test func discographyStopsAtTheCap() async throws {
        let transport = RoutedTransport { url in
            let offset = Int(url.value("offset") ?? "0") ?? 0
            let items = (offset..<offset + 10).map { Fixtures.albumJSON($0) }.joined(separator: ",")
            return .ok(#"{"items": [\#(items)], "total": 500, "limit": 10, "offset": \#(offset)}"#)
        }
        let albums = try await Fixtures.client(transport).artistAlbums(id: "a1", cap: 30)
        #expect(albums.count == 30)
    }

    @Test func albumLoadsEveryTrackPage() async throws {
        let transport = RoutedTransport { url in
            if url.path.hasSuffix("/tracks") {
                let items = (50..<60).map(Fixtures.trackJSON).joined(separator: ",")
                return .ok(#"{"items": [\#(items)], "total": 60, "limit": 50, "offset": 50, "next": null}"#)
            }
            let items = (0..<50).map(Fixtures.trackJSON).joined(separator: ",")
            return .ok("""
                {"id": "al1", "name": "Long", "uri": "spotify:album:al1", "album_type": "album", "artists": [],
                 "copyrights": [{"text": "© 1998 Warp", "type": "C"}],
                 "tracks": {"items": [\(items)], "total": 60, "limit": 50, "offset": 0,
                            "next": "https://api.spotify.com/v1/albums/al1/tracks?offset=50"}}
                """)
        }
        let client = Fixtures.client(transport)
        let album = try await client.album(id: "al1")
        let tracks = try await client.allTracks(of: album)
        #expect(tracks.count == 60)
        #expect(tracks.last?.uri == "spotify:track:t59")
        #expect(album.copyrights?.first?.text == "© 1998 Warp")
    }

    @Test func catalogResponsesAreCached() async throws {
        let transport = RoutedTransport { _ in .ok(#"{"id": "a1", "name": "Artist", "uri": "spotify:artist:a1"}"#) }
        let client = Fixtures.client(transport)
        _ = try await client.artist(id: "a1")
        _ = try await client.artist(id: "a1")
        #expect(transport.urls.count == 1)
        await client.clearCache()
        _ = try await client.artist(id: "a1")
        #expect(transport.urls.count == 2)
    }

    @Test func responseCacheExpires() async {
        let cache = ResponseCache(lifetime: .milliseconds(1), capacity: 10)
        await cache.store(Data("x".utf8), for: "k")
        try? await Task.sleep(for: .milliseconds(20))
        #expect(await cache.data(for: "k") == nil)
    }

    @Test func startPlaybackTargetsTheNamedDevice() async throws {
        let transport = RoutedTransport { url in
            if url.path.hasSuffix("/devices") {
                return .ok(#"{"devices": [{"id": "phone", "name": "Phone", "type": "Smartphone", "is_active": true},{"id": "dev1", "name": "LullDeck", "type": "Speaker", "is_active": false}]}"#)
            }
            #expect(url.value("device_id") == "dev1")
            return .status(204, body: "")
        }
        try await Fixtures.client(transport).startPlayback(onDeviceNamed: "LullDeck",
                                                           contextURI: "spotify:album:al1", offsetURI: "spotify:track:t3")
        #expect(transport.urls.last?.path == "/v1/me/player/play")
    }
}

@Suite("Search paging")
@MainActor
struct SearchModelTests {
    @Test func loadMoreStepsByPageSizeEvenWhenEntriesWereNull() async throws {
        let transport = RoutedTransport { url in
            let offset = Int(url.value("offset") ?? "0") ?? 0
            // First page: 10 slots, 3 of them null.
            let items = offset == 0
                ? (0..<7).map(Fixtures.trackJSON).joined(separator: ",") + ",null,null,null"
                : (10..<12).map(Fixtures.trackJSON).joined(separator: ",")
            let next = offset == 0 ? #""https://api.spotify.com/v1/search?offset=10""# : "null"
            return .ok(#"{"tracks": {"items": [\#(items)], "total": 12, "limit": 10, "offset": \#(offset), "next": \#(next)}}"#)
        }
        let search = SearchModel(api: Fixtures.client(transport))
        search.scope = .tracks
        search.query = "warp"
        try await waitUntil { search.tracks.count == 7 }
        #expect(search.canLoadMore)
        search.loadMore()
        try await waitUntil { search.tracks.count == 9 }
        #expect(transport.urls.last.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.value("offset") } == "10")
        #expect(!search.canLoadMore)
    }

    @Test func pastedLinksDontSearch() async throws {
        let transport = RoutedTransport { _ in .ok("{}") }
        let search = SearchModel(api: Fixtures.client(transport))
        search.query = "https://open.spotify.com/album/4abc?si=1"
        try await Task.sleep(for: .milliseconds(400))
        #expect(search.pastedURI == "spotify:album:4abc")
        #expect(transport.urls.isEmpty)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition())
    }
}

@Suite("Navigation and formatting")
@MainActor
struct NavigationFormattingTests {
    @Test func routesFromURIs() {
        #expect(Route(uri: "spotify:album:al1") == .album(id: "al1"))
        #expect(Route(uri: "spotify:artist:a1") == .artist(id: "a1"))
        #expect(Route(uri: "spotify:playlist:p1") == .playlist(id: "p1"))
        #expect(Route(uri: "spotify:track:t1") == nil)
    }

    @Test func durations() {
        #expect(Formatting.duration(ms: 151_000) == "2:31")
        #expect(Formatting.duration(ms: 3_751_000) == "1:02:31")
        #expect(Formatting.totalLength(ms: 4_320_000) == "1 hr 12 min")
        #expect(Formatting.totalLength(ms: 2_880_000) == "48 min")
    }

    @Test func playlistDescriptionsLoseTheirHTML() {
        #expect(Formatting.plainText(fromHTML: #"Calm &amp; quiet. <a href="spotify:playlist:x">More</a> here"#)
                == "Calm & quiet. More here")
    }
}
