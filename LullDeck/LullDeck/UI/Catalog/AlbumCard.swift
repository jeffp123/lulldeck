import SwiftUI

/// A cover with title and "year · type" underneath; opens the album.
struct AlbumCard: View {
    let album: AlbumSummary
    var size: CGFloat = 150

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.navigator.open(.album(id: album.id))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                CoverArt(album.images, size: size)
                Text(album.name)
                    .lineLimit(1)
                    .frame(width: size, alignment: .leading)
                Text([album.releaseYear, Formatting.albumType(album.albumType)].compactMap(\.self).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play") { model.perform { try await model.engine.play(uri: album.uri) } }
            Button(model.library.isSaved(album.uri) == true ? "Remove from Library" : "Save to Library") {
                model.perform { try await model.library.toggleSaved(album.uri) }
            }
            if let url = album.externalUrls?.spotify ?? ContentLink.webURL(for: album.uri) {
                Link("Open in Spotify", destination: url)
            }
        }
        .accessibilityLabel("\(album.name), \(album.releaseYear ?? "")")
    }
}
