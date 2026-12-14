import Foundation

/// The optional `name.json` next to a Shadertoy `name.glsl` (REFERENCE.md §4).
nonisolated struct ShadertoySidecar: Decodable, Equatable, Sendable {
    /// What feeds one of iChannel0 to iChannel3.
    enum Channel: String, Decodable, Sendable {
        case audio
        case bufferA
        case none
    }

    struct Pass: Decodable, Equatable, Sendable {
        /// The pass's source file, relative to the sidecar. Unused for the image pass.
        var file: String?
        var channels: [Channel]?
    }

    var title: String?
    var author: String?
    var license: String?
    var image: Pass?
    var bufferA: Pass?

    static let defaultImageChannels: [Channel] = [.audio]
    static let defaultBufferAChannels: [Channel] = [.audio, .bufferA]

    var imageChannels: [Channel] {
        Self.padded(image?.channels ?? Self.defaultImageChannels)
    }

    var bufferAChannels: [Channel] {
        Self.padded(bufferA?.channels ?? Self.defaultBufferAChannels)
    }

    /// Exactly four channels, extra ones dropped.
    private static func padded(_ channels: [Channel]) -> [Channel] {
        Array((channels + Array(repeating: .none, count: 4)).prefix(4))
    }

    static func decode(_ data: Data) throws -> ShadertoySidecar {
        try JSONDecoder().decode(ShadertoySidecar.self, from: data)
    }
}
