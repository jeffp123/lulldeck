import SwiftUI

/// Artists you follow (cursor-paged), alphabetical as Spotify returns them.
struct FollowedArtistsView: View {
    @Environment(AppModel.self) private var model
    @State private var artists: [Artist] = []
    @State private var after: String?
    @State private var hasMore = true
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let error, artists.isEmpty {
                LoadErrorView(message: error) { Task { await reload() } }
            } else if artists.isEmpty && loading {
                LoadingView()
            } else if artists.isEmpty {
                ContentUnavailableView("No followed artists", systemImage: "person.2",
                                       description: Text("Follow an artist from their page to see them here."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 170), spacing: 18, alignment: .top)],
                              alignment: .leading, spacing: 18) {
                        ForEach(artists) { artist in
                            ArtistCard(artist: artist)
                                .onAppear { if artist.id == artists.last?.id { loadMore() } }
                        }
                    }
                    .padding(24)
                }
            }
        }
        .navigationTitle("Artists")
        .task(id: model.library.version) { await reload() }
    }

    private func reload() async {
        after = nil
        hasMore = true
        await fetch(replacing: true)
    }

    private func loadMore() {
        guard hasMore, !loading else { return }
        Task { await fetch(replacing: false) }
    }

    private func fetch(replacing: Bool) async {
        loading = true
        defer { loading = false }
        do {
            let page = try await model.api.followedArtists(after: replacing ? nil : after)
            artists = replacing ? page.items.elements : artists + page.items.elements
            after = page.after
            hasMore = page.after != nil
            model.library.noteSaved(page.items.elements.map(\.uri))
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = AppModel.message(for: error)
        }
    }
}

struct ArtistCard: View {
    let artist: Artist
    var size: CGFloat = 140

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.navigator.open(.artist(id: artist.id))
        } label: {
            VStack(spacing: 6) {
                CoverArt(artist.images, size: size, isRound: true)
                Text(artist.name).lineLimit(1).frame(width: size)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(artist.name)
    }
}
