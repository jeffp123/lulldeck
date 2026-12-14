import SwiftUI

/// One track: number (or a speaker when it's the one playing), title, artists, album, length.
struct TrackRow: View {
    let track: Track
    let number: Int?
    var showsAlbum = true

    @Environment(AppModel.self) private var model

    private var isCurrent: Bool {
        model.engine.state.item?.uri == track.uri
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if isCurrent {
                    Image(systemName: model.engine.state.status.isAudible ? "speaker.wave.2.fill" : "speaker.fill")
                        .foregroundStyle(Color.lullAmber)
                } else if let number {
                    Text("\(number)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .frame(width: 26, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(track.name)
                        .foregroundStyle(isCurrent ? Color.lullAmber : .primary)
                        .lineLimit(1)
                    if track.explicit == true {
                        Text("E")
                            .font(.caption2.bold())
                            .padding(.horizontal, 3)
                            .background(.quaternary, in: .rect(cornerRadius: 2))
                            .accessibilityLabel("Explicit")
                    }
                }
                Text(track.artistNames)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showsAlbum, let album = track.album {
                Text(album.name)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 240, alignment: .leading)
            }

            Text(Formatting.duration(ms: track.durationMs))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .opacity(track.isPlayable == false ? 0.45 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
