import Foundation

/// `GET /me`. `country`, `email` and `product` were removed in February 2026.
nonisolated struct UserProfile: Decodable, Sendable, Hashable {
    let id: String
    let displayName: String?
    let images: [CoverImage]?

    var name: String { displayName ?? id }
}
