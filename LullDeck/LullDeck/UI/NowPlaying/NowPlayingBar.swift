import SwiftUI

/// The bar along the bottom: what's playing (with attribution), transport, scrubber, volume.
struct NowPlayingBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin

    private var engine: SoloistEngine { model.engine }

    var body: some View {
        HStack(spacing: 16) {
            nowPlaying
                .frame(width: 280, alignment: .leading)
            VStack(spacing: 4) {
                transport
                Scrubber()
            }
            .frame(maxWidth: .infinity)
            options
                .frame(width: 280, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background { background }
        .overlay(alignment: .top) { Divider() }
    }

    /// The bar's material, with the current visualizer faintly behind it while something plays.
    private var background: some View {
        ZStack {
            Rectangle().fill(.bar)
            if model.visualizers.showsInNowPlayingBar, !model.navigator.showsNowPlaying, engine.state.item != nil {
                VisualizerSurface(model: model.visualizers, cyclesOnClick: false, reportsErrors: false)
                    .opacity(skin.visualizerOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var nowPlaying: some View {
        if let item = engine.state.item {
            HStack(spacing: 10) {
                Button {
                    if let album = item.albumURI { model.navigator.open(uri: album) }
                } label: {
                    AsyncImage(url: item.covers["default"] ?? item.largestCover) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .help("Go to album")
                .accessibilityLabel("Go to album")

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).lineLimit(1)
                    HStack(spacing: 0) {
                        ForEach(Array(item.creators.enumerated()), id: \.offset) { index, creator in
                            if index > 0 { Text(", ") }
                            Button(creator.name) { model.navigator.open(uri: creator.uri) }
                                .buttonStyle(.plain)
                        }
                        if let album = item.albumName {
                            Text(item.creators.isEmpty ? album : " · \(album)")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
        } else {
            Text(statusLine)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var statusLine: String {
        engine.status == .ready ? "Nothing playing" : "Soloist: \(engine.status.summary)"
    }

    private var transport: some View {
        HStack(spacing: 20) {
            Button("Previous", systemImage: "backward.fill") {
                model.perform { try await engine.skipPrevious() }
            }
            Button {
                togglePlayPause(model)
            } label: {
                Image(systemName: engine.state.status.isAudible ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 34, height: 34)
                    .foregroundStyle(Color.black.opacity(0.85))
                    .background(Circle().fill(SkinColor.accent))
            }
            .accessibilityLabel(engine.state.status.isAudible ? "Pause" : "Play")
            Button("Next", systemImage: "forward.fill") {
                model.perform { try await engine.skipNext() }
            }
        }
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .disabled(engine.status != .ready)
    }

    private var options: some View {
        HStack(spacing: 14) {
            Button("Shuffle", systemImage: "shuffle") {
                let enabled = !engine.state.shuffle
                model.perform { try await engine.setShuffle(enabled) }
            }
            .foregroundStyle(engine.state.shuffle ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.secondary))
            .help(engine.state.shuffle ? "Shuffle is on" : "Shuffle is off")

            Button("Repeat", systemImage: engine.state.repeatMode == .track ? "repeat.1" : "repeat") {
                let next: RepeatMode = switch engine.state.repeatMode {
                case .off: .context
                case .context: .track
                case .track: .off
                }
                model.perform { try await engine.setRepeat(next) }
            }
            .foregroundStyle(engine.state.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(SkinColor.accent))
            .help("Repeat: \(engine.state.repeatMode.rawValue)")

            Button("Now Playing", systemImage: "waveform.path") {
                model.navigator.showsNowPlaying.toggle()
            }
            .foregroundStyle(model.navigator.showsNowPlaying ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.secondary))
            .help("Now Playing and visualizer (⌘L)")

            Button("Mini Player", systemImage: "pip") {
                model.miniPlayer.toggle()
            }
            .foregroundStyle(model.miniPlayer.isVisible ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.secondary))
            .help(model.miniPlayer.isVisible ? "Hide the mini player (⌥⌘M)" : "Show the mini player (⌥⌘M)")

            if let uri = engine.state.item?.uri, let url = ContentLink.webURL(for: uri) {
                Link(destination: url) {
                    Image(systemName: "arrow.up.forward.app")
                }
                .foregroundStyle(.secondary)
                .help("Open in Spotify")
                .accessibilityLabel("Open in Spotify")
            }

            VolumeSlider()
        }
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .disabled(engine.status != .ready)
    }
}

@MainActor
func togglePlayPause(_ model: AppModel) {
    let engine = model.engine
    if engine.state.status.isAudible {
        model.perform { try await engine.pause() }
    } else {
        model.perform { try await engine.resume() }
    }
}

/// Position with LCD-style times. Soloist sends position anchors; this interpolates between them.
struct Scrubber: View {
    @Environment(AppModel.self) private var model
    @State private var dragValue: Double?

    var body: some View {
        let state = model.engine.state
        let duration = Double(state.item?.durationMs ?? 0)
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let live = Double(min(state.position.positionMs(at: context.date), Int(duration)))
            let shown = dragValue ?? live
            HStack(spacing: 8) {
                Text(Formatting.duration(ms: Int(shown)))
                    .frame(width: 52, alignment: .trailing)
                Slider(value: Binding(get: { shown }, set: { dragValue = $0 }),
                       in: 0...max(duration, 1)) { editing in
                    if !editing, let target = dragValue {
                        model.perform { try await model.engine.seek(toMs: Int(target)) }
                        // Keep showing the target until the next position anchor arrives.
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            dragValue = nil
                        }
                    }
                }
                .controlSize(.mini)
                .disabled(duration == 0)
                .accessibilityLabel("Position")
                Text(Formatting.duration(ms: Int(duration)))
                    .frame(width: 52, alignment: .leading)
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(SkinColor.lcdText)
        }
    }
}

struct VolumeSlider: View {
    @Environment(AppModel.self) private var model
    @State private var dragValue: Double?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: Binding(get: { dragValue ?? Double(model.engine.state.volume) },
                                  set: { dragValue = $0 }),
                   in: 0...100) { editing in
                if !editing, let target = dragValue {
                    model.perform { try await model.engine.setVolume(Int(target)) }
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        dragValue = nil
                    }
                }
            }
            .controlSize(.mini)
            .frame(width: 90)
            .accessibilityLabel("Volume")
        }
    }
}
