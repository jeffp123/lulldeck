// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import Foundation
import os

/// A minimal client for Soloist's local WebSocket API that records every message it receives.
final class SoloistSocket: @unchecked Sendable {
    /// `json` comes from JSONSerialization and is never mutated after creation, so sharing it
    /// across threads is safe. (The app proper decodes into Codable value types instead.)
    struct Event: @unchecked Sendable {
        let type: String
        let json: [String: Any]
    }

    private let task: URLSessionWebSocketTask
    private let events = OSAllocatedUnfairLock<[Event]>(initialState: [])

    init(url: URL) {
        task = URLSession.shared.webSocketTask(with: url)
    }

    func connect() {
        task.resume()
        receiveNext()
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }

    func send(_ command: String, _ fields: [String: Any] = [:]) async throws {
        var message = fields
        message["type"] = "command"
        message["command"] = command
        let data = try JSONSerialization.data(withJSONObject: message)
        log("ws ->", String(decoding: data, as: UTF8.self))
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
    }

    /// Position in the event log; pass it to `waitFor` to only see newer events.
    var mark: Int { events.withLock { $0.count } }

    func eventsSince(_ mark: Int) -> [Event] {
        events.withLock { Array($0[min(mark, $0.count)...]) }
    }

    /// Latest event of a type, at any time.
    func latest(_ type: String) -> Event? {
        events.withLock { $0.last { $0.type == type } }
    }

    /// Waits for an event of `type` after `mark` that satisfies `predicate`.
    @discardableResult
    func waitFor(_ type: String, after mark: Int, timeout: Duration = .seconds(10),
                 where predicate: (Event) -> Bool = { _ in true }) async -> Event? {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let match = eventsSince(mark).first(where: { $0.type == type && predicate($0) }) {
                return match
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private func receiveNext() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                let text: String
                switch message {
                case .string(let string): text = string
                case .data(let data): text = String(decoding: data, as: UTF8.self)
                @unknown default: text = ""
                }
                self.record(text)
                self.receiveNext()
            case .failure(let error):
                log("ws", "receive ended: \(error.localizedDescription)")
            }
        }
    }

    private func record(_ text: String) {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let type = json["type"] as? String else {
            log("ws <-", "UNPARSEABLE: \(text.prefix(300))")
            return
        }
        let event = Event(type: type, json: json)
        events.withLock { $0.append(event) }
        log("ws <-", SoloistFormat.summary(type: type, json: json, raw: text))
    }
}

/// Readable one-line summaries of Soloist messages, using the shared metadata envelope.
enum SoloistFormat {
    static func summary(type: String, json: [String: Any], raw: String) -> String {
        switch type {
        case "auth_state":
            return "auth_state logged_in=\(json["logged_in"] ?? "?") is_active=\(json["is_active"] ?? "?") "
                + "device_name=\(json["device_name"] ?? "?")"
        case "playback_state":
            let options = json["options"] as? [String: Any] ?? [:]
            return "playback_state status=\(json["status"] ?? "?") item=\(item(json["item"])) "
                + "context=\(uri(json["context"])) pos=\(positionMS(json["position"])) volume=\(json["volume"] ?? "?") "
                + "active=\(json["is_active"] ?? "?") shuffle=\(options["shuffle"] ?? "?") repeat=\(options["repeat"] ?? "?")"
        case "track_changed":
            return "track_changed \(item(json["item"]))"
        case "queue_changed":
            let upcoming = json["upcoming"] as? [[String: Any]] ?? []
            let previous = json["previous"] as? [[String: Any]] ?? []
            return "queue_changed previous=\(previous.count) upcoming=\(upcoming.count) sources=\(sourceTally(upcoming)) "
                + "next: " + upcoming.prefix(3).map { item($0["item"]) }.joined(separator: " | ")
        case "position_sync":
            return "position_sync \(positionMS(json["position"]))"
        case "command_result":
            return "command_result \(json["command"] ?? "?")"
        case "error":
            return "ERROR \(json["message"] ?? raw)"
        case "playback_changed", "volume_changed", "device_changed", "context_changed", "options_changed":
            return String(raw.prefix(300))
        default:
            return "UNKNOWN TYPE \(type): \(raw.prefix(300))"
        }
    }

    static func item(_ value: Any?) -> String {
        guard let item = value as? [String: Any] else { return "none" }
        let decorations = item["decorations"] as? [String: Any]
        let name = (decorations?["identity"] as? [String: Any])?["name"] as? String ?? "?"
        let creators = decorations?["creators"] as? [[String: Any]] ?? []
        let artist = ((creators.first?["decorations"] as? [String: Any])?["identity"] as? [String: Any])?["name"] as? String
        return "\"\(name)\"" + (artist.map { " by \($0)" } ?? "") + " <\(item["uri"] ?? "?")>"
    }

    static func uri(_ value: Any?) -> String {
        (value as? [String: Any])?["uri"] as? String ?? "none"
    }

    static func durationMS(_ value: Any?) -> Int? {
        let decorations = (value as? [String: Any])?["decorations"] as? [String: Any]
        return ((decorations?["playback"] as? [String: Any])?["duration_ms"] as? NSNumber)?.intValue
    }

    static func positionMS(_ value: Any?) -> String {
        guard let position = value as? [String: Any] else { return "?" }
        return "\(position["position_ms"] ?? "?")ms@speed\(position["speed"] ?? "?")"
    }

    static func sourceTally(_ entries: [[String: Any]]) -> [String: Int] {
        entries.reduce(into: [:]) { $0[$1["source"] as? String ?? "?", default: 0] += 1 }
    }
}
