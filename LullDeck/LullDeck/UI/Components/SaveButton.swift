import SwiftUI

/// A heart for a track or album, or Follow for an artist. Shows nothing until the state is known.
struct SaveButton: View {
    let uri: String
    var style: Style = .heart

    enum Style { case heart, follow }

    @Environment(AppModel.self) private var model

    var body: some View {
        let saved = model.library.isSaved(uri)
        Group {
            switch style {
            case .heart:
                Button {
                    toggle()
                } label: {
                    Image(systemName: saved == true ? "heart.fill" : "heart")
                        .foregroundStyle(saved == true ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.plain)
                .help(saved == true ? "Remove from your library" : "Save to your library")
                .accessibilityLabel(saved == true ? "Remove from library" : "Save to library")
            case .follow:
                Button(saved == true ? "Following" : "Follow", action: toggle)
                    .buttonStyle(.bordered)
            }
        }
        .opacity(saved == nil ? 0 : 1)
        .disabled(saved == nil)
        .task(id: uri) { await model.library.checkSaved([uri]) }
    }

    private func toggle() {
        model.perform { try await model.library.toggleSaved(uri) }
    }
}
