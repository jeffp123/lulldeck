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
