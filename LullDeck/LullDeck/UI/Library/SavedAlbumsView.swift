import SwiftUI

/// Saved albums, most recently saved first.
struct SavedAlbumsView: View {
    @Environment(AppModel.self) private var model
    @State private var albums: [AlbumSummary] = []
    @State private var nextOffset: Int? = 0
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let error, albums.isEmpty {
                LoadErrorView(message: error) { Task { await reload() } }
            } else if albums.isEmpty && loading {
                LoadingView()
            } else if albums.isEmpty {
                ContentUnavailableView("No saved albums", systemImage: "square.stack",
                                       description: Text("Click the heart on an album to save it here."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 18, alignment: .top)],
                              alignment: .leading, spacing: 18) {
                        ForEach(albums) { album in
                            AlbumCard(album: album)
                                .onAppear { if album.id == albums.last?.id { loadMore() } }
                        }
                    }
                    .padding(24)
                }
            }
        }
        .navigationTitle("Albums")
        .task(id: model.library.version) { await reload() }
    }

    private func reload() async {
        nextOffset = 0
        await fetch(replacing: true)
    }

    private func loadMore() {
        guard nextOffset != nil, !loading else { return }
        Task { await fetch(replacing: false) }
    }

    private func fetch(replacing: Bool) async {
        guard let offset = nextOffset else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await model.api.savedAlbums(offset: offset)
            let found = page.items.compactMap(\.album)
            albums = replacing ? found : albums + found
            nextOffset = page.hasMore ? page.offset + page.limit : nil
            model.library.noteSaved(found.map(\.uri))
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = AppModel.message(for: error)
        }
    }
}
