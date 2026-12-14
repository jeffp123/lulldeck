import SwiftUI

/// The Now Playing page (mockup 03): cover and track on the left, the big visualizer on the
/// right, and the installed visualizers underneath. Click the visualizer to cycle.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model

    private var visualizers: VisualizerModel { model.visualizers }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 32) {
                TrackPanel()
                    .frame(width: 300)
                stage
            }
            .padding(32)
            .frame(maxHeight: .infinity)
            .background(Color.stageBackground)

            VisualizerPicker()
        }
        .background(Color.pageBackground)
        .environment(\.colorScheme, .dark)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Back", systemImage: "chevron.left") { model.navigator.showsNowPlaying = false }
                    .help("Back")
            }
        }
        .onKeyPress(.escape) {
            model.navigator.showsNowPlaying = false
            return .handled
        }
    }

    private var stage: some View {
        VisualizerSurface(model: visualizers)
            .clipShape(.rect(cornerRadius: 6))
            .overlay(alignment: .topTrailing) { caption }
            .overlay { errorOverlay }
            .overlay(alignment: .bottom) { CaptureHint(audio: visualizers.audio) }
            .accessibilityLabel("Visualizer: \(visualizers.current?.title ?? "none"). Click to cycle.")
            .accessibilityAddTraits(.isButton)
    }

    private var caption: some View {
        Text("\(visualizers.current?.title ?? "No visualizers") · click to cycle".uppercased())
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .tracking(1.5)
            .foregroundStyle(Color.lullAmber)
            .padding(12)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var errorOverlay: some View {
        if let error = visualizers.error {
            ScrollView {
                Text(error)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(Color.black.opacity(0.75))
            .clipShape(.rect(cornerRadius: 6))
            .padding(40)
        }
    }
}

/// Cover, title, artist and album, the LCD time, and "Open in Spotify" (attribution).
private struct TrackPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.engine.state
        VStack(alignment: .leading, spacing: 10) {
            if let item = state.item {
                AsyncImage(url: item.largestCover) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
                .frame(width: 256, height: 256)
                .clipShape(.rect(cornerRadius: 6))
                .padding(.bottom, 12)

                Text(item.name)
                    .font(.system(size: 36, weight: .bold))
                    .lineLimit(2)
                Text(item.artistNames)
                    .font(.system(size: 15))
                    .foregroundStyle(Color(white: 0.79))
                if let album = item.albumName {
                    Text(album)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(white: 0.6))
                }
                LCDTime(state: state)
                    .padding(.top, 8)
                if let url = ContentLink.webURL(for: item.uri) {
                    Link(destination: url) {
                        Label("Open in Spotify", systemImage: "arrow.up.forward.app")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            } else {
                Text("Nothing playing")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(Color(white: 0.93))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "01:12 / 02:31" in the LCD style.
private struct LCDTime: View {
    let state: PlaybackState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = state.item?.durationMs ?? 0
            let position = min(state.position.positionMs(at: context.date), duration)
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(Formatting.duration(ms: position))
                    .font(.system(size: 44, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color.lullAmber)
                Text("/ \(Formatting.duration(ms: duration))")
                    .font(.system(size: 18, design: .monospaced))
                    .foregroundStyle(Color(white: 0.6))
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The installed visualizers as cards; the current one is outlined in amber.
private struct VisualizerPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let visualizers = model.visualizers
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("VISUALIZERS")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(Color(white: 0.6))
                Spacer()
                Text(footnote(visualizers))
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.55))
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(visualizers.items) { item in
                        VisualizerCard(item: item, isCurrent: item.id == visualizers.current?.id) {
                            visualizers.select(item)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: 74)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 18)
    }

    private func footnote(_ visualizers: VisualizerModel) -> String {
        let source = visualizers.audio.systemWide ? "a Core Audio tap on all system audio" : "a Core Audio tap on Soloist"
        let milkDrop = visualizers.milkDropAvailable ? "" : " · MilkDrop needs libprojectM 4 (see Settings)"
        return "Fed by \(source)\(milkDrop)"
    }
}

private struct VisualizerCard: View {
    let item: VisualizerItem
    let isCurrent: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: item.isMilkDrop ? "sparkles" : "waveform")
                    .foregroundStyle(isCurrent ? Color.lullAmber : Color(white: 0.6))
                Spacer(minLength: 0)
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(item.author ?? (item.origin == .user ? "Yours" : "LullDeck"))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(white: 0.55))
                    .lineLimit(1)
            }
            .padding(10)
            .frame(width: 170, height: 70, alignment: .leading)
            .background(Color.stageBackground, in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isCurrent ? Color.lullAmber : Color(white: 0.18), lineWidth: isCurrent ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(white: 0.93))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// Explains why the visualizer may be still: waiting for Soloist, failed, or no permission.
struct CaptureHint: View {
    let audio: AudioCapture

    var body: some View {
        if let text {
            Label(text, systemImage: "info.circle")
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.black.opacity(0.7), in: .capsule)
                .foregroundStyle(.white)
                .padding(12)
                .allowsHitTesting(false)
        }
    }

    private var text: String? {
        switch audio.state {
        case .failed(let message):
            return "Can't listen to the music: \(message)"
        case .waitingForPlayer:
            return "Waiting for Soloist to play something…"
        case .idle, .capturing:
            return audio.hearsOnlySilence
                ? "Hearing silence. Allow LullDeck in System Settings › Privacy & Security › Audio Recording."
                : nil
        }
    }
}

extension Color {
    static let stageBackground = Color(red: 0x10 / 255, green: 0x10 / 255, blue: 0x12 / 255)
    static let pageBackground = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)
}
