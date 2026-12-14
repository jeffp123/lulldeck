import SwiftUI

/// The menu bar extra's window: cover, track (with attribution), time, transport, and ways
/// back into the app. No suggestions, just what's playing.
struct MenuBarPlayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.engine.state
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                MiniCover(item: state.item, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.item?.name ?? "Nothing playing")
                        .font(.headline)
                        .lineLimit(1)
                    if let item = state.item {
                        Text(item.artistNames).lineLimit(1)
                        if let album = item.albumName {
                            Text(album).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } else {
                        Text(model.engine.status == .ready ? "Pick something in LullDeck." : model.engine.status.summary)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
            HStack {
                MiniTime(state: state)
                    .font(.system(.title3, design: .monospaced))
                Spacer()
                MiniTransport()
                    .foregroundStyle(.primary)
            }
            Divider()
            HStack {
                Button("Open LullDeck") { showMainWindow(model) }
                Button(model.miniPlayer.isVisible ? "Hide Mini Player" : "Mini Player") { model.miniPlayer.toggle() }
                Spacer()
                if let uri = state.item?.uri, let url = ContentLink.webURL(for: uri) {
                    Link(destination: url) { Image(systemName: "arrow.up.forward.app") }
                        .help("Open in Spotify")
                        .accessibilityLabel("Open in Spotify")
                }
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }
                    .labelStyle(.iconOnly)
                    .help("Quit LullDeck")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 300)
        .skinned(model.skins)
    }
}
