import Foundation

/// The user's Web API tokens, stored as one JSON item in the Keychain.
nonisolated struct WebAPITokens: Codable, Sendable, Equatable {
    var accessToken: String
    var refreshToken: String
    var accessExpiresAt: Date
    /// When the user signed in. Spotify doesn't expose this, and refresh tokens die
    /// six months after it no matter how often they're used (June 2026 change).
    var authorizedAt: Date
    var scope: String

    /// When the refresh token stops working and the user has to sign in again.
    var refreshExpiresAt: Date {
        Calendar(identifier: .gregorian).date(byAdding: .month, value: 6, to: authorizedAt) ?? authorizedAt
    }

    /// Refresh a minute early so a request never goes out with a token about to expire.
    func accessTokenNeedsRefresh(at now: Date) -> Bool {
        accessExpiresAt.addingTimeInterval(-60) <= now
    }
}

/// Body of a successful `POST /api/token` response.
nonisolated struct TokenResponse: Decodable, Sendable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

/// Body of a failed `POST /api/token` response, e.g. `{"error": "invalid_grant"}`.
nonisolated struct TokenErrorResponse: Decodable, Sendable {
    let error: String
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}
