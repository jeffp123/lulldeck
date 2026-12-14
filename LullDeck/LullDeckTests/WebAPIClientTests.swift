import Foundation
import Testing
@testable import LullDeck

@Suite("Web API client retries")
struct WebAPIClientTests {
    private static let tokenReply = ScriptedTransport.Reply.ok(
        #"{"access_token": "access-2", "token_type": "Bearer", "expires_in": 3600, "scope": "user-library-read"}"#)

    private func makeClient(api: [ScriptedTransport.Reply], auth: [ScriptedTransport.Reply] = [])
        -> (WebAPIClient, ScriptedTransport, SleepRecorder, MemoryTokenStorage) {
        let storage = MemoryTokenStorage(Fixtures.tokens)
        let authorizer = WebAPIAuthorizer(clientID: "client", transport: ScriptedTransport(auth),
                                          storage: storage, now: { Fixtures.now })
        let transport = ScriptedTransport(api)
        let sleeper = SleepRecorder()
        return (WebAPIClient(authorizer: authorizer, transport: transport, sleep: sleeper.sleep), transport, sleeper, storage)
    }

    @Test func waitsOutShortRateLimits() async throws {
        let (client, transport, sleeper, _) = makeClient(api: [
            .status(429, ["Retry-After": "2"]),
            .ok(Fixtures.profile),
        ])
        let profile = try await client.currentUser()
        #expect(profile.id == "listener")
        #expect(sleeper.sleeps == [.seconds(2)])
        #expect(transport.requests.count == 2)
    }

    @Test func longRateLimitsAreReportedNotWaited() async throws {
        let (client, _, sleeper, _) = makeClient(api: [.status(429, ["Retry-After": "120"])])
        do {
            _ = try await client.currentUser()
            Issue.record("expected rateLimited")
        } catch WebAPIError.rateLimited(let retryAfter) {
            #expect(retryAfter == 120)
        }
        #expect(sleeper.sleeps.isEmpty)
    }

    @Test func refreshesOnceOn401() async throws {
        let (client, transport, _, storage) = makeClient(api: [.status(401), .ok(Fixtures.profile)],
                                                         auth: [Self.tokenReply])
        _ = try await client.currentUser()
        let headers = transport.requests.map { $0.value(forHTTPHeaderField: "Authorization") }
        #expect(headers == ["Bearer access-1", "Bearer access-2"])
        // The refresh keeps the old refresh token (none rotated in) and the original sign-in date.
        #expect(storage.current?.refreshToken == "refresh-1")
        #expect(storage.current?.authorizedAt == Fixtures.tokens.authorizedAt)
    }

    @Test func retriesServerErrorsTwiceThenGivesUp() async throws {
        let (client, transport, sleeper, _) = makeClient(api: [.status(503), .status(503), .status(503), .ok(Fixtures.profile)])
        do {
            _ = try await client.currentUser()
            Issue.record("expected an HTTP error")
        } catch WebAPIError.http(let status, _) {
            #expect(status == 503)
        }
        #expect(transport.requests.count == 3)
        #expect(sleeper.sleeps.count == 2)
    }

    @Test func recoversFromOneServerError() async throws {
        let (client, _, _, _) = makeClient(api: [.status(502), .ok(Fixtures.profile)])
        let profile = try await client.currentUser()
        #expect(profile.name == "A Listener")
    }

    @Test func invalidGrantSignsOut() async throws {
        let (client, _, _, storage) = makeClient(api: [.status(401)],
                                                 auth: [.status(400, body: #"{"error": "invalid_grant", "error_description": "Refresh token revoked"}"#)])
        do {
            _ = try await client.currentUser()
            Issue.record("expected sessionExpired")
        } catch WebAPIError.sessionExpired {
            // expected
        }
        #expect(storage.current == nil)
        #expect(await client.authorizer.currentTokens == nil)
    }
}
