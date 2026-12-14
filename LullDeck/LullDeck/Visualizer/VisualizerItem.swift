import Foundation

/// One visualizer the user can cycle to: a Shadertoy shader or a MilkDrop preset.
nonisolated struct VisualizerItem: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case shadertoy(ShadertoyFiles)
        case milkDrop(preset: URL, textureFolders: [URL])
    }

    enum Origin: String, Hashable, Sendable {
        case bundled
        case user
    }

    /// Stable across launches, so the chosen visualizer can be remembered.
    let id: String
    let title: String
    let author: String?
    let kind: Kind
    let origin: Origin
    /// Latest modification date of every file the visualizer reads; a change means reload.
    let modified: Date

    var isMilkDrop: Bool {
        if case .milkDrop = kind { true } else { false }
    }
}

/// The files that make up one Shadertoy visualizer.
nonisolated struct ShadertoyFiles: Hashable, Sendable {
    let image: URL
    let sidecar: URL?
    let bufferA: URL?

    var all: [URL] { [image] + [sidecar, bufferA].compactMap(\.self) }
}
