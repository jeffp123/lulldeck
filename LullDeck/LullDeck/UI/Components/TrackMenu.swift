import SwiftUI

/// Context-menu items for a track, shared by every list. `extra` adds list-specific items
/// (for example "Remove from This Playlist").
struct TrackMenu<Extra: View>: View {
    let track: Track
    let play: () -> Void
    @ViewBuilder var extra: () -> Extra

    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Play", action: play)
        Button("Add to Queue") {
            model.perform { try await model.engine.addToQueue(uri: track.uri) }
        }
        Divider()
        if track.isLocal != true {
            AddToPlaylistMenu(uris: [track.uri])
            Button(model.library.isSaved(track.uri) == true ? "Remove from Liked Songs" : "Save to Liked Songs") {
                model.perform { try await model.library.toggleSaved(track.uri) }
            }
        }
        extra()
        Divider()
        if let album = track.album {
            Button("Go to Album") { model.navigator.open(.album(id: album.id)) }
        }
        ForEach(track.artists) { artist in
            Button(track.artists.count > 1 ? "Go to \(artist.name)" : "Go to Artist") {
                model.navigator.open(.artist(id: artist.id))
            }
        }
        Divider()
        if let url = track.externalUrls?.spotify ?? ContentLink.webURL(for: track.uri) {
            Link("Open in Spotify", destination: url)
        }
    }
}

extension TrackMenu where Extra == EmptyView {
    init(track: Track, play: @escaping () -> Void) {
        self.init(track: track, play: play, extra: { EmptyView() })
    }
}

/// "Add to Playlist ›" with your editable playlists and "New Playlist…".
struct AddToPlaylistMenu: View {
    let uris: [String]

    @Environment(AppModel.self) private var model

    var body: some View {
        Menu("Add to Playlist") {
            Button("New Playlist…") { model.newPlaylistRequest = NewPlaylistRequest(uris: uris) }
            Divider()
            ForEach(model.library.editablePlaylists) { playlist in
                Button(playlist.name) {
                    model.perform { try await model.library.add(uris, to: playlist) }
                }
            }
        }
        .disabled(uris.isEmpty)
    }
}
