import Foundation
import Testing
@testable import LullDeck

@Suite("Library and playlist requests")
struct LibraryRequestTests {
    private func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test func libraryCallsBatchBy40InTheQuery() async throws {
        let transport = RoutedTransport { _ in .ok("") }
        let uris = (0..<85).map { "spotify:track:t\($0)" }
        try await Fixtures.client(transport).saveToLibrary(uris)
        let requests = transport.requests
        #expect(requests.count == 3)
        #expect(requests.allSatisfy { $0.httpMethod == "PUT" && $0.httpBody == nil })
        let first = URLComponents(url: requests[0].url!, resolvingAgainstBaseURL: false)!
        #expect(first.path == "/v1/me/library")
        #expect(first.value("uris")?.split(separator: ",").count == 40)
    }

    @Test func containsMapsAnswersToURIs() async throws {
        let transport = RoutedTransport { url in
            let count = url.value("uris")?.split(separator: ",").count ?? 0
            return .ok("[" + (0..<count).map { $0 % 2 == 0 ? "true" : "false" }.joined(separator: ",") + "]")
        }
        let uris = (0..<45).map { "spotify:track:t\($0)" }
        let saved = try await Fixtures.client(transport).libraryContains(uris)
        #expect(saved.count == 45)
        #expect(saved["spotify:track:t0"] == true)
        #expect(saved["spotify:track:t1"] == false)
        #expect(saved["spotify:track:t40"] == true)  // first of the second batch
    }

    @Test func removeUsesItemsAndSnapshot() async throws {
        let transport = RoutedTransport { _ in .ok(#"{"snapshot_id": "s2"}"#) }
        let snapshot = try await Fixtures.client(transport)
            .removeFromPlaylist(id: "p1", uris: ["spotify:track:a"], snapshotID: "s1")
        #expect(snapshot == "s2")
        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/v1/playlists/p1/items")
        let body = try json(request)
        #expect((body["items"] as? [[String: String]]) == [["uri": "spotify:track:a"]])
        #expect(body["snapshot_id"] as? String == "s1")
        #expect(body["tracks"] == nil)
    }

    @Test func reorderBody() async throws {
        let transport = RoutedTransport { _ in .ok(#"{"snapshot_id": "s3"}"#) }
        try await Fixtures.client(transport).reorderPlaylist(id: "p1", from: 4, length: 2, insertBefore: 0, snapshotID: "s2")
        let body = try json(try #require(transport.requests.first))
        #expect(body["range_start"] as? Int == 4)
        #expect(body["insert_before"] as? Int == 0)
        #expect(body["range_length"] as? Int == 2)
        #expect(body["snapshot_id"] as? String == "s2")
    }

    @Test func addBatchesBy100AndKeepsInsertPosition() async throws {
        let transport = RoutedTransport { _ in .status(201, body: #"{"snapshot_id": "s"}"#) }
        let uris = (0..<150).map { "spotify:track:t\($0)" }
        try await Fixtures.client(transport).addToPlaylist(id: "p1", uris: uris, position: 5)
        let bodies = try transport.requests.map(json)
        #expect(bodies.map { ($0["uris"] as? [String])?.count } == [100, 50])
        #expect(bodies.map { $0["position"] as? Int } == [5, 105])
    }

    @Test func createSendsOnlyGivenFields() async throws {
        let transport = RoutedTransport { _ in
            .status(201, body: #"{"id": "new", "name": "Rain", "uri": "spotify:playlist:new", "owner": {"id": "listener"}, "public": false}"#)
        }
        let playlist = try await Fixtures.client(transport).createPlaylist(name: "Rain", description: "", isPublic: false)
        #expect(playlist.id == "new")
        let request = try #require(transport.requests.first)
        #expect(request.url?.path == "/v1/me/playlists")
        let body = try json(request)
        #expect(body["name"] as? String == "Rain")
        #expect(body["public"] as? Bool == false)
    }

    @Test func followedArtistsCursor() throws {
        let page = try Fixtures.decode(FollowedArtists.self, """
            {"artists": {"items": [{"id": "a1", "name": "A", "uri": "spotify:artist:a1"}, null],
             "next": "https://api.spotify.com/v1/me/following?type=artist&after=a1", "total": 60,
             "cursors": {"after": "a1"}, "limit": 50}}
            """)
        #expect(page.artists.items.elements.count == 1)
        #expect(page.artists.after == "a1")
    }

    @Test func chunking() {
        #expect([1, 2, 3, 4, 5].chunked(into: 2) == [[1, 2], [3, 4], [5]])
        #expect([Int]().chunked(into: 3).isEmpty)
    }
}

@Suite("Library model")
@MainActor
struct LibraryModelTests {
    @Test func toggleRollsBackWhenSpotifyRefuses() async throws {
        let transport = RoutedTransport { url in
            url.path.hasSuffix("/contains") ? .ok("[false]") : .status(403, body: #"{"error": {"status": 403, "message": "nope"}}"#)
        }
        let library = LibraryModel(api: Fixtures.client(transport))
        await library.checkSaved(["spotify:track:t1"])
        #expect(library.isSaved("spotify:track:t1") == false)
        await #expect(throws: WebAPIError.self) { try await library.toggleSaved("spotify:track:t1") }
        #expect(library.isSaved("spotify:track:t1") == false)
    }

    @Test func checkSavedOnlyAsksForUnknownURIs() async throws {
        let transport = RoutedTransport { url in
            let count = url.value("uris")?.split(separator: ",").count ?? 0
            return .ok("[" + Array(repeating: "true", count: count).joined(separator: ",") + "]")
        }
        let library = LibraryModel(api: Fixtures.client(transport))
        library.noteSaved(["spotify:track:known"])
        await library.checkSaved(["spotify:track:known", "spotify:track:new"])
        #expect(transport.urls.count == 1)
        #expect(transport.urls.first.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.value("uris") } == "spotify:track:new")
        await library.checkSaved(["spotify:track:new"])
        #expect(transport.urls.count == 1)
    }

    @Test func editableMeansOwnedOrCollaborative() throws {
        let library = LibraryModel(api: Fixtures.client(RoutedTransport { _ in .ok("{}") }))
        library.userID = { "me" }
        func playlist(owner: String, collaborative: Bool) throws -> PlaylistSummary {
            try Fixtures.decode(PlaylistSummary.self, """
                {"id": "p", "name": "P", "uri": "spotify:playlist:p", "owner": {"id": "\(owner)"}, "collaborative": \(collaborative)}
                """)
        }
        #expect(library.canEdit(try playlist(owner: "me", collaborative: false)))
        #expect(library.canEdit(try playlist(owner: "them", collaborative: true)))
        #expect(!library.canEdit(try playlist(owner: "them", collaborative: false)))
    }
}
