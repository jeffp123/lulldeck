import SwiftUI

/// The mini player's content (Modern skin). Full size: cover, track, LCD time, a small
/// visualizer, scrubber and transport. Shaded: one line. Double-click the background to switch.
struct MiniPlayerView: View {
    let controller: MiniPlayerController

    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin

    var body: some View {
        Group {
            if skin.style == .classic {
                ClassicMiniStrip(controller: controller)
            } else {
                modern
            }
        }
        .onChange(of: skin.style) { controller.resize() }
    }

    private var modern: some View {
        Group {
            if controller.isShaded { shade } else { full }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SkinColor.panel)
        .clipShape(.rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(Color(white: 0.2), lineWidth: 1)
        }
        .foregroundStyle(SkinColor.text)
        .environment(\.colorScheme, .dark)
        .contentShape(.rect)
        .onTapGesture(count: 2) { controller.toggleShade() }
        .contextMenu { menu }
    }

    // MARK: Full

    private var full: some View {
        let state = model.engine.state
        return VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                MiniCover(item: state.item, size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.item?.name ?? "Nothing playing")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(state.item?.artistNames ?? " ")
                        .font(.system(size: 11))
                        .foregroundStyle(SkinColor.secondaryText)
                        .lineLimit(1)
                    HStack(alignment: .bottom) {
                        MiniTime(state: state)
                            .font(.system(size: 20, design: .monospaced))
                        Spacer()
                        if model.visualizers.showsInMiniPlayer, state.item != nil {
                            VisualizerSurface(model: model.visualizers, cyclesOnClick: true, reportsErrors: false)
                                .frame(width: 84, height: 28)
                                .clipShape(.rect(cornerRadius: 3))
                        }
                    }
                }
                windowButtons
            }
            HStack(spacing: 14) {
                MiniTransport()
                Spacer()
                if let uri = state.item?.uri, let url = ContentLink.webURL(for: uri) {
                    Link(destination: url) { Image(systemName: "arrow.up.forward.app") }
                        .help("Open in Spotify")
                        .accessibilityLabel("Open in Spotify")
                        .foregroundStyle(SkinColor.secondaryText)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(10)
    }

    // MARK: Shade

    private var shade: some View {
        let state = model.engine.state
        return HStack(spacing: 8) {
            Text(stripTitle(state))
                .font(.system(size: 11))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            MiniTime(state: state)
                .font(.system(size: 11, design: .monospaced))
            MiniTransport(compact: true)
            windowButtons
        }
        .padding(.horizontal, 10)
    }

    private func stripTitle(_ state: PlaybackState) -> String {
        guard let item = state.item else { return "LullDeck" }
        return "\(item.artistNames) – \(item.name)"
    }

    // MARK: Chrome

    private var windowButtons: some View {
        HStack(spacing: 6) {
            Button(controller.isShaded ? "Expand" : "Shade", systemImage: controller.isShaded ? "chevron.down" : "chevron.up") {
                controller.toggleShade()
            }
            Button("Close", systemImage: "xmark") { controller.hide() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(SkinColor.secondaryText)
    }

    @ViewBuilder
    private var menu: some View {
        Button("Show LullDeck") { showMainWindow(model) }
        Button(controller.isShaded ? "Full Size" : "Window Shade") { controller.toggleShade() }
        Divider()
        Button("Close Mini Player") { controller.hide() }
    }
}

/// Brings the main window forward, reopening it if it was closed. The mini player panel and
/// the menu bar extra never activate the app by themselves.
@MainActor
func showMainWindow(_ model: AppModel) {
    NSApp.activate()
    model.openMainWindow?()
}

/// Previous, play/pause and next.
struct MiniTransport: View {
    var compact = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let engine = model.engine
        HStack(spacing: compact ? 8 : 14) {
            Button("Previous", systemImage: "backward.fill") { model.perform { try await engine.skipPrevious() } }
            Button(engine.state.status.isAudible ? "Pause" : "Play",
                   systemImage: engine.state.status.isAudible ? "pause.fill" : "play.fill") {
                togglePlayPause(model)
            }
            .font(compact ? nil : .title3)
            Button("Next", systemImage: "forward.fill") { model.perform { try await engine.skipNext() } }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.system(size: compact ? 10 : 13))
        .disabled(engine.status != .ready)
    }
}

/// The LCD-style elapsed time in amber.
struct MiniTime: View {
    let state: PlaybackState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = state.item?.durationMs ?? 0
            Text(Formatting.duration(ms: min(state.position.positionMs(at: context.date), duration)))
                .foregroundStyle(SkinColor.lcdText)
                .monospacedDigit()
        }
    }
}

/// Cover art for the small players.
struct MiniCover: View {
    let item: PlayableItem?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: item?.covers["default"] ?? item?.largestCover) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(Color(white: 0.15))
                .overlay { Image(systemName: "music.note").foregroundStyle(Color(white: 0.4)) }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}
