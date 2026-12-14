import Foundation

nonisolated enum WebAPIError: Error, LocalizedError, Equatable {
    /// No Client ID has been entered yet.
    case missingClientID
    /// Nobody is signed in.
    case notSignedIn
    /// The refresh token expired or was revoked (`invalid_grant`). The user must sign in again.
    case sessionExpired
    /// The user declined, or the authorize page reported an error.
    case authorizationFailed(String)
    /// The redirect's `state` didn't match: possibly a stale or forged redirect.
    case stateMismatch
    /// The token endpoint refused for another reason.
    case tokenEndpoint(status: Int, error: String)
    /// Rate limited for longer than LullDeck is willing to wait in-line.
    case rateLimited(retryAfter: TimeInterval)
    /// Any other non-success response.
    case http(status: Int, message: String)
    /// The response didn't match the expected shape.
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingClientID:
            "Enter your Spotify app's Client ID first."
        case .notSignedIn:
            "You're not signed in to Spotify."
        case .sessionExpired:
            "Your Spotify sign-in has expired. Please sign in again."
        case .authorizationFailed(let reason):
            "Spotify sign-in didn't complete (\(reason))."
        case .stateMismatch:
            "The sign-in response didn't match this request. Please try again."
        case .tokenEndpoint(let status, let error):
            "Spotify refused the sign-in (HTTP \(status): \(error))."
        case .rateLimited(let seconds):
            "Spotify is rate limiting requests. Try again in \(Int(seconds.rounded(.up))) seconds."
        case .http(let status, let message):
            "Spotify returned HTTP \(status)\(message.isEmpty ? "" : ": \(message)")."
        case .decoding(let detail):
            "Couldn't read Spotify's response (\(detail))."
        }
    }
}
