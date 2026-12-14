import SwiftUI

/// A keyboard-friendly track list with an optional header that scrolls with it.
/// Return or double-click plays, ⌘Return adds to the queue, the context menu has the rest.
struct TrackList<Header: View, Footer: View>: View {
    let tracks: [Track]
    var numbering: Numbering = .position
    var showsAlbum = true
    let play: (Track) -> Void
    var onReachEnd: (() -> Void)?
    @ViewBuilder var header: () -> Header
    @ViewBuilder var footer: () -> Footer

    enum Numbering {
        case position
        /// Album track numbers, restarting on each disc.
        case trackNumber
        case none
    }

    @Environment(AppModel.self) private var model
    @State private var selection: Int?

    var body: some View {
        List(selection: $selection) {
            header()
                .listRowSeparator(.hidden)
                .selectionDisabled()
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                TrackRow(track: track, number: number(for: index, track), showsAlbum: showsAlbum)
                    .tag(index)
                    .onAppear {
                        if index == tracks.count - 1 { onReachEnd?() }
                    }
            }
            footer()
                .listRowSeparator(.hidden)
                .selectionDisabled()
        }
        .contextMenu(forSelectionType: Int.self) { indices in
            if let index = indices.first, tracks.indices.contains(index) {
                TrackMenu(track: tracks[index]) { play(tracks[index]) }
            }
        } primaryAction: { indices in
            if let index = indices.first, tracks.indices.contains(index) { play(tracks[index]) }
        }
        .onKeyPress(keys: [.return]) { press in
            guard press.modifiers.contains(.command), let selection, tracks.indices.contains(selection) else {
                return .ignored
            }
            let uri = tracks[selection].uri
            model.perform { try await model.engine.addToQueue(uri: uri) }
            return .handled
        }
    }

    private func number(for index: Int, _ track: Track) -> Int? {
        switch numbering {
        case .position: index + 1
        case .trackNumber: track.trackNumber ?? index + 1
        case .none: nil
        }
    }
}

extension TrackList where Footer == EmptyView {
    init(tracks: [Track], numbering: Numbering = .position, showsAlbum: Bool = true,
         play: @escaping (Track) -> Void, onReachEnd: (() -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header) {
        self.init(tracks: tracks, numbering: numbering, showsAlbum: showsAlbum, play: play,
                  onReachEnd: onReachEnd, header: header, footer: { EmptyView() })
    }
}
