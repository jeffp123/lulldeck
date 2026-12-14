import SwiftUI

/// What's playing and what comes next. Soloist can't reorder or remove queue entries, so this
/// shows and appends only (PLAN.md). Autoplay entries are never shown: they're recommendations.
struct QueueView: View {
    @Environment(AppModel.self) private var model

    private var engine: SoloistEngine { model.engine }

    var body: some View {
        let queued = engine.upcoming.filter { $0.source == .queue }
        let fromContext = engine.upcoming.filter { $0.source == .context }
        List {
            if let item = engine.state.item {
                Section("Now Playing") {
                    QueueRow(item: item, isCurrent: true)
                }
            }
            if !queued.isEmpty {
                Section("Next in Queue") {
                    ForEach(queued) { entry in
                        QueueRow(item: entry.item)
                    }
                }
            }
            if !fromContext.isEmpty {
                Section(contextTitle) {
                    ForEach(fromContext) { entry in
                        QueueRow(item: entry.item, play: playFromContext(entry))
                    }
                }
            }
        }
        .overlay {
            if engine.state.item == nil && queued.isEmpty && fromContext.isEmpty {
                ContentUnavailableView("Nothing Queued", systemImage: "list.bullet",
                                       description: Text("Use “Add to Queue” on any track, album or playlist."))
            }
        }
        .navigationTitle("Queue")
        .task(id: engine.status) {
            guard engine.status == .ready else { return }
            try? await engine.refreshQueue()
        }
    }

    private var contextTitle: String {
        if let name = engine.state.context?.name, !name.isEmpty { return "Next from \(name)" }
        return "Next Up"
    }

    /// Double-clicking an upcoming album or playlist track jumps there through the context.
    private func playFromContext(_ entry: QueueEntry) -> (() -> Void)? {
        guard let context = engine.state.context?.uri, !context.isEmpty else { return nil }
        return { [model] in
            model.perform { try await model.engine.play(contextURI: context, startingAt: entry.item.uri) }
        }
    }
}

/// One queue line: cover, title, artists, album and length, with Go To and Open in Spotify.
private struct QueueRow: View {
    let item: PlayableItem
    var isCurrent = false
    var play: (() -> Void)?

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            AsyncImage(url: item.covers["small"] ?? item.covers["default"] ?? item.largestCover) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 32, height: 32)
            .clipShape(.rect(cornerRadius: 2))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                Text(item.artistNames)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let album = item.albumName {
                Text(album)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 220, alignment: .leading)
            }
            Text(item.durationMs.map { Formatting.duration(ms: $0) } ?? "")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { play?() }
        .contextMenu {
            if let play {
                Button("Play from Here", action: play)
                Divider()
            }
            if let album = item.albumURI {
                Button("Go to Album") { model.navigator.open(uri: album) }
            }
            ForEach(item.creators, id: \.uri) { creator in
                Button(item.creators.count > 1 ? "Go to \(creator.name)" : "Go to Artist") {
                    model.navigator.open(uri: creator.uri)
                }
            }
            if let url = ContentLink.webURL(for: item.uri) {
                Divider()
                Link("Open in Spotify", destination: url)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Play from Here") { play?() }
    }
}
