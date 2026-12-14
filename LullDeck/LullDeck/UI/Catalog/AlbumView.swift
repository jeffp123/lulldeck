import SwiftUI

/// An album: cover, title, artists, year, Play, then the tracklist. Tracks play in the album's context.
struct AlbumView: View {
    let id: String

    @Environment(AppModel.self) private var model
    @State private var album: Album?
    @State private var tracks: [Track] = []
    @State private var error: String?

    var body: some View {
        Group {
            if let album {
                TrackList(tracks: tracks, numbering: .trackNumber, showsAlbum: false,
                          play: { play(album, from: $0) }) {
                    header(album)
                } footer: {
                    footer(album)
                }
            } else if let error {
                LoadErrorView(message: error) { Task { await load() } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(album?.name ?? "Album")
        .task(id: id) { await load() }
    }

    private func header(_ album: Album) -> some View {
        HStack(alignment: .bottom, spacing: 20) {
            CoverArt(album.images, size: 180)
            VStack(alignment: .leading, spacing: 6) {
                Text(Formatting.albumType(album.albumType).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(album.name)
                    .font(.largeTitle.bold())
                    .lineLimit(2)
                    .textSelection(.enabled)
                ArtistLinks(artists: album.artists)
                Text(summary(album))
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Play", systemImage: "play.fill") {
                        model.perform { try await model.engine.play(uri: album.uri) }
                    }
                    .buttonStyle(.borderedProminent)
                    SaveButton(uri: album.uri)
                        .font(.title2)
                        .padding(.horizontal, 4)
                    OpenInSpotifyButton(url: album.externalUrls?.spotify ?? ContentLink.webURL(for: album.uri))
                    Menu {
                        AddToPlaylistMenu(uris: tracks.map(\.uri))
                        Button("Add All to Queue") {
                            let uris = tracks.map(\.uri)
                            model.perform { for uri in uris { try await model.engine.addToQueue(uri: uri) } }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("More")
                }
                .padding(.top, 6)
            }
        }
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private func footer(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let date = album.releaseDate { Text(date) }
            ForEach(album.copyrights ?? [], id: \.self) { Text($0.text) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.vertical, 12)
    }

    private func summary(_ album: Album) -> String {
        let length = tracks.reduce(0) { $0 + $1.durationMs }
        let count = album.totalTracks ?? tracks.count
        return [album.releaseYear, "\(count) \(count == 1 ? "track" : "tracks")", Formatting.totalLength(ms: length)]
            .compactMap(\.self).joined(separator: " · ")
    }

    private func play(_ album: Album, from track: Track) {
        model.perform { try await model.engine.play(contextURI: album.uri, startingAt: track.uri) }
    }

    private func load() async {
        error = nil
        do {
            let loaded = try await model.api.album(id: id)
            album = loaded
            tracks = loaded.tracks.items
            tracks = try await model.api.allTracks(of: loaded)
        } catch is CancellationError {
        } catch {
            if album == nil { self.error = AppModel.message(for: error) }
        }
    }
}

/// "Boards of Canada, Aphex Twin" as links to their pages.
struct ArtistLinks: View {
    let artists: [ArtistSummary]

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                if index > 0 { Text(", ").foregroundStyle(.secondary) }
                Button(artist.name) { model.navigator.open(.artist(id: artist.id)) }
                    .buttonStyle(.link)
                    .foregroundStyle(.primary)
            }
        }
        .font(.title3)
    }
}

/// The link back to Spotify that attribution requires.
struct OpenInSpotifyButton: View {
    let url: URL?

    var body: some View {
        if let url {
            Link(destination: url) {
                Label("Open in Spotify", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(.bordered)
        }
    }
}
