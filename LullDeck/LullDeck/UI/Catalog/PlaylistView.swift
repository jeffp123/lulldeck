import SwiftUI

/// A playlist's header and tracks (read-only until Phase 3). If Spotify won't list the tracks,
/// the header still offers Play.
struct PlaylistView: View {
    let id: String

    @Environment(AppModel.self) private var model
    @State private var playlist: PlaylistSummary?
    @State private var tracks: [Track] = []
    @State private var nextOffset: Int?
    @State private var tracksUnavailable = false
    @State private var loadingMore = false
    @State private var error: String?

    var body: some View {
        Group {
            if let playlist {
                TrackList(tracks: tracks, play: { play(playlist, from: $0) }, onReachEnd: loadMore) {
                    header(playlist)
                } footer: {
                    if tracksUnavailable {
                        Text("Spotify doesn't share this playlist's tracks with apps like LullDeck. Play still works.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    } else if loadingMore {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    }
                }
            } else if let error {
                LoadErrorView(message: error) { Task { await load() } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .task(id: id) { await load() }
    }

    private func header(_ playlist: PlaylistSummary) -> some View {
        HStack(alignment: .bottom, spacing: 20) {
            CoverArt(playlist.images, size: 180)
            VStack(alignment: .leading, spacing: 6) {
                Text("PLAYLIST").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(playlist.name).font(.largeTitle.bold()).lineLimit(2).textSelection(.enabled)
                if let description = playlist.description.map(Formatting.plainText(fromHTML:)), !description.isEmpty {
                    Text(description).foregroundStyle(.secondary).lineLimit(3)
                }
                Text([playlist.owner.displayName ?? playlist.owner.id,
                      playlist.itemCount.map { "\($0) \($0 == 1 ? "track" : "tracks")" }]
                    .compactMap(\.self).joined(separator: " · "))
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Play", systemImage: "play.fill") {
                        model.perform { try await model.engine.play(uri: playlist.uri) }
                    }
                    .buttonStyle(.borderedProminent)
                    OpenInSpotifyButton(url: playlist.externalUrls?.spotify ?? ContentLink.webURL(for: playlist.uri))
                }
                .padding(.top, 6)
            }
        }
        .padding(.vertical, 16)
    }

    private func play(_ playlist: PlaylistSummary, from track: Track) {
        model.perform { try await model.engine.play(contextURI: playlist.uri, startingAt: track.uri) }
    }

    private func load() async {
        error = nil
        do {
            playlist = try await model.api.playlist(id: id)
        } catch is CancellationError {
            return
        } catch {
            self.error = AppModel.message(for: error)
            return
        }
        tracks = []
        nextOffset = 0
        tracksUnavailable = false
        await fetchPage()
    }

    private func loadMore() {
        guard nextOffset != nil, !loadingMore else { return }
        Task { await fetchPage() }
    }

    private func fetchPage() async {
        guard let offset = nextOffset else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await model.api.playlistItems(id: id, offset: offset)
            tracks += page.items.compactMap(\.track)
            nextOffset = page.hasMore ? page.offset + page.limit : nil
        } catch WebAPIError.http(let status, _) where status == 403 || status == 404 {
            tracksUnavailable = true
            nextOffset = nil
        } catch {
            nextOffset = nil
        }
    }
}
