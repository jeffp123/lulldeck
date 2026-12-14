import CryptoKit
import Foundation

/// Proof Key for Code Exchange (RFC 7636), S256 method.
nonisolated struct PKCE: Sendable {
    let verifier: String
    let challenge: String

    /// A fresh random verifier: 64 random bytes become 86 base64url characters (the spec allows 43 to 128).
    init() {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<64).map { _ in UInt8.random(in: 0...255, using: &generator) }
        self.init(verifier: Self.base64URL(Data(bytes)))
    }

    init(verifier: String) {
        self.verifier = verifier
        challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// Random URL-safe string for the OAuth `state` parameter.
    static func randomState() -> String {
        var generator = SystemRandomNumberGenerator()
        return base64URL(Data((0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) }))
    }

    /// Base64url without padding.
    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// `application/x-www-form-urlencoded` bodies, encoding everything except RFC 3986 unreserved characters.
nonisolated enum FormEncoding {
    static func encode(_ fields: [String: String]) -> String {
        // ASCII only: CharacterSet.alphanumerics would let letters like "é" through unencoded.
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return fields.sorted { $0.key < $1.key }.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }
}
