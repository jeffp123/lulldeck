import SwiftUI

/// The main window in the Classic skin (mockup 04): the player and playlist on the left, the
/// visualizer on the right, on the skin's background. PL and VIS hide their panels.
struct ClassicMainView: View {
    @Environment(AppModel.self) private var model
    @State private var list = ClassicListModel()
    @AppStorage("classicShowsPlaylist") private var showsPlaylist = true
    @AppStorage("classicShowsVisualizer") private var showsVisualizer = true

    var body: some View {
        VStack(spacing: 0) {
            StatusBanner()
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    ClassicPlayerPanel(showsPlaylist: $showsPlaylist, showsVisualizer: $showsVisualizer)
                    if showsPlaylist {
                        ClassicPlaylistPanel(list: list)
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: 550)
                if showsVisualizer {
                    ClassicVisualizerPanel()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(SkinColor.text)
        .background(SkinColor.background)
        .environment(\.colorScheme, .dark)
        .frame(minWidth: showsVisualizer ? 920 : 582, minHeight: showsPlaylist ? 580 : 280)
        .sheet(item: Bindable(model).newPlaylistRequest) { request in
            PlaylistDetailsSheet(mode: .create(uris: request.uris))
        }
        .onKeyPress(.space) {
            guard model.engine.status == .ready else { return .ignored }
            togglePlayPause(model)
            return .handled
        }
    }
}

#Preview("Classic", traits: .fixedLayout(width: 1180, height: 760)) {
    let model = AppModel()
    model.skins.select(.classic)
    return ClassicMainView()
        .skinned(model.skins)
        .environment(model)
}
