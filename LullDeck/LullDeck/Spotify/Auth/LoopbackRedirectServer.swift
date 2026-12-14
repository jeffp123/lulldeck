import Foundation
import Network
import os

/// A one-shot HTTP listener on 127.0.0.1 that captures the OAuth redirect's query parameters.
/// Bound to loopback only, so nothing on the network can reach it.
nonisolated final class LoopbackRedirectServer: Sendable {
    static let port: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:43821/callback"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "LullDeck.oauth-redirect")
    private let continuation = OSAllocatedUnfairLock<CheckedContinuation<[String: String], Error>?>(initialState: nil)

    struct Failure: Error, LocalizedError {
        let errorDescription: String?
    }

    init(port: UInt16 = LoopbackRedirectServer.port) throws {
        let parameters = NWParameters.tcp
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw Failure(errorDescription: "Invalid port \(port)")
        }
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: nwPort)
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters)
    }

    /// Starts listening and returns the query parameters of the first `/callback` request.
    func waitForCallback(timeout: Duration = .seconds(300)) async throws -> [String: String] {
        defer { listener.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation.withLock { $0 = continuation }
                listener.stateUpdateHandler = { [weak self] state in
                    if case .failed(let error) = state {
                        let message = "Couldn't listen on port \(LoopbackRedirectServer.port) for the sign-in redirect: "
                            + error.localizedDescription
                        self?.finish(.failure(Failure(errorDescription: message)))
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    self?.handle(connection)
                }
                listener.start(queue: queue)
                queue.asyncAfter(deadline: .now() + .seconds(Int(timeout.components.seconds))) { [weak self] in
                    self?.finish(.failure(Failure(errorDescription: "Sign-in timed out. Please try again.")))
                }
            }
        } onCancel: {
            finish(.failure(CancellationError()))
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            // Request line: "GET /callback?code=...&state=... HTTP/1.1"
            let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            guard target.hasPrefix("/callback"), let components = URLComponents(string: target) else {
                Self.respond(connection, status: "404 Not Found", body: "Not found.")
                return
            }
            var query: [String: String] = [:]
            for item in components.queryItems ?? [] { query[item.name] = item.value ?? "" }
            let body = query["code"] != nil
                ? "LullDeck is signed in. You can close this tab."
                : "Sign-in didn't complete. You can close this tab and try again in LullDeck."
            Self.respond(connection, status: "200 OK", body: body)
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
        let html = "<!doctype html><meta charset=utf-8><title>LullDeck</title>"
            + "<p style=\"font:16px -apple-system, sans-serif; margin:3em\">\(body)</p>"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
