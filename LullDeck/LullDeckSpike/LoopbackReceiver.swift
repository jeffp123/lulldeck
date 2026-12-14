// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import Foundation
import Network
import os

/// A one-shot HTTP listener on 127.0.0.1 that captures the OAuth redirect's query string.
final class LoopbackReceiver: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "LullDeck.loopback")
    private let continuation = OSAllocatedUnfairLock<CheckedContinuation<[String: String], Error>?>(initialState: nil)

    init(port: UInt16) throws {
        let parameters = NWParameters.tcp
        // Loopback only: never accept connections from the network.
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
    }

    func waitForCallback(timeout: Duration) async throws -> [String: String] {
        defer { listener.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation.withLock { $0 = continuation }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    self?.finish(.failure(TapError(description: "Listener failed: \(error)")))
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .seconds(Int(timeout.components.seconds))) { [weak self] in
                self?.finish(.failure(TapError(description: "Timed out waiting for the browser redirect")))
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            // Request line: "GET /callback?code=...&state=... HTTP/1.1"
            let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            guard target.hasPrefix("/callback"), let components = URLComponents(string: target) else {
                Self.respond(connection, status: "404 Not Found", body: "Not found")
                return
            }
            var query: [String: String] = [:]
            for item in components.queryItems ?? [] { query[item.name] = item.value ?? "" }
            let ok = query["code"] != nil
            Self.respond(connection, status: "200 OK",
                         body: ok ? "LullDeck is signed in. You can close this tab." : "Sign-in failed. You can close this tab.")
            self?.finish(.success(query))
        }
    }

    private func finish(_ result: Result<[String: String], Error>) {
        let pending = continuation.withLock { value -> CheckedContinuation<[String: String], Error>? in
            defer { value = nil }
            return value
        }
        pending?.resume(with: result)
    }

    private static func respond(_ connection: NWConnection, status: String, body: String) {
        let html = "<!doctype html><meta charset=utf-8><title>LullDeck</title><p style=\"font:16px -apple-system\">\(body)</p>"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
