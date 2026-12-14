import SwiftUI

/// One field, scope chips, and a single keyboard-navigable list of results.
/// ↓ from the field moves into the results; Return plays a track or opens anything else.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Field?
    @State private var selection: String?

    private enum Field { case query, results }

    var body: some View {
        @Bindable var search = model.search
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search tracks, albums, artists and playlists", text: $search.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focus, equals: .query)
                    .onSubmit(activateFirst)
                    .onKeyPress(.downArrow) {
                        guard let first = hitIDs.first else { return .ignored }
                        selection = first
                        focus = .results
                        return .handled
                    }
                if search.isLoading { ProgressView().controlSize(.small) }
                Text("⌘F").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(focus == .query ? Color.lullAmber.opacity(0.8) : .clear, lineWidth: 1.5)
            }

            Picker("Scope", selection: $search.scope) {
                ForEach(SearchModel.Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding([.horizontal, .top], 20)
        .navigationTitle("Search")
        .onAppear { focus = .query }
        .onChange(of: model.navigator.searchFocusRequest) { focus = .query }
    }

    @ViewBuilder
    private var content: some View {
        let search = model.search
        if let uri = search.pastedURI {
            pastedLink(uri)
        } else if search.trimmedQuery.isEmpty {
            ContentUnavailableView("Search Spotify", systemImage: "magnifyingglass",
                                   description: Text("Find tracks, albums, artists and playlists. You can also paste a Spotify link."))
        } else if let error = search.error, search.isEmpty {
            ContentUnavailableView("Search failed", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if search.isEmpty && !search.isLoading && search.resultsQuery == search.trimmedQuery {
            ContentUnavailableView.search(text: search.trimmedQuery)
        } else {
            results
        }
    }

    private var results: some View {
        let search = model.search
        return List(selection: $selection) {
            if !search.tracks.isEmpty {
                Section {
                    ForEach(Array(search.tracks.enumerated()), id: \.offset) { index, track in
                        TrackRow(track: track, number: index + 1)
                            .tag("track:\(index)")
                            .onAppear { reachedRow(index, of: search.tracks.count) }
                    }
                    if search.scope == .all, search.tracks.count >= WebAPIClient.searchPageSize {
                        Button("More tracks") { search.scope = .tracks }
                            .buttonStyle(.link)
                            .selectionDisabled()
                    }
                } header: { sectionHeader("Tracks") }
            }
            if !search.albums.isEmpty {
                Section {
                    ForEach(Array(search.albums.enumerated()), id: \.element.id) { index, album in
                        EntityRow(images: album.images, title: album.name,
                                  subtitle: [Formatting.albumType(album.albumType), album.releaseYear,
                                             album.artists.map(\.name).joined(separator: ", ")]
                                      .compactMap(\.self).joined(separator: " · "))
                            .tag("album:\(album.id)")
                            .onAppear { reachedRow(index, of: search.albums.count) }
                    }
                } header: { sectionHeader("Albums") }
            }
            if !search.artists.isEmpty {
                Section {
                    ForEach(Array(search.artists.enumerated()), id: \.element.id) { index, artist in
                        EntityRow(images: artist.images, title: artist.name, subtitle: "Artist", isRound: true)
                            .tag("artist:\(artist.id)")
                            .onAppear { reachedRow(index, of: search.artists.count) }
                    }
                } header: { sectionHeader("Artists") }
            }
            if !search.playlists.isEmpty {
                Section {
                    ForEach(Array(search.playlists.enumerated()), id: \.element.id) { index, playlist in
                        EntityRow(images: playlist.images, title: playlist.name,
                                  subtitle: "Playlist · \(playlist.owner.displayName ?? playlist.owner.id)")
                            .tag("playlist:\(playlist.id)")
                            .onAppear { reachedRow(index, of: search.playlists.count) }
                    }
                } header: { sectionHeader("Playlists") }
            }
        }
        .focused($focus, equals: .results)
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first { menu(for: id) }
        } primaryAction: { ids in
            if let id = ids.first { activate(id) }
        }
        .onKeyPress(keys: [.return]) { press in
            guard press.modifiers.contains(.command), let selection, let track = track(for: selection) else {
                return .ignored
            }
            model.perform { try await model.engine.addToQueue(uri: track.uri) }
            return .handled
        }
    }

    private func pastedLink(_ uri: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spotify link").font(.headline)
            Text(uri).font(.body.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Button("Play", systemImage: "play.fill") {
                    model.perform { try await model.engine.play(uri: uri) }
                }
                .buttonStyle(.borderedProminent)
                if let route = Route(uri: uri) {
                    Button("Open") { model.navigator.open(route) }
                }
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func menu(for id: String) -> some View {
        if let track = track(for: id) {
            TrackMenu(track: track) { activate(id) }
        } else if let uri = uri(for: id) {
            Button("Open") { activate(id) }
            Button("Play") { model.perform { try await model.engine.play(uri: uri) } }
            if let url = ContentLink.webURL(for: uri) {
                Link("Open in Spotify", destination: url)
            }
        }
    }

    // MARK: Actions

    /// IDs of the rows in display order, for ↓ and Return from the field.
    private var hitIDs: [String] {
        let search = model.search
        return search.tracks.indices.map { "track:\($0)" }
            + search.albums.map { "album:\($0.id)" }
            + search.artists.map { "artist:\($0.id)" }
            + search.playlists.map { "playlist:\($0.id)" }
    }

    private func activateFirst() {
        if let uri = model.search.pastedURI {
            model.perform { try await model.engine.play(uri: uri) }
        } else if let first = hitIDs.first {
            activate(first)
        }
    }

    /// Tracks play (on their own; playback stops when they end). Everything else opens.
    private func activate(_ id: String) {
        if let track = track(for: id) {
            model.perform { try await model.engine.play(uri: track.uri) }
        } else if let uri = uri(for: id) {
            model.navigator.open(uri: uri)
        }
    }

    private func track(for id: String) -> Track? {
        guard id.hasPrefix("track:"), let index = Int(id.dropFirst(6)),
              model.search.tracks.indices.contains(index) else { return nil }
        return model.search.tracks[index]
    }

    private func uri(for id: String) -> String? {
        let parts = id.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, parts[0] != "track" else { return nil }
        return "spotify:\(parts[0]):\(parts[1])"
    }

    private func reachedRow(_ index: Int, of count: Int) {
        if index == count - 1 { model.search.loadMore() }
    }
}

/// An album, artist or playlist row in search results.
struct EntityRow: View {
    let images: [CoverImage]?
    let title: String
    let subtitle: String
    var isRound = false

    var body: some View {
        HStack(spacing: 10) {
            CoverArt(images, size: 40, isRound: isRound)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
