import SwiftUI

/// An artist and their discography, grouped into Albums, Singles & EPs and Compilations.
/// No top tracks and no related artists, by design.
struct ArtistView: View {
    let id: String

    @Environment(AppModel.self) private var model
    @State private var artist: Artist?
    @State private var albums: [AlbumSummary] = []
    @State private var error: String?

    private static let groups: [(type: String, title: String)] = [
        ("album", "Albums"), ("single", "Singles & EPs"), ("compilation", "Compilations"),
    ]

    var body: some View {
        Group {
            if let artist {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        header(artist)
                        if albums.isEmpty {
                            Text("Spotify lists no albums or singles for this artist.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Self.groups, id: \.type) { group in
                            let items = albums.filter { ($0.albumType ?? "album") == group.type }
                            if !items.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(group.title).font(.title2.bold())
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 18, alignment: .top)],
                                              alignment: .leading, spacing: 18) {
                                        ForEach(items) { AlbumCard(album: $0) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if let error {
                LoadErrorView(message: error) { Task { await load() } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(artist?.name ?? "Artist")
        .task(id: id) { await load() }
    }

    private func header(_ artist: Artist) -> some View {
        HStack(alignment: .center, spacing: 20) {
            CoverArt(artist.images, size: 140, isRound: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("ARTIST").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(artist.name).font(.largeTitle.bold()).textSelection(.enabled)
                if let genres = artist.genres, !genres.isEmpty {
                    Text(genres.prefix(4).joined(separator: ", ")).foregroundStyle(.secondary)
                }
                HStack {
                    SaveButton(uri: artist.uri, style: .follow)
                    OpenInSpotifyButton(url: artist.externalUrls?.spotify ?? ContentLink.webURL(for: artist.uri))
                }
                .padding(.top, 6)
            }
        }
    }

    private func load() async {
        error = nil
        do {
            async let loadedArtist = model.api.artist(id: id)
            async let discography = model.api.artistAlbums(id: id)
            let (found, list) = try await (loadedArtist, discography)
            artist = found
            // Newest first.
            albums = list.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
        } catch is CancellationError {
        } catch {
            self.error = AppModel.message(for: error)
        }
    }
}
