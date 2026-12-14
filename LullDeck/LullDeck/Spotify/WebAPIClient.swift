import Foundation

/// Calls api.spotify.com/v1 with the user's token.
///
/// - 401: refresh the token once and retry.
/// - 429: wait `Retry-After` seconds and retry (up to 3 times); waits longer than 30 s are
///   surfaced as `.rateLimited` so the UI can say so instead of hanging.
/// - 5xx: retry twice with a short back-off.
nonisolated final class WebAPIClient: Sendable {
    static let baseURL = URL(string: "https://api.spotify.com/v1")!

    let authorizer: WebAPIAuthorizer
    private let transport: any HTTPTransport
    private let sleep: @Sendable (Duration) async throws -> Void
    private let maxInlineWait: TimeInterval = 30
    private let cache = ResponseCache()

    /// Forgets cached responses (Disconnect).
    func clearCache() async {
        await cache.removeAll()
    }

    init(authorizer: WebAPIAuthorizer,
         transport: any HTTPTransport = URLSessionTransport(),
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.authorizer = authorizer
        self.transport = transport
        self.sleep = sleep
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    // MARK: Requests

    /// `cached`: reuse a response from the last ten minutes (catalog data that rarely changes:
    /// albums, artists, discographies). Library and playlist reads are never cached.
    func get<Response: Decodable & Sendable>(_ path: String, query: [String: String] = [:],
                                             cached: Bool = false,
                                             as type: Response.Type = Response.self) async throws -> Response {
        let key = ResponseCache.key(path, query)
        let data: Data
        if cached, let hit = await cache.data(for: key) {
            data = hit
        } else {
            data = try await send("GET", path, query: query)
            if cached { await cache.store(data, for: key) }
        }
        do {
            return try Self.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw WebAPIError.decoding("\(path): \(error)")
        }
    }

    /// Sends any request and returns the raw body. `body` is encoded as JSON.
    @discardableResult
    func send(_ method: String, _ path: String, query: [String: String] = [:],
              body: (any Encodable & Sendable)? = nil) async throws -> Data {
        let request = try makeRequest(method, path, query: query, body: body)
        var refreshed = false
        var rateLimitRetries = 0
        var serverRetries = 0

        while true {
            var attempt = request
            attempt.setValue("Bearer \(try await authorizer.validAccessToken())", forHTTPHeaderField: "Authorization")
            let (data, response) = try await transport.send(attempt)

            switch response.statusCode {
            case 200..<300:
                return data
            case 401 where !refreshed:
                refreshed = true
                try await authorizer.refresh()
            case 429:
                let wait = Self.retryAfter(response) ?? 1
                guard wait <= maxInlineWait, rateLimitRetries < 3 else { throw WebAPIError.rateLimited(retryAfter: wait) }
                rateLimitRetries += 1
                try await sleep(.seconds(wait))
            case let status where [500, 502, 503, 504].contains(status) && serverRetries < 2:
                serverRetries += 1
                try await sleep(.seconds(serverRetries))
            default:
                throw WebAPIError.http(status: response.statusCode, message: Self.errorMessage(in: data))
            }
        }
    }

    // MARK: Endpoints used in Phase 1

    func currentUser() async throws -> UserProfile {
        try await get("/me")
    }

    // MARK: Helpers

    private func makeRequest(_ method: String, _ path: String, query: [String: String],
                             body: (any Encodable & Sendable)?) throws -> URLRequest {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    static func retryAfter(_ response: HTTPURLResponse) -> TimeInterval? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After"),
              let seconds = TimeInterval(value.trimmingCharacters(in: .whitespaces)) else { return nil }
        return max(0, seconds)
    }

    /// Web API errors look like `{"error": {"status": 400, "message": "Invalid limit"}}`.
    static func errorMessage(in data: Data) -> String {
        struct Envelope: Decodable {
            struct Detail: Decodable { let message: String? }
            let error: Detail?
        }
        return (try? JSONDecoder().decode(Envelope.self, from: data))?.error?.message ?? ""
    }
}
