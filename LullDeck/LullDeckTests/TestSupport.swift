import Foundation
import os
@testable import LullDeck

/// Replays scripted HTTP responses in order and records the requests it was sent.
final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    struct Reply {
        let status: Int
        let headers: [String: String]
        let body: String
    }

    private let state: OSAllocatedUnfairLock<(replies: [Reply], requests: [URLRequest])>

    init(_ replies: [Reply]) {
        state = OSAllocatedUnfairLock(initialState: (replies, []))
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply = state.withLock { state -> Reply? in
            state.requests.append(request)
            return state.replies.isEmpty ? nil : state.replies.removeFirst()
        }
        guard let reply else { throw URLError(.cannotConnectToHost) }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                       httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        return (Data(reply.body.utf8), response)
    }
}

extension ScriptedTransport.Reply {
    static func ok(_ body: String) -> Self { .init(status: 200, headers: [:], body: body) }
    static func status(_ code: Int, _ headers: [String: String] = [:], body: String = "{}") -> Self {
        .init(status: code, headers: headers, body: body)
    }
}

final class MemoryTokenStorage: TokenStorage, @unchecked Sendable {
    private let stored: OSAllocatedUnfairLock<WebAPITokens?>

    init(_ tokens: WebAPITokens?) {
        stored = OSAllocatedUnfairLock(initialState: tokens)
    }

    var current: WebAPITokens? { stored.withLock { $0 } }
    func load() throws -> WebAPITokens? { current }
    func save(_ tokens: WebAPITokens) throws { stored.withLock { $0 = tokens } }
    func clear() throws { stored.withLock { $0 = nil } }
}

/// Records requested sleeps instead of sleeping.
final class SleepRecorder: @unchecked Sendable {
    private let log = OSAllocatedUnfairLock<[Duration]>(initialState: [])
    var sleeps: [Duration] { log.withLock { $0 } }
    var sleep: @Sendable (Duration) async throws -> Void {
        { [log] duration in log.withLock { $0.append(duration) } }
    }
}

enum Fixtures {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static let tokens = WebAPITokens(accessToken: "access-1", refreshToken: "refresh-1",
                                     accessExpiresAt: now.addingTimeInterval(3600),
                                     authorizedAt: now.addingTimeInterval(-86_400), scope: "user-library-read")

    static let profile = #"{"id": "listener", "display_name": "A Listener", "images": []}"#

    static func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try WebAPIClient.makeDecoder().decode(type, from: Data(json.utf8))
    }
}

/// Answers each request by looking at its URL, for code that sends requests in parallel.
final class RoutedTransport: HTTPTransport, @unchecked Sendable {
    private let route: @Sendable (URLComponents) -> ScriptedTransport.Reply
    private let log = OSAllocatedUnfairLock<[URLRequest]>(initialState: [])

    init(_ route: @escaping @Sendable (URLComponents) -> ScriptedTransport.Reply) {
        self.route = route
    }

    var urls: [URL] { log.withLock { $0.map { $0.url! } } }
    var requests: [URLRequest] { log.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        log.withLock { $0.append(request) }
        let reply = route(URLComponents(url: url, resolvingAgainstBaseURL: false)!)
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: reply.headers)!
        return (Data(reply.body.utf8), response)
    }
}

extension URLComponents {
    func value(_ name: String) -> String? {
        queryItems?.first { $0.name == name }?.value
    }
}

extension Fixtures {
    static func client(_ transport: any HTTPTransport) -> WebAPIClient {
        let authorizer = WebAPIAuthorizer(clientID: "client", transport: ScriptedTransport([]),
                                          storage: MemoryTokenStorage(tokens), now: { now })
        return WebAPIClient(authorizer: authorizer, transport: transport, sleep: { _ in })
    }

    static func albumJSON(_ index: Int, type: String = "album") -> String {
        """
        {"id": "al\(index)", "name": "Album \(index)", "uri": "spotify:album:al\(index)", "album_type": "\(type)",
         "release_date": "\(1990 + index)-01-01", "artists": []}
        """
    }

    static func trackJSON(_ index: Int) -> String {
        """
        {"id": "t\(index)", "name": "Track \(index)", "uri": "spotify:track:t\(index)", "duration_ms": 1000, "artists": []}
        """
    }
}
