import Foundation

/// Decodes an array, skipping `null` entries and elements that don't fit the model.
/// Search results and playlists really do contain nulls (3 of 10 playlist results in Phase 0).
nonisolated struct LossyList<Element: Decodable & Sendable>: Decodable, Sendable {
    let elements: [Element]
    /// How many entries were dropped, for diagnostics.
    let skipped: Int

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        var skipped = 0
        while !container.isAtEnd {
            if try container.decodeNil() {
                skipped += 1
            } else if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else {
                // Consume the element we couldn't use, so the container advances.
                _ = try container.decode(Skip.self)
                skipped += 1
            }
        }
        self.elements = elements
        self.skipped = skipped
    }

    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }
}

/// An offset-paged Web API list (`items`, `total`, `limit`, `offset`, `next`).
nonisolated struct Page<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
    let skippedItems: Int
    let total: Int
    let limit: Int
    let offset: Int
    let next: URL?

    var hasMore: Bool { next != nil }

    enum CodingKeys: String, CodingKey {
        case items, total, limit, offset, next
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let list = try container.decodeIfPresent(LossyList<Item>.self, forKey: .items)
        items = list?.elements ?? []
        skippedItems = list?.skipped ?? 0
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? items.count
        limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? items.count
        offset = try container.decodeIfPresent(Int.self, forKey: .offset) ?? 0
        next = try container.decodeIfPresent(URL.self, forKey: .next)
    }
}
