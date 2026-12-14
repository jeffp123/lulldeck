import SwiftUI

/// Menu-bar commands: ⌘F search, and a Controls menu like Music's.
struct PlaybackCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Search") { model.navigator.focusSearch() }
                .keyboardShortcut("f")
            Button(model.navigator.showsNowPlaying ? "Hide Now Playing" : "Show Now Playing") {
                model.navigator.showsNowPlaying.toggle()
            }
            .keyboardShortcut("l")
            Button(model.miniPlayer.isVisible ? "Hide Mini Player" : "Show Mini Player") {
                model.miniPlayer.toggle()
            }
            .keyboardShortcut("m", modifiers: [.command, .option])
            Picker("Skin", selection: Binding(get: { model.skins.current }, set: { model.skins.select($0) })) {
                ForEach(model.skins.skins) { Text($0.name).tag($0) }
            }
            Button("Next Visualizer") { model.visualizers.cycle() }
                .keyboardShortcut("]")
            Button("Previous Visualizer") { model.visualizers.cycle(by: -1) }
                .keyboardShortcut("[")
        }
        CommandMenu("Controls") {
            Button(model.engine.state.status.isAudible ? "Pause" : "Play") { togglePlayPause(model) }
                .disabled(model.engine.status != .ready)
            Button("Next") { model.perform { try await model.engine.skipNext() } }
                .keyboardShortcut(.rightArrow)
                .disabled(model.engine.status != .ready)
            Button("Previous") { model.perform { try await model.engine.skipPrevious() } }
                .keyboardShortcut(.leftArrow)
                .disabled(model.engine.status != .ready)
            Divider()
            Button("Volume Up") { changeVolume(by: 10) }
                .keyboardShortcut(.upArrow)
                .disabled(model.engine.status != .ready)
            Button("Volume Down") { changeVolume(by: -10) }
                .keyboardShortcut(.downArrow)
                .disabled(model.engine.status != .ready)
            Divider()
            Toggle("Stop When an Album or Playlist Ends", isOn: Bindable(model.engine).stopsAtContextEnd)
        }
    }

    private func changeVolume(by step: Int) {
        let target = min(100, max(0, model.engine.state.volume + step))
        model.perform { try await model.engine.setVolume(target) }
    }
}
