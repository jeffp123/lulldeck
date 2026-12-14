import Foundation

/// Authorization Code with PKCE against accounts.spotify.com, and token upkeep.
///
/// An actor so that concurrent requests that all find an expired access token share
/// a single refresh instead of racing (and possibly invalidating each other's refresh token).
actor WebAPIAuthorizer {
    static let scopes = [
        "user-read-private", "user-library-read", "user-library-modify",
        "playlist-read-private", "playlist-read-collaborative", "playlist-modify-private",
        "playlist-modify-public", "user-follow-read", "user-read-playback-state",
        "user-modify-playback-state", "user-read-currently-playing",
    ]
    static let authorizeURL = URL(string: "https://accounts.spotify.com/authorize")!
    static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!

    private let transport: any HTTPTransport
    private let storage: any TokenStorage
    private let now: @Sendable () -> Date
    private var clientID: String
    private var tokens: WebAPITokens?
    private var refreshTask: Task<WebAPITokens, Error>?

    init(clientID: String,
         transport: any HTTPTransport = URLSessionTransport(),
         storage: any TokenStorage = KeychainTokenStorage(),
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.clientID = clientID
        self.transport = transport
        self.storage = storage
        self.now = now
        tokens = try? storage.load()
    }

    var currentTokens: WebAPITokens? { tokens }

    func setClientID(_ id: String) {
        clientID = id
    }

    // MARK: Sign-in

    /// The authorize URL for one sign-in attempt.
    func authorizationURL(pkce: PKCE, state: String) throws -> URL {
        guard !clientID.isEmpty else { throw WebAPIError.missingClientID }
        var components = URLComponents(url: Self.authorizeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: LoopbackRedirectServer.redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
        ]
        return components.url!
    }

    /// Opens the browser, waits for the loopback redirect, and exchanges the code for tokens.
    @discardableResult
    func signIn(openBrowser: @Sendable (URL) async -> Void) async throws -> WebAPITokens {
        let pkce = PKCE()
        let state = PKCE.randomState()
        let url = try authorizationURL(pkce: pkce, state: state)
        let server = try LoopbackRedirectServer()
        async let callback = server.waitForCallback()
        await openBrowser(url)
        let query = try await callback

        if let error = query["error"] { throw WebAPIError.authorizationFailed(error) }
        guard query["state"] == state else { throw WebAPIError.stateMismatch }
        guard let code = query["code"], !code.isEmpty else { throw WebAPIError.authorizationFailed("no code") }
        return try await exchange(code: code, verifier: pkce.verifier)
    }

    /// Exchanges an authorization code. Separate from `signIn` so tests can drive it directly.
    func exchange(code: String, verifier: String) async throws -> WebAPITokens {
        let response = try await postToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": LoopbackRedirectServer.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
        guard let refreshToken = response.refreshToken else {
            throw WebAPIError.decoding("token response had no refresh_token")
        }
        let signedIn = now()
        let fresh = WebAPITokens(
            accessToken: response.accessToken,
            refreshToken: refreshToken,
            accessExpiresAt: signedIn.addingTimeInterval(TimeInterval(response.expiresIn)),
            authorizedAt: signedIn,
            scope: response.scope ?? "")
        try store(fresh)
        return fresh
    }

    // MARK: Tokens for requests

    /// An access token that is valid for at least another minute, refreshing if needed.
    func validAccessToken() async throws -> String {
        guard let current = tokens else { throw WebAPIError.notSignedIn }
        if current.accessTokenNeedsRefresh(at: now()) {
            return try await refresh().accessToken
        }
        return current.accessToken
    }

    /// Forces a refresh, e.g. after a 401. Concurrent callers share one request.
    @discardableResult
    func refresh() async throws -> WebAPITokens {
        if let refreshTask { return try await refreshTask.value }
        guard let current = tokens else { throw WebAPIError.notSignedIn }
        let task = Task { try await performRefresh(current) }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    /// Forgets the tokens. Part of "Disconnect Spotify".
    func signOut() throws {
        tokens = nil
        refreshTask?.cancel()
        refreshTask = nil
        try storage.clear()
    }

    // MARK: Private

    private func performRefresh(_ current: WebAPITokens) async throws -> WebAPITokens {
        let response: TokenResponse
        do {
            response = try await postToken([
                "grant_type": "refresh_token",
                "refresh_token": current.refreshToken,
                "client_id": clientID,
            ])
        } catch WebAPIError.sessionExpired {
            // Spotify says: don't retry; discard and sign in again.
            try? signOut()
            throw WebAPIError.sessionExpired
        }
        var updated = current
        updated.accessToken = response.accessToken
        updated.accessExpiresAt = now().addingTimeInterval(TimeInterval(response.expiresIn))
        if let rotated = response.refreshToken { updated.refreshToken = rotated }
        if let scope = response.scope { updated.scope = scope }
        // authorizedAt stays: refreshing never extends the 6-month refresh token lifetime.
        try store(updated)
        return updated
    }

    private func store(_ new: WebAPITokens) throws {
        tokens = new
        try storage.save(new)
    }

    private func postToken(_ fields: [String: String]) async throws -> TokenResponse {
        guard !clientID.isEmpty else { throw WebAPIError.missingClientID }
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(FormEncoding.encode(fields).utf8)
        let (data, response) = try await transport.send(request)
        if response.statusCode == 200 {
            do {
                return try JSONDecoder().decode(TokenResponse.self, from: data)
            } catch {
                throw WebAPIError.decoding("token response: \(error)")
            }
        }
        let failure = try? JSONDecoder().decode(TokenErrorResponse.self, from: data)
        if failure?.error == "invalid_grant" { throw WebAPIError.sessionExpired }
        throw WebAPIError.tokenEndpoint(status: response.statusCode,
                                        error: failure?.errorDescription ?? failure?.error ?? "unknown error")
    }
}
