import SwiftUI

/// Cover art or an artist photo. Spotify's image CDN sends cache headers, so URLCache keeps these.
struct CoverArt: View {
    let images: [CoverImage]?
    var size: CGFloat
    var isRound = false

    init(_ images: [CoverImage]?, size: CGFloat, isRound: Bool = false) {
        self.images = images
        self.size = size
        self.isRound = isRound
    }

    var body: some View {
        AsyncImage(url: images?.best(forWidth: Int(size * 2))?.url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
                .overlay {
                    Image(systemName: isRound ? "person.fill" : "music.note")
                        .font(.system(size: size * 0.3))
                        .foregroundStyle(.tertiary)
                }
        }
        .frame(width: size, height: size)
        .clipShape(isRound ? AnyShape(Circle()) : AnyShape(.rect(cornerRadius: max(2, size / 40))))
        .accessibilityHidden(true)
    }
}
