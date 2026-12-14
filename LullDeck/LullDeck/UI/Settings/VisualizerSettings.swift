import AppKit
import SwiftUI

/// Visualizer options: what gets captured, where it shows, your folders, and MilkDrop status.
struct VisualizerSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var visualizers = model.visualizers
        @Bindable var audio = model.visualizers.audio
        Form {
            Section {
                Toggle("Show the visualizer behind the Now Playing bar", isOn: $visualizers.showsInNowPlayingBar)
                Toggle("Show a small visualizer in the mini player", isOn: $visualizers.showsInMiniPlayer)
                Toggle("Visualize all system audio, not just LullDeck", isOn: $audio.systemWide)
                LabeledContent("Capture", value: captureSummary)
            } footer: {
                Text("LullDeck listens with a Core Audio tap only while a visualizer is on screen. Nothing is recorded, stored or sent anywhere.")
                    .foregroundStyle(.secondary)
            }
            Section("Your visualizers") {
                LabeledContent("Shadertoy shaders") {
                    Button("Show in Finder") { reveal(AppPaths.userShadertoy) }
                }
                LabeledContent("MilkDrop presets") {
                    Button("Show in Finder") { reveal(AppPaths.userMilkDrop) }
                }
                Text("Drop `.glsl` files (with an optional `.json` sidecar) or `.milk` presets into these folders. Changes load while the visualizer is showing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("MilkDrop (libprojectM 4)") {
                if let path = LDProjectMRenderer.libraryPath {
                    LabeledContent("Library", value: path)
                } else {
                    Text("Not installed, so MilkDrop presets are hidden. Build libprojectM 4 and put the dylib in one of:")
                        .foregroundStyle(.secondary)
                    ForEach(LDProjectMRenderer.searchPaths, id: \.self) { path in
                        Text(path).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var captureSummary: String {
        switch model.visualizers.audio.state {
        case .idle: "Off (no visualizer showing)"
        case .waitingForPlayer: "Waiting for Soloist"
        case .capturing: model.visualizers.audio.hearsOnlySilence ? "On, but hearing silence" : "On"
        case .failed(let message): "Failed: \(message)"
        }
    }

    private func reveal(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}
