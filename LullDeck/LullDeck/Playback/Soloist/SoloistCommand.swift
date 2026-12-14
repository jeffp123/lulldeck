import Foundation

/// A command for Soloist's WebSocket: `{"type": "command", "command": <name>, ...fields}`.
nonisolated enum SoloistCommand: Sendable, Equatable {
    case getAuthState
    case getState
    /// `limit` 0 means everything (about 80 upcoming tracks).
    case getQueue(limit: Int)
    /// Nil URI resumes.
    case play(uri: String?)
    case pause
    case skipNext
    case skipPrevious
    case seek(positionMs: Int)
    case setVolume(Int)
    case setShuffle(Bool)
    case setRepeatContext(Bool)
    case setRepeatTrack(Bool)
    /// Track URIs only.
    case addToQueue(uri: String)
    case activate
    case deactivate

    var name: String {
        switch self {
        case .getAuthState: "get_auth_state"
        case .getState: "get_state"
        case .getQueue: "get_queue"
        case .play: "play"
        case .pause: "pause"
        case .skipNext: "skip_next"
        case .skipPrevious: "skip_prev"
        case .seek: "seek"
        case .setVolume: "set_volume"
        case .setShuffle: "set_shuffle"
        case .setRepeatContext: "set_repeat_context"
        case .setRepeatTrack: "set_repeat_track"
        case .addToQueue: "add_to_queue"
        case .activate: "activate"
        case .deactivate: "deactivate"
        }
    }

    var fields: [String: any Sendable] {
        switch self {
        case .getQueue(let limit): ["limit": limit]
        case .play(let uri): uri.map { ["uri": $0] } ?? [:]
        case .seek(let position): ["position_ms": max(0, position)]
        case .setVolume(let volume): ["volume": min(100, max(0, volume))]
        case .setShuffle(let enabled), .setRepeatContext(let enabled), .setRepeatTrack(let enabled):
            ["enabled": enabled]
        case .addToQueue(let uri): ["uri": uri]
        default: [:]
        }
    }

    /// The JSON text frame.
    func encoded() throws -> String {
        var message: [String: Any] = fields
        message["type"] = "command"
        message["command"] = name
        let data = try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// Repeat modes take two commands, in this order (from the WebSocket reference).
    static func setRepeat(_ mode: RepeatMode) -> [SoloistCommand] {
        switch mode {
        case .off: [.setRepeatTrack(false), .setRepeatContext(false)]
        case .context: [.setRepeatTrack(false), .setRepeatContext(true)]
        case .track: [.setRepeatContext(false), .setRepeatTrack(true)]
        }
    }
}
