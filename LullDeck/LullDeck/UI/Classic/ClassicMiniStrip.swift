import SwiftUI

/// The Classic mini player: Winamp's one-line "window shade" strip, 600 × 34, always on top.
struct ClassicMiniStrip: View {
    let controller: MiniPlayerController

    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin

    var body: some View {
        let state = model.engine.state
        let engine = model.engine
        HStack(spacing: 8) {
            PixelText("LULLDECK", scale: 1.3, style: SkinColor.accent)
                .accessibilityHidden(true)
            ClassicCover(item: state.item, size: 22)
            ClassicMarquee(text: title(state), font: .lcd(skin, size: 13))
                .foregroundStyle(SkinColor.lcdText)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(SkinColor.lcdBackground)
            MiniTime(state: state)
                .font(.lcd(skin, size: 14))
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(SkinColor.lcdBackground)
            HStack(spacing: 2) {
                Button { model.perform { try await engine.skipPrevious() } } label: { ClassicLabel("|<", scale: 1.2) }
                    .accessibilityLabel("Previous")
                Button { togglePlayPause(model) } label: {
                    ClassicLabel(state.status.isAudible ? "||" : "▶", scale: 1.2)
                }
                .accessibilityLabel(state.status.isAudible ? "Pause" : "Play")
                Button { model.perform { try await engine.skipNext() } } label: { ClassicLabel(">|", scale: 1.2) }
                    .accessibilityLabel("Next")
            }
            .buttonStyle(ClassicButtonStyle(width: 26, height: 22))
            .disabled(engine.status != .ready)
            Button { controller.hide() } label: { ClassicLabel("X", scale: 1.2) }
                .buttonStyle(ClassicButtonStyle(width: 18, height: 18))
                .accessibilityLabel("Close mini player")
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ClassicPalette(skin: skin).titleBar)
        .bevel()
        .environment(\.colorScheme, .dark)
        .contextMenu {
            Button("Show LullDeck") { showMainWindow(model) }
            Divider()
            Button("Close Mini Player") { controller.hide() }
        }
    }

    private func title(_ state: PlaybackState) -> String {
        guard let item = state.item else { return "LullDeck" }
        return item.artistNames.isEmpty ? item.name : "\(item.artistNames) · \(item.name)"
    }
}
