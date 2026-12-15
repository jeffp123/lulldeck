import SwiftUI

/// The Classic playlist (mockup 04): FIND searches tracks; the list shows the queue, Liked Songs
/// or one of your playlists (LIBRARY); double-click plays.
struct ClassicPlaylistPanel: View {
    let list: ClassicListModel

    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin
    @State private var query = ""
    @State private var choosingSource = false

    var body: some View {
        let rows = list.rows(model: model)
        ClassicPanel(title: "LULLDECK PLAYLIST") {
            find
                .padding([.horizontal, .top], 8)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            ClassicRow(number: index + 1, row: row, selected: list.selection == row.id,
                                       playing: row.uri == model.engine.state.item?.uri) {
                                list.selection = row.id
                            } play: {
                                list.selection = row.id
                                list.play(row, model: model)
                            } addToQueue: {
                                model.perform { try await model.engine.addToQueue(uri: row.uri) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .overlay { emptyState(rows) }
                // A new source's first page brings a new first row: start at the top. A refresh of
                // the same list keeps its first row, so the scroll position stays.
                .onChange(of: rows.first?.id) { _, first in
                    if let first { proxy.scrollTo(first, anchor: .top) }
                }
            }
            .font(.lcd(skin, size: 14))
            .classicWell()
            .padding(8)
            footer(rows)
                .padding([.horizontal, .bottom], 8)
        }
        .task(id: model.isSignedIn) { list.reload(model: model) }
        .onChange(of: model.library.version) {
            if list.source == .likedSongs { list.reload(model: model) }
        }
        .onChange(of: model.engine.state.context?.uri) {
            if list.source == .queue { list.reload(model: model) }
        }
    }

    private var find: some View {
        HStack(spacing: 8) {
            PixelText("FIND", scale: 1.3, style: SkinColor.accent)
                .accessibilityHidden(true)
            TextField("Search tracks", text: $query)
                .textFieldStyle(.plain)
                .font(.lcd(skin, size: 15))
                .foregroundStyle(SkinColor.lcdText)
                .accessibilityLabel("Find tracks")
                .onSubmit { find(query) }
            if case .search = list.source {
                Button {
                    query = ""
                    list.show(previousSource, model: model)
                } label: { ClassicLabel("X") }
                    .buttonStyle(ClassicButtonStyle(width: 20, height: 18))
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .classicWell()
    }

    @State private var previousSource: ClassicListModel.Source = .likedSongs

    private func find(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if case .search = list.source {} else { previousSource = list.source }
        list.show(.search(trimmed), model: model)
    }

    @ViewBuilder
    private func emptyState(_ rows: [ClassicListModel.Row]) -> some View {
        if rows.isEmpty {
            let message: String? = if list.isLoading {
                "Loading…"
            } else if !model.isSignedIn, list.source != .queue {
                "Sign in to Spotify to see your library and search."
            } else if let error = list.error {
                error
            } else {
                switch list.source {
                case .queue: "Nothing up next. Play an album or playlist, or +ADD tracks."
                case .likedSongs: "No liked songs yet."
                case .playlist: "This playlist is empty."
                case .search: "No tracks found."
                }
            }
            if let message {
                Text(message)
                    .foregroundStyle(SkinColor.lcdText.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
    }

    private func footer(_ rows: [ClassicListModel.Row]) -> some View {
        let selected = rows.first { $0.id == list.selection }
        let total = rows.compactMap(\.durationMs).reduce(0, +)
        return HStack(spacing: 4) {
            Button {
                if let selected { model.perform { try await model.engine.addToQueue(uri: selected.uri) } }
            } label: { ClassicLabel("+ADD") }
                .disabled(selected == nil || model.engine.status != .ready)
                .help("Add the selected track to the queue")
            Button {
                guard let selected else { return }
                model.perform { try await list.remove(selected, model: model) }
            } label: { ClassicLabel("-REM") }
                .disabled(selected == nil || !list.canRemove(model: model))
                .help(list.source == .likedSongs ? "Remove from Liked Songs" : "Remove from this playlist")
            Button {
                model.newPlaylistRequest = NewPlaylistRequest(uris: selected.map { [$0.uri] } ?? [])
            } label: { ClassicLabel("NEW LIST") }
                .disabled(!model.isSignedIn)
                .help("New playlist")
            Button { choosingSource = true } label: { ClassicLabel("LIBRARY") }
                .help("Choose what this list shows")
                .popover(isPresented: $choosingSource, arrowEdge: .top) { sourcePicker }
            Spacer(minLength: 4)
            Text("\(rows.count) TRK · \(Formatting.duration(ms: total))")
                .font(.lcd(skin, size: 14))
                .foregroundStyle(SkinColor.lcdText)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(SkinColor.lcdBackground)
                .lineLimit(1)
        }
        .buttonStyle(ClassicButtonStyle(height: 24))
    }

    private var sourcePicker: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                sourceButton(.queue)
                sourceButton(.likedSongs)
                if !model.library.playlists.isEmpty {
                    Divider().padding(.vertical, 4)
                }
                ForEach(model.library.playlists) { playlist in
                    sourceButton(.playlist(id: playlist.id, name: playlist.name))
                }
            }
            .padding(8)
        }
        .frame(width: 260)
        .frame(maxHeight: 360)
        .task { if !model.library.playlistsLoaded { await model.library.loadPlaylists() } }
    }

    private func sourceButton(_ source: ClassicListModel.Source) -> some View {
        Button {
            choosingSource = false
            query = ""
            list.show(source, model: model)
        } label: {
            HStack {
                Text(source.title).lineLimit(1)
                Spacer()
                if source == list.source { Image(systemName: "checkmark") }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
    }
}

/// "12. Artist · Title       4:51"
private struct ClassicRow: View {
    let number: Int
    let row: ClassicListModel.Row
    let selected: Bool
    let playing: Bool
    let select: () -> Void
    let play: () -> Void
    let addToQueue: () -> Void

    @Environment(\.skin) private var skin

    var body: some View {
        let label = row.artists.isEmpty ? row.title : "\(row.artists) · \(row.title)"
        HStack(spacing: 8) {
            Text("\(number). \(label)")
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let duration = row.durationMs {
                Text(Formatting.duration(ms: duration))
            }
        }
        .foregroundStyle(selected || playing ? AnyShapeStyle(Color.white) : AnyShapeStyle(SkinColor.lcdText))
        .padding(.horizontal, 10)
        .padding(.vertical, 1)
        .background(selected ? ClassicPalette(skin: skin).selection : .clear)
        .contentShape(.rect)
        .onTapGesture(count: 2, perform: play)
        .simultaneousGesture(TapGesture().onEnded(select))
        .contextMenu {
            Button("Play", action: play)
            Button("Add to Queue", action: addToQueue)
            if let url = ContentLink.webURL(for: row.uri) {
                Link("Open in Spotify", destination: url)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Double-click to play")
        .accessibilityAction(named: "Play", play)
        .accessibilityAction(named: "Add to Queue", addToQueue)
    }
}
