import Foundation

/// A message from Soloist's WebSocket, decoded. Unknown types are kept, not treated as errors,
/// so a newer Soloist that adds events doesn't break LullDeck.
nonisolated enum SoloistEvent: Sendable, Equatable {
    case authState(loggedIn: Bool, isActive: Bool, deviceName: String?)
    case playbackState(PlaybackState)
    case trackChanged(PlayableItem?)
    case playbackChanged(PlaybackStatus)
    case volumeChanged(Int)
    case deviceChanged(isActive: Bool, deviceName: String?)
    case contextChanged(PlaybackContext?)
    case optionsChanged(shuffle: Bool, repeatMode: RepeatMode)
    case positionSync(PlaybackPosition)
    case queueChanged(previous: [QueueEntry], upcoming: [QueueEntry])
    case commandResult(command: String)
    case error(message: String)
    case unknown(type: String)

    static func decode(_ data: Data, receivedAt: Date = Date()) throws -> SoloistEvent {
        let raw = try JSONDecoder().decode(SoloistRawMessage.self, from: data)
        return raw.event(receivedAt: receivedAt)
    }
}

// MARK: - Wire format

/// One struct for every message shape; each event uses the fields it needs.
nonisolated struct SoloistRawMessage: Decodable, Sendable {
    let type: String
    let loggedIn: Bool?
    let isActive: Bool?
    let deviceName: String?
    let status: String?
    let item: SoloistEntity?
    let context: SoloistEntity?
    let position: Position?
    let volume: Double?
    let options: Options?
    let previous: LossyList<QueueItem>?
    let upcoming: LossyList<QueueItem>?
    let command: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case type, status, item, context, position, volume, options, previous, upcoming, command, message
        case loggedIn = "logged_in"
        case isActive = "is_active"
        case deviceName = "device_name"
    }

    struct Position: Decodable, Sendable {
        let positionMs: Double?
        let speed: Double?

        enum CodingKeys: String, CodingKey {
            case speed
            case positionMs = "position_ms"
        }
    }

    struct Options: Decodable, Sendable {
        let shuffle: Bool?
        let `repeat`: String?
    }

    struct QueueItem: Decodable, Sendable {
        let uid: String?
        let source: String?
        let item: SoloistEntity?
    }

    func event(receivedAt: Date) -> SoloistEvent {
        switch type {
        case "auth_state":
            return .authState(loggedIn: loggedIn ?? false, isActive: isActive ?? false, deviceName: deviceName)
        case "playback_state":
            return .playbackState(PlaybackState(
                status: Self.status(status),
                item: item?.playableItem,
                context: context?.playbackContext,
                position: position.map { Self.position($0, receivedAt) } ?? .zero,
                volume: Int((volume ?? 40).rounded()),
                isActiveDevice: isActive ?? false,
                shuffle: options?.shuffle ?? false,
                repeatMode: RepeatMode(rawValue: options?.repeat ?? "off") ?? .off))
        case "track_changed":
            return .trackChanged(item?.playableItem)
        case "playback_changed":
            return .playbackChanged(Self.status(status))
        case "volume_changed":
            return .volumeChanged(Int((volume ?? 0).rounded()))
        case "device_changed":
            return .deviceChanged(isActive: isActive ?? false, deviceName: deviceName)
        case "context_changed":
            return .contextChanged(context?.playbackContext)
        case "options_changed":
            return .optionsChanged(shuffle: options?.shuffle ?? false,
                                   repeatMode: RepeatMode(rawValue: options?.repeat ?? "off") ?? .off)
        case "position_sync":
            return .positionSync(position.map { Self.position($0, receivedAt) } ?? .zero)
        case "queue_changed":
            return .queueChanged(previous: Self.entries(previous), upcoming: Self.entries(upcoming))
        case "command_result":
            return .commandResult(command: command ?? "")
        case "error":
            return .error(message: message ?? "unknown error")
        default:
            return .unknown(type: type)
        }
    }

    private static func status(_ value: String?) -> PlaybackStatus {
        value.flatMap(PlaybackStatus.init(rawValue:)) ?? .idle
    }

    private static func position(_ raw: Position, _ receivedAt: Date) -> PlaybackPosition {
        PlaybackPosition(positionMs: Int(raw.positionMs ?? 0), speed: raw.speed ?? 0, receivedAt: receivedAt)
    }

    private static func entries(_ list: LossyList<QueueItem>?) -> [QueueEntry] {
        (list?.elements ?? []).compactMap { raw in
            guard let item = raw.item?.playableItem else { return nil }
            return QueueEntry(uid: raw.uid ?? item.uri,
                              source: QueueSource(rawValue: raw.source ?? "") ?? .unknown,
                              item: item)
        }
    }
}

/// Soloist's metadata envelope, used for every entity:
/// `{ uri, entity_type, decorations: { identity, creators, parent, visual_identity, playback } }`.
nonisolated struct SoloistEntity: Decodable, Sendable {
    let uri: String?
    let entityType: String?
    let decorations: Decorations?

    enum CodingKeys: String, CodingKey {
        case uri, decorations
        case entityType = "entity_type"
    }

    struct Decorations: Decodable, Sendable {
        let identity: Identity?
        let creators: [Reference]?
        let parent: Parent?
        let visualIdentity: VisualIdentity?
        let playback: Playback?

        enum CodingKeys: String, CodingKey {
            case identity, creators, parent, playback
            case visualIdentity = "visual_identity"
        }
    }

    struct Identity: Decodable, Sendable {
        let name: String?
    }

    /// A nested entity that only needs its URI and name (creators, parent album).
    struct Reference: Decodable, Sendable {
        let uri: String?
        let decorations: ReferenceDecorations?
    }

    struct ReferenceDecorations: Decodable, Sendable {
        let identity: Identity?
    }

    struct Parent: Decodable, Sendable {
        let entity: Reference?
    }

    struct VisualIdentity: Decodable, Sendable {
        let cover: [Cover]?
    }

    struct Cover: Decodable, Sendable {
        let url: URL?
        let size: String?
    }

    struct Playback: Decodable, Sendable {
        let durationMs: Int?

        enum CodingKeys: String, CodingKey {
            case durationMs = "duration_ms"
        }
    }

    /// Nil when there's no item (Soloist sends an empty envelope when idle).
    var playableItem: PlayableItem? {
        guard let uri, !uri.isEmpty else { return nil }
        let creators = (decorations?.creators ?? []).compactMap { reference -> PlayableItem.Creator? in
            guard let uri = reference.uri, let name = reference.decorations?.identity?.name else { return nil }
            return PlayableItem.Creator(uri: uri, name: name)
        }
        var covers: [String: URL] = [:]
        for cover in decorations?.visualIdentity?.cover ?? [] {
            if let url = cover.url { covers[cover.size ?? "default"] = url }
        }
        return PlayableItem(
            uri: uri,
            name: decorations?.identity?.name ?? "",
            creators: creators,
            albumName: decorations?.parent?.entity?.decorations?.identity?.name,
            albumURI: decorations?.parent?.entity?.uri,
            covers: covers,
            durationMs: decorations?.playback?.durationMs)
    }

    /// Nil for the empty context Soloist reports between contexts (`"uri": ""`).
    var playbackContext: PlaybackContext? {
        guard let uri, !uri.isEmpty else { return nil }
        return PlaybackContext(uri: uri,
                               entityType: entityType.flatMap { $0.isEmpty ? nil : $0 },
                               name: decorations?.identity?.name)
    }
}
