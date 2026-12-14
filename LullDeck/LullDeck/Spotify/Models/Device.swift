import Foundation

/// A Spotify Connect device from `GET /me/player/devices`. Soloist shows up as type `Speaker`
/// under its `--device-name`, but only after `activate`.
nonisolated struct Device: Decodable, Sendable, Hashable {
    let id: String?
    let name: String
    let type: String?
    let isActive: Bool?
}

nonisolated struct DeviceList: Decodable, Sendable {
    let devices: LossyList<Device>
}
