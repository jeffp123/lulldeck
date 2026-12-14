import Foundation
import Testing
@testable import LullDeck

@Suite("Web API decoding")
struct WebAPIDecodingTests {
    private static let track = """
        {"id": "t1", "name": "Roygbiv", "uri": "spotify:track:t1", "duration_ms": 151000,
         "artists": [{"id": "a1", "name": "Boards of Canada", "uri": "spotify:artist:a1"}]}
        """

    @Test func pageSkipsNullEntries() throws {
        let json = """
            {"items": [null, \(Self.track), null], "total": 3, "limit": 10, "offset": 0, "next": null}
            """
        let page = try Fixtures.decode(Page<Track>.self, json)
        #expect(page.items.map(\.uri) == ["spotify:track:t1"])
        #expect(page.skippedItems == 2)
        #expect(page.total == 3)
        #expect(!page.hasMore)
    }

    @Test func pageSkipsEntriesThatDontFit() throws {
        let json = #"{"items": [{"name": "missing everything"}, \#(Self.track)], "total": 2}"#
        let page = try Fixtures.decode(Page<Track>.self, json)
        #expect(page.items.count == 1)
        #expect(page.skippedItems == 1)
    }

    @Test func playlistItemReadsNewItemField() throws {
        let entry = try Fixtures.decode(PlaylistItem.self,
                                        #"{"added_at": "2026-03-01T12:00:00Z", "is_local": false, "item": \#(Self.track)}"#)
        #expect(entry.track?.name == "Roygbiv")
        #expect(entry.addedAt != nil)
    }

    @Test func playlistItemReadsLegacyTrackField() throws {
        let entry = try Fixtures.decode(PlaylistItem.self, #"{"added_at": null, "track": \#(Self.track)}"#)
        #expect(entry.track?.uri == "spotify:track:t1")
        #expect(entry.addedAt == nil)
    }

    @Test func playlistItemWithNullTrackStillDecodes() throws {
        let entry = try Fixtures.decode(PlaylistItem.self, #"{"added_at": "2026-03-01T12:00:00Z", "item": null}"#)
        #expect(entry.track == nil)
    }

    @Test(arguments: ["items", "tracks"])
    func playlistSummaryCountsEitherField(field: String) throws {
        let json = """
            {"id": "p1", "name": "Rain", "uri": "spotify:playlist:p1", "public": false,
             "owner": {"id": "listener", "display_name": "A Listener"},
             "\(field)": {"href": "https://api.spotify.com/v1/playlists/p1/items", "total": 42}}
            """
        let playlist = try Fixtures.decode(PlaylistSummary.self, json)
        #expect(playlist.itemCount == 42)
        #expect(playlist.isPublic == false)
        #expect(playlist.owner.displayName == "A Listener")
    }

    @Test func userProfileWithoutRemovedFields() throws {
        let profile = try Fixtures.decode(UserProfile.self, Fixtures.profile)
        #expect(profile.name == "A Listener")
    }

    @Test func refreshExpiresSixMonthsAfterSignIn() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let signedIn = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15)))
        var tokens = Fixtures.tokens
        tokens.authorizedAt = signedIn
        let parts = calendar.dateComponents([.year, .month], from: tokens.refreshExpiresAt)
        #expect(parts.year == 2026 && parts.month == 12)
    }
}
