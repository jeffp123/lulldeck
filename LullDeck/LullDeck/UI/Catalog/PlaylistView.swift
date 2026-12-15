import SwiftUI

/// A playlist. Your own (and collaborative) playlists can be edited: details, remove, reorder by drag.
/// If Spotify won't list another user's tracks, the header still offers Play.
struct PlaylistView: View {
    let id: String

    @Environment(AppModel.self) private var model
    @State private var playlist: PlaylistSummary?
    /// Tracks with their real positions in the playlist (episodes and empty entries take positions too).
    @State private var entries: [(position: Int, track: Track)] = []
    @State private var nextOffset: Int?
    /// False if Spotify sent null entries, which makes positions uncertain; reordering is then off.
    @State private var positionsReliable = true
    @State private var tracksUnavailable = false
    @State private var loadingMore = false
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var error: String?

    private var tracks: [Track] { entries.map(\.track) }

    var body: some View {
        Group {
            if let playlist {
                content(playlist)
            } else if let error {
                LoadErrorView(message: error) { Task { await load() } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .task(id: "\(id)-\(model.library.version)") { await load() }
    }

    private func content(_ playlist: PlaylistSummary) -> some View {
        let editable = model.library.canEdit(playlist)
        var reorder: ((IndexSet, Int) -> Void)?
        if editable && positionsReliable && nextOffset == nil {
            reorder = { source, destination in move(source, destination) }
        }
        let list = TrackList<AnyView, AnyView, AnyView>(
            tracks: tracks,
            play: { play(playlist, from: $0) },
            onReachEnd: { loadMore() },
            onMove: reorder,
            header: { AnyView(header(playlist, editable: editable)) },
            footer: { AnyView(footer) },
            extraMenu: { index in AnyView(removeItem(index, playlist, editable: editable)) })
        return list
            .sheet(isPresented: $editing) { PlaylistDetailsSheet(mode: .edit(playlist)) }
            .confirmationDialog(deleteTitle(playlist), isPresented: $confirmingDelete) {
                Button(model.library.isOwned(playlist) ? "Delete" : "Remove", role: .destructive) {
                    model.perform {
                        try await model.library.removePlaylist(playlist)
                        model.navigator.sidebar = .search
                    }
                }
            }
    }

    @ViewBuilder
    private func removeItem(_ index: Int, _ playlist: PlaylistSummary, editable: Bool) -> some View {
        if editable {
            Button("Remove from This Playlist") { remove(at: index, from: playlist) }
        }
    }

    private func deleteTitle(_ playlist: PlaylistSummary) -> String {
        model.library.isOwned(playlist) ? "Delete “\(playlist.name)”?" : "Remove “\(playlist.name)” from your library?"
    }

    @ViewBuilder
    private var footer: some View {
        if tracksUnavailable {
            Text("Spotify doesn't share this playlist's tracks with apps like LullDeck. Play still works.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
        } else if loadingMore {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        } else if entries.isEmpty, let playlist {
            Text(model.library.canEdit(playlist)
                 ? "This playlist is empty. Drag tracks onto it in the sidebar, or use “Add to Playlist”."
                 : "This playlist is empty.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
        }
    }

    private func header(_ playlist: PlaylistSummary, editable: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 20) {
            CoverArt(playlist.images, size: 180)
            VStack(alignment: .leading, spacing: 6) {
                Text(playlist.isPublic == true ? "PUBLIC PLAYLIST" : "PLAYLIST")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
                    .disabled(playlist.itemCount == 0)
                    if model.library.isOwned(playlist) {
                        Button("Edit Details…") { editing = true }
                    } else {
                        SaveButton(uri: playlist.uri, style: .follow)
                    }
                    OpenInSpotifyButton(url: playlist.externalUrls?.spotify ?? ContentLink.webURL(for: playlist.uri))
                    Menu {
                        Button(model.library.isOwned(playlist) ? "Delete Playlist…" : "Remove from Library…") {
                            confirmingDelete = true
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

    private func play(_ playlist: PlaylistSummary, from track: Track) {
        model.perform { try await model.engine.play(contextURI: playlist.uri, startingAt: track.uri) }
    }

    // MARK: Editing

    /// SwiftUI's destination and Spotify's `insert_before` both count positions before the move.
    private func move(_ source: IndexSet, _ destination: Int) {
        guard let playlist, let first = source.first, let last = source.last,
              last - first + 1 == source.count else { return }  // contiguous ranges only
        let from = entries[first].position
        let insertBefore = destination < entries.count ? entries[destination].position
                                                       : (entries.last?.position ?? -1) + 1
        var moved = entries.map(\.track)
        moved.move(fromOffsets: source, toOffset: destination)
        let positions = entries.map(\.position)
        entries = Array(zip(positions, moved)).map { (position: $0.0, track: $0.1) }
        let snapshot = self.playlist?.snapshotId
        model.perform {
            do {
                try await model.api.reorderPlaylist(id: playlist.id, from: from, length: source.count,
                                                    insertBefore: insertBefore, snapshotID: snapshot)
            } catch {
                await load()
                throw error
            }
        }
    }

    private func remove(at index: Int, from playlist: PlaylistSummary) {
        guard entries.indices.contains(index) else { return }
        let uri = entries[index].track.uri
        model.perform {
            try await model.api.removeFromPlaylist(id: playlist.id, uris: [uri], snapshotID: playlist.snapshotId)
            await load()
        }
    }

    // MARK: Loading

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
        entries = []
        nextOffset = 0
        positionsReliable = true
        tracksUnavailable = false
        await fetchPage()
    }

    private func loadMore() {
        guard nextOffset != nil, !loadingMore else { return }
        Task { await fetchPage() }
    }

    private func fetchPage() async {
        guard let offset = nextOffset else { return }
        let expectedCount = entries.count
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await model.api.playlistItems(id: id, offset: offset)
            // A reload (or another page request) may have moved on while this one was out; only the
            // page that's still expected next is added, so no page shows up twice.
            guard nextOffset == offset, entries.count == expectedCount else { return }
            if page.skippedItems > 0 { positionsReliable = false }
            for (index, item) in page.items.enumerated() {
                if let track = item.track { entries.append((page.offset + index, track)) }
            }
            nextOffset = page.hasMore ? page.offset + page.limit : nil
        } catch WebAPIError.http(let status, _) where status == 403 || status == 404 {
            tracksUnavailable = true
            nextOffset = nil
        } catch {
            nextOffset = nil
        }
    }
}
