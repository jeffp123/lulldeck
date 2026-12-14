import SwiftUI

/// Cover, title and artists with Spotify attribution, transport controls, and a field to play
/// any URI or open.spotify.com link (for testing until Phase 2's browsing screens exist).
struct NowPlayingPanel: View {
    @Environment(AppModel.self) private var model
    @State private var link = ""
    @State private var error: String?

    private var engine: SoloistEngine { model.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = engine.state.item {
                HStack(alignment: .top, spacing: 12) {
                    AsyncImage(url: item.largestCover) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                    .frame(width: 96, height: 96)
                    .clipShape(.rect(cornerRadius: 4))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).font(.headline)
                        Text(item.artistNames).foregroundStyle(.secondary)
                        if let album = item.albumName {
                            Text(album).foregroundStyle(.secondary)
                        }
                        if let url = ContentLink.webURL(for: item.uri) {
                            Link("Open in Spotify", destination: url)
                                .font(.caption)
                        }
                        Text("Music and metadata from Spotify")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                Text("Nothing playing").foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                Button("Previous", systemImage: "backward.fill") { run { try await engine.skipPrevious() } }
                if engine.state.status.isAudible {
                    Button("Pause", systemImage: "pause.fill") { run { try await engine.pause() } }
                } else {
                    Button("Play", systemImage: "play.fill") { run { try await engine.resume() } }
                }
                Button("Next", systemImage: "forward.fill") { run { try await engine.skipNext() } }
            }
            .labelStyle(.iconOnly)
            .disabled(engine.status != .ready)

            HStack {
                TextField("Spotify link or URI (album, playlist, track)", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(playLink)
                Button("Play", action: playLink)
                    .disabled(engine.status != .ready || ContentLink.uri(from: link) == nil)
            }

            if let error {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func playLink() {
        guard let uri = ContentLink.uri(from: link) else { return }
        run { try await engine.play(uri: uri) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                error = nil
            } catch {
                self.error = AppModel.message(for: error)
            }
        }
    }
}
