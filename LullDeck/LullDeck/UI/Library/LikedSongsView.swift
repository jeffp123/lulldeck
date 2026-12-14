import SwiftUI

/// Liked Songs, newest first. Plays as your collection, starting at the chosen track.
struct LikedSongsView: View {
    @Environment(AppModel.self) private var model
    @State private var tracks: [Track] = []
    @State private var total = 0
    @State private var nextOffset: Int? = 0
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let error, tracks.isEmpty {
                LoadErrorView(message: error) { Task { await reload() } }
            } else if tracks.isEmpty && loading {
                LoadingView()
            } else if tracks.isEmpty {
                ContentUnavailableView("No liked songs yet", systemImage: "heart",
                                       description: Text("Click the heart next to a track to save it here."))
            } else {
                TrackList(tracks: tracks, play: play, onReachEnd: loadMore) {
                    LibraryHeader(title: "Liked Songs", systemImage: "heart.fill",
                                  subtitle: "\(total) \(total == 1 ? "track" : "tracks")") {
                        if let first = tracks.first { play(first) }
                    }
                }
            }
        }
        .navigationTitle("Liked Songs")
        .task(id: model.library.version) { await reload() }
    }

    private var collectionURI: String? {
        model.account.map { "spotify:user:\($0.id):collection" }
    }

    private func play(_ track: Track) {
        guard let collection = collectionURI else {
            model.perform { try await model.engine.play(uri: track.uri) }
            return
        }
        model.perform { try await model.engine.play(contextURI: collection, startingAt: track.uri) }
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
            let page = try await model.api.savedTracks(offset: offset)
            let found = page.items.compactMap(\.track)
            tracks = replacing ? found : tracks + found
            total = page.total
            nextOffset = page.hasMore ? page.offset + page.limit : nil
            model.library.noteSaved(found.map(\.uri))
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = AppModel.message(for: error)
        }
    }
}

/// Header for library pages: a symbol tile, title, count and Play.
struct LibraryHeader: View {
    let title: String
    let systemImage: String
    let subtitle: String
    let play: () -> Void
    @Environment(\.skin) private var skin

    var body: some View {
        let accent = skin.colors.accent.color
        HStack(alignment: .bottom, spacing: 20) {
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [accent, accent.opacity(0.4)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 140, height: 140)
                .overlay { Image(systemName: systemImage).font(.system(size: 48)).foregroundStyle(.white) }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.largeTitle.bold())
                Text(subtitle).foregroundStyle(.secondary)
                Button("Play", systemImage: "play.fill", action: play)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 6)
            }
        }
        .padding(.vertical, 16)
    }
}
