// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import CryptoKit
import Foundation
import Network

/// Spike B: Authorization Code with PKCE through a loopback listener, then one search.
/// Tokens live in memory only; nothing is written to disk.
final class WebAPISpike {
    static let redirectPort: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:43821/callback"
    static let scopes = [
        "user-read-private", "user-library-read", "user-library-modify",
        "playlist-read-private", "playlist-read-collaborative", "playlist-modify-private",
        "playlist-modify-public", "user-follow-read", "user-read-playback-state",
        "user-modify-playback-state", "user-read-currently-playing",
    ]

    let clientID: String
    private(set) var accessToken: String?
    private(set) var refreshToken: String?

    init(clientID: String) {
        self.clientID = clientID
    }

    // MARK: Sign-in

    func signIn() async throws {
        let verifier = Self.randomURLSafe(byteCount: 64)  // 86 characters, inside 43...128
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(byteCount: 16)

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
        ]
        let authorizeURL = components.url!

        let receiver = try LoopbackReceiver(port: Self.redirectPort)
        log("auth", "listening on \(Self.redirectURI); opening the browser")
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = [authorizeURL.absoluteString]
        try opener.run()

        let query = try await receiver.waitForCallback(timeout: .seconds(300))
        if let error = query["error"] { throw TapError(description: "Authorization refused: \(error)") }
        guard query["state"] == state else { throw TapError(description: "State mismatch in callback") }
        guard let code = query["code"] else { throw TapError(description: "Callback had no code") }
        log("auth", "got authorization code; exchanging for tokens")

        let tokens = try await postForm("https://accounts.spotify.com/api/token", [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
        accessToken = tokens["access_token"] as? String
        refreshToken = tokens["refresh_token"] as? String
        guard accessToken != nil else { throw TapError(description: "No access_token in \(tokens.keys.sorted())") }
        log("auth", "signed in: expires_in \(tokens["expires_in"] ?? "?"), scope granted: \(tokens["scope"] ?? "?")")
        log("auth", "refresh token present: \(refreshToken != nil)")
    }

    /// Proves the refresh path works (grant_type=refresh_token plus client_id, no secret).
    func refresh() async throws {
        guard let refreshToken else { throw TapError(description: "No refresh token") }
        let tokens = try await postForm("https://accounts.spotify.com/api/token", [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
        accessToken = tokens["access_token"] as? String
        if let rotated = tokens["refresh_token"] as? String { self.refreshToken = rotated }
        log("auth", "refresh OK; refresh token rotated: \(tokens["refresh_token"] != nil)")
    }

    // MARK: Web API calls

    /// URIs found by the search that the Soloist checks reuse.
    struct Findings {
        var albumURI: String?
        var foreignPlaylistURI: String?
        var editorialPlaylistURI: String?
        var userID: String?
    }

    /// One search, plus a probe of the documented 10-result cap.
    func search(_ text: String) async throws -> Findings {
        var findings = Findings()
        let me = try await get("/me")
        log("api", "GET /me -> id \(me.json["id"] ?? "?"), display_name \(me.json["display_name"] ?? "?")")

        let result = try await get("/search", ["q": text, "type": "track,album,artist,playlist", "limit": "10"])
        for type in ["tracks", "albums", "artists", "playlists"] {
            guard let page = result.json[type] as? [String: Any] else { continue }
            let items = page["items"] as? [Any] ?? []
            let names = items.compactMap { ($0 as? [String: Any])?["name"] as? String }
            let nulls = items.filter { $0 is NSNull }.count
            log("api", "\(type): \(items.count) items (\(nulls) null), total \(page["total"] ?? "?"): "
                + names.prefix(4).joined(separator: " | "))
        }

        let overCap = try await get("/search", ["q": text, "type": "track", "limit": "11"], allowFailure: true)
        log("api", "limit=11 probe -> HTTP \(overCap.status) \(overCap.errorMessage ?? "")")

        let albums = (result.json["albums"] as? [String: Any])?["items"] as? [Any] ?? []
        let firstAlbum = albums.compactMap { $0 as? [String: Any] }.first
        if let firstAlbum {
            log("api", "first album: \(firstAlbum["name"] ?? "?") -> \(firstAlbum["uri"] ?? "?")")
        }
        findings.albumURI = firstAlbum?["uri"] as? String
        findings.userID = me.json["id"] as? String

        // Someone else's playlist (for the queue-peek check), and a Spotify-owned one if search returns any.
        let playlists = ((result.json["playlists"] as? [String: Any])?["items"] as? [Any] ?? [])
            .compactMap { $0 as? [String: Any] }
        func owner(_ playlist: [String: Any]) -> String? { (playlist["owner"] as? [String: Any])?["id"] as? String }
        let foreign = playlists.first { owner($0) != findings.userID && owner($0) != "spotify" }
        findings.foreignPlaylistURI = foreign?["uri"] as? String
        if let foreign {
            log("api", "foreign playlist: \(foreign["name"] ?? "?") by \(owner(foreign) ?? "?") -> \(foreign["uri"] ?? "?")")
            try await probePlaylistItems(foreign)
        }
        // Do Spotify-owned editorial playlists show up in search at all, or only as nulls?
        for query in ["this is boards of canada", "today's top hits"] {
            let editorial = try await get("/search", ["q": query, "type": "playlist", "limit": "10"])
            let page = editorial.json["playlists"] as? [String: Any]
            let raw = page?["items"] as? [Any] ?? []
            let entries = raw.compactMap { $0 as? [String: Any] }
            let owners = entries.map { owner($0) ?? "?" }
            log("api", "search \"\(query)\": \(raw.count) entries, \(raw.count - entries.count) null, "
                + "total \(page?["total"] ?? "?"), owners: \(owners.joined(separator: ","))")
            if findings.editorialPlaylistURI == nil, let spotifyOwned = entries.first(where: { owner($0) == "spotify" }) {
                findings.editorialPlaylistURI = spotifyOwned["uri"] as? String
                log("api", "Spotify-owned: \(spotifyOwned["name"] ?? "?") \(spotifyOwned["uri"] ?? "?")")
                try await probePlaylistItems(spotifyOwned)
            }
        }
        return findings
    }

    /// Checks the documented behavior that other people's playlists return metadata but no tracks,
    /// by looking at what the item entries actually contain.
    private func probePlaylistItems(_ playlist: [String: Any]) async throws {
        guard let id = playlist["id"] as? String else { return }
        let detail = try await get("/playlists/\(id)", allowFailure: true)
        let embedded = detail.json["items"] as? [String: Any]
        log("api", "GET /playlists/{id} -> HTTP \(detail.status) \(detail.errorMessage ?? ""), collaborative "
            + "\(detail.json["collaborative"] ?? "?"), public \(detail.json["public"] ?? "?"), "
            + "items.total \(embedded?["total"] ?? "none"), embedded entries \((embedded?["items"] as? [Any])?.count ?? 0)")
        let response = try await get("/playlists/\(id)/items", ["limit": "5"], allowFailure: true)
        let entries = response.json["items"] as? [Any] ?? []
        log("api", "GET /playlists/{id}/items -> HTTP \(response.status) \(response.errorMessage ?? ""), "
            + "\(entries.count) entries, total \(response.json["total"] ?? "?")")
        for (index, entry) in entries.enumerated() {
            guard let entry = entry as? [String: Any] else {
                log("api", "  [\(index)] null entry")
                continue
            }
            // New field name is `item`; fall back to the legacy `track` to see which one is used.
            let field = entry["item"] != nil ? "item" : (entry["track"] != nil ? "track" : "none")
            let item = entry[field] as? [String: Any]
            log("api", "  [\(index)] keys \(entry.keys.sorted().joined(separator: ",")); \(field): "
                + (item.map { "\($0["name"] ?? "?") <\($0["uri"] ?? "?")> is_playable \($0["is_playable"] ?? "?")" } ?? "null"))
        }
    }

    /// Lists Connect devices; used to see whether Soloist shows up and whether Transfer Playback works.
    func devices() async throws -> [[String: Any]] {
        let response = try await get("/me/player/devices")
        let devices = response.json["devices"] as? [[String: Any]] ?? []
        for device in devices {
            log("api", "device: \(device["name"] ?? "?") type \(device["type"] ?? "?") "
                + "active \(device["is_active"] ?? "?") id \(device["id"] ?? "nil")")
        }
        if devices.isEmpty { log("api", "no Connect devices visible") }
        return devices
    }

    func transferPlayback(to deviceID: String) async throws {
        let response = try await send("PUT", "/me/player", body: ["device_ids": [deviceID], "play": false])
        log("api", "PUT /me/player (transfer) -> HTTP \(response.status) \(response.errorMessage ?? "")")
    }

    // MARK: HTTP plumbing

    struct Response {
        let status: Int
        let json: [String: Any]
        var errorMessage: String? {
            ((json["error"] as? [String: Any])?["message"] as? String) ?? (json["error"] as? String)
        }
    }

    private func get(_ path: String, _ query: [String: String] = [:], allowFailure: Bool = false) async throws -> Response {
        var components = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return try await perform(URLRequest(url: components.url!), allowFailure: allowFailure)
    }

    private func send(_ method: String, _ path: String, body: [String: Any]) async throws -> Response {
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await perform(request, allowFailure: true)
    }

    private func perform(_ original: URLRequest, allowFailure: Bool) async throws -> Response {
        var request = original
        request.setValue("Bearer \(accessToken ?? "")", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let result = Response(status: status, json: json)
        if !(200..<300).contains(status) && !allowFailure {
            throw TapError(description: "\(request.httpMethod ?? "GET") \(request.url?.path ?? "") -> HTTP \(status) "
                + (result.errorMessage ?? String(decoding: data.prefix(300), as: UTF8.self)))
        }
        return result
    }

    private func postForm(_ url: String, _ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncode(fields).utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else {
            throw TapError(description: "Token endpoint HTTP \(status): \(json["error"] ?? "") \(json["error_description"] ?? "")")
        }
        return json
    }

    // MARK: Helpers

    static func formEncode(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.sorted { $0.key < $1.key }.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }

    static func randomURLSafe(byteCount: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<byteCount).map { _ in UInt8.random(in: 0...255, using: &generator) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
