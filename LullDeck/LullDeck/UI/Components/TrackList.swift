import SwiftUI

/// A keyboard-friendly track list with a header and footer that scroll with it.
/// Return or double-click plays, ⌘Return adds to the queue, the context menu has the rest.
/// Rows can be dragged onto a playlist in the sidebar, or reordered when `onMove` is set.
struct TrackList<Header: View, Footer: View, Extra: View>: View {
    let tracks: [Track]
    var numbering: Numbering = .position
    var showsAlbum = true
    let play: (Track) -> Void
    var onReachEnd: (() -> Void)?
    /// Reorder by drag (playlists you can edit). Disables dragging rows out.
    var onMove: ((IndexSet, Int) -> Void)?
    @ViewBuilder var header: () -> Header
    @ViewBuilder var footer: () -> Footer
    /// Extra context-menu items for the clicked row.
    @ViewBuilder var extraMenu: (Int) -> Extra

    enum Numbering {
        case position
        /// Album track numbers, restarting on each disc.
        case trackNumber
        case none
    }

    @Environment(AppModel.self) private var model
    @State private var selection: Set<Int> = []

    init(tracks: [Track], numbering: Numbering = .position, showsAlbum: Bool = true,
         play: @escaping (Track) -> Void, onReachEnd: (() -> Void)? = nil,
         onMove: ((IndexSet, Int) -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header,
         @ViewBuilder footer: @escaping () -> Footer,
         @ViewBuilder extraMenu: @escaping (Int) -> Extra) {
        self.tracks = tracks
        self.numbering = numbering
        self.showsAlbum = showsAlbum
        self.play = play
        self.onReachEnd = onReachEnd
        self.onMove = onMove
        self.header = header
        self.footer = footer
        self.extraMenu = extraMenu
    }

    var body: some View {
        List(selection: $selection) {
            header()
                .listRowSeparator(.hidden)
                .selectionDisabled()
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                row(index, track)
            }
            .onMove(perform: onMove)
            footer()
                .listRowSeparator(.hidden)
                .selectionDisabled()
        }
        .contextMenu(forSelectionType: Int.self) { indices in
            menu(for: indices)
        } primaryAction: { indices in
            if let index = indices.min(), tracks.indices.contains(index) { play(tracks[index]) }
        }
        .onKeyPress(keys: [.return]) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            let uris = selectedURIs(selection)
            guard !uris.isEmpty else { return .ignored }
            model.perform { for uri in uris { try await model.engine.addToQueue(uri: uri) } }
            return .handled
        }
        .task(id: tracks.count) {
            await model.library.checkSaved(tracks.filter { $0.isLocal != true }.map(\.uri))
        }
    }

    @ViewBuilder
    private func row(_ index: Int, _ track: Track) -> some View {
        let content = TrackRow(track: track, number: number(for: index, track), showsAlbum: showsAlbum)
            .tag(index)
            .onAppear {
                if index == tracks.count - 1 { onReachEnd?() }
            }
        if onMove == nil {
            content.draggable(track.uri)
        } else {
            content
        }
    }

    @ViewBuilder
    private func menu(for indices: Set<Int>) -> some View {
        let valid = indices.filter { tracks.indices.contains($0) }.sorted()
        if valid.count == 1, let index = valid.first {
            TrackMenu(track: tracks[index], play: { play(tracks[index]) }) { extraMenu(index) }
        } else if valid.count > 1 {
            let uris = selectedURIs(Set(valid))
            Button("Add \(valid.count) Tracks to Queue") {
                model.perform { for uri in uris { try await model.engine.addToQueue(uri: uri) } }
            }
            AddToPlaylistMenu(uris: uris)
            ForEach(valid.prefix(1), id: \.self) { extraMenu($0) }
        }
    }

    private func selectedURIs(_ indices: Set<Int>) -> [String] {
        indices.sorted().compactMap { tracks.indices.contains($0) && tracks[$0].isLocal != true ? tracks[$0].uri : nil }
    }

    private func number(for index: Int, _ track: Track) -> Int? {
        switch numbering {
        case .position: index + 1
        case .trackNumber: track.trackNumber ?? index + 1
        case .none: nil
        }
    }
}

extension TrackList where Extra == EmptyView {
    init(tracks: [Track], numbering: Numbering = .position, showsAlbum: Bool = true,
         play: @escaping (Track) -> Void, onReachEnd: (() -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header, @ViewBuilder footer: @escaping () -> Footer) {
        self.init(tracks: tracks, numbering: numbering, showsAlbum: showsAlbum, play: play,
                  onReachEnd: onReachEnd, onMove: nil, header: header, footer: footer, extraMenu: { _ in EmptyView() })
    }
}

extension TrackList where Footer == EmptyView, Extra == EmptyView {
    init(tracks: [Track], numbering: Numbering = .position, showsAlbum: Bool = true,
         play: @escaping (Track) -> Void, onReachEnd: (() -> Void)? = nil,
         @ViewBuilder header: @escaping () -> Header) {
        self.init(tracks: tracks, numbering: numbering, showsAlbum: showsAlbum, play: play,
                  onReachEnd: onReachEnd, onMove: nil, header: header, footer: { EmptyView() },
                  extraMenu: { _ in EmptyView() })
    }
}
