import SwiftUI

/// Context-menu items for a track, shared by every list.
struct TrackMenu: View {
    let track: Track
    let play: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Play", action: play)
        Button("Add to Queue") {
            model.perform { try await model.engine.addToQueue(uri: track.uri) }
        }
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
