import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""
    @State private var editing: PlaylistSummary?
    @State private var removing: PlaylistSummary?

    var body: some View {
        @Bindable var navigator = model.navigator
        List(selection: $navigator.sidebar) {
            Text("LULLDECK")
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .tracking(3)
                .foregroundStyle(Color.lullAmber)
                .selectionDisabled()
                .padding(.bottom, 6)
            Label("Search", systemImage: "magnifyingglass")
                .tag(SidebarItem.search)
            Label("Queue", systemImage: "list.bullet")
                .tag(SidebarItem.queue)

            Section("Library") {
                Label("Liked Songs", systemImage: "heart").tag(SidebarItem.likedSongs)
                Label("Albums", systemImage: "square.stack").tag(SidebarItem.savedAlbums)
                Label("Artists", systemImage: "person.2").tag(SidebarItem.followedArtists)
            }

            Section {
                if model.library.playlists.count > 8 {
                    TextField("Filter", text: $filter)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .selectionDisabled()
                }
                ForEach(filteredPlaylists) { playlist in
                    PlaylistSidebarRow(playlist: playlist)
                        .tag(SidebarItem.playlist(id: playlist.id))
                        .contextMenu {
                            if model.library.isOwned(playlist) {
                                Button("Edit Details…") { editing = playlist }
                            }
                            Button(model.library.isOwned(playlist) ? "Delete Playlist…" : "Remove from Library…") {
                                removing = playlist
                            }
                        }
                }
                if model.library.playlistsLoaded && model.library.playlists.isEmpty {
                    Text("No playlists yet").foregroundStyle(.secondary).selectionDisabled()
                }
            } header: {
                HStack {
                    Text("Playlists")
                    Spacer()
                    Button("New Playlist", systemImage: "plus") {
                        model.newPlaylistRequest = NewPlaylistRequest()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help("New Playlist")
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        .sheet(item: $editing) { PlaylistDetailsSheet(mode: .edit($0)) }
        .confirmationDialog(removalTitle, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(removing.map(model.library.isOwned) == true ? "Delete" : "Remove", role: .destructive) {
                guard let playlist = removing else { return }
                model.perform {
                    try await model.library.removePlaylist(playlist)
                    if model.navigator.sidebar == .playlist(id: playlist.id) { model.navigator.sidebar = .search }
                }
            }
        }
    }

    private var filteredPlaylists: [PlaylistSummary] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return model.library.playlists }
        return model.library.playlists.filter { $0.name.localizedStandardContains(query) }
    }

    private var removalTitle: String {
        guard let playlist = removing else { return "" }
        return model.library.isOwned(playlist) ? "Delete “\(playlist.name)”?" : "Remove “\(playlist.name)” from your library?"
    }
}

/// A playlist in the sidebar. Editable playlists accept dropped tracks.
struct PlaylistSidebarRow: View {
    let playlist: PlaylistSummary

    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        Text(playlist.name)
            .lineLimit(1)
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(targeted ? Color.lullAmber.opacity(0.25) : .clear, in: .rect(cornerRadius: 4))
            .dropDestination(for: String.self) { uris, _ in
                let tracks = uris.filter { $0.hasPrefix("spotify:track:") || $0.hasPrefix("spotify:episode:") }
                guard model.library.canEdit(playlist), !tracks.isEmpty else { return false }
                model.perform { try await model.library.add(tracks, to: playlist) }
                return true
            } isTargeted: { targeted = $0 && model.library.canEdit(playlist) }
    }
}
