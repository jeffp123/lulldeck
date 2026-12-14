import Foundation

/// A small in-memory cache of Web API responses, to spare the per-developer quota when the user
/// goes back and forth between the same albums and artists.
actor ResponseCache {
    private struct Entry {
        let data: Data
        let storedAt: ContinuousClock.Instant
    }

    private let lifetime: Duration
    private let capacity: Int
    private var entries: [String: Entry] = [:]
    private let clock = ContinuousClock()

    init(lifetime: Duration = .seconds(600), capacity: Int = 200) {
        self.lifetime = lifetime
        self.capacity = capacity
    }

    static func key(_ path: String, _ query: [String: String]) -> String {
        path + "?" + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
    }

    func data(for key: String) -> Data? {
        guard let entry = entries[key] else { return nil }
        guard clock.now - entry.storedAt < lifetime else {
            entries[key] = nil
            return nil
        }
        return entry.data
    }

    func store(_ data: Data, for key: String) {
        if entries.count >= capacity {
            // Drop the oldest quarter; simpler than a true LRU and good enough at this size.
            let oldest = entries.sorted { $0.value.storedAt < $1.value.storedAt }.prefix(capacity / 4)
            for (key, _) in oldest { entries[key] = nil }
        }
        entries[key] = Entry(data: data, storedAt: clock.now)
    }

    func removeAll() {
        entries.removeAll()
    }
}
