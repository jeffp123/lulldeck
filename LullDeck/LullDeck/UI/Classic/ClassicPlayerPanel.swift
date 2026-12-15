import SwiftUI

/// The Classic main player (mockup 04): LED time and spectrum, scrolling title, cover with the
/// link back to Spotify, volume, seek bar, transport and the panel toggles.
struct ClassicPlayerPanel: View {
    @Binding var showsPlaylist: Bool
    @Binding var showsVisualizer: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.skin) private var skin

    private var engine: SoloistEngine { model.engine }

    var body: some View {
        ClassicPanel(title: "LULLDECK") {
            HStack(alignment: .top, spacing: 10) {
                lcd
                VStack(alignment: .leading, spacing: 8) {
                    ClassicMarquee(text: marqueeText, font: .lcd(skin, size: 15))
                        .foregroundStyle(SkinColor.lcdText)
                        .padding(.horizontal, 6)
                        .frame(height: 26)
                        .classicWell()
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 10) {
                            chips
                            volume
                        }
                        ClassicCover(item: engine.state.item, size: 62)
                    }
                }
            }
            .padding(10)
            ClassicSeekBar()
                .padding(.horizontal, 10)
            HStack(spacing: 4) {
                transport
                Spacer(minLength: 8)
                toggles
            }
            .padding(10)
        }
    }

    // MARK: LCD

    private var lcd: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ClassicStatusGlyph(status: engine.state.status)
                ClassicElapsed(state: engine.state)
            }
            ClassicSpectrum(audio: model.visualizers.audio)
                .frame(height: 34)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 200, height: 104, alignment: .topLeading)
        .classicWell()
    }

    private var marqueeText: String {
        guard let item = engine.state.item else {
            return engine.status == .ready ? "LullDeck · nothing playing" : "Soloist: \(engine.status.summary)"
        }
        let length = item.durationMs.map { " (\(Formatting.duration(ms: $0)))" } ?? ""
        let artists = item.artistNames.isEmpty ? "" : "\(item.artistNames) · "
        return "\(artists)\(item.name)\(length)"
    }

    private var chips: some View {
        HStack(spacing: 8) {
            if let uri = engine.state.item?.uri, let url = ContentLink.webURL(for: uri) {
                Link(destination: url) { chip("SPOTIFY") }
                    .buttonStyle(.plain)
                    .help("Open in Spotify")
                    .accessibilityLabel("Open in Spotify")
            }
            chip("\(Int((model.visualizers.audio.sampleRate / 1000).rounded())) KHZ")
                .accessibilityLabel("Sample rate")
            PixelText("STEREO", scale: 1.3, style: SkinColor.secondaryText)
                .padding(.vertical, 3)
                .accessibilityHidden(true)
        }
    }

    private func chip(_ text: String) -> some View {
        PixelText(text, scale: 1.3, style: SkinColor.lcdText)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(SkinColor.lcdBackground)
    }

    private var volume: some View {
        HStack(spacing: 8) {
            PixelText("VOL", scale: 1.3, style: ClassicPalette(skin: skin).label)
                .accessibilityHidden(true)
            ClassicSlider(
                label: "Volume", value: Double(engine.state.volume) / 100,
                track: LinearGradient(colors: [Color(red: 0.18, green: 0.75, blue: 0.37),
                                               Color(red: 0.95, green: 0.79, blue: 0.3),
                                               Color(red: 1, green: 0.36, blue: 0.33)],
                                      startPoint: .leading, endPoint: .trailing),
                thumb: ClassicPalette(skin: skin).label
            ) { value in
                model.perform { try await engine.setVolume(Int((value * 100).rounded())) }
            }
            .disabled(engine.status != .ready)
        }
    }

    // MARK: Buttons

    private var transport: some View {
        HStack(spacing: 4) {
            Button { model.perform { try await engine.skipPrevious() } } label: { ClassicLabel("|<") }
                .accessibilityLabel("Previous")
            Button { model.perform { try await engine.resume() } } label: { ClassicLabel("▶") }
                .accessibilityLabel("Play")
            Button { model.perform { try await engine.pause() } } label: { ClassicLabel("||") }
                .accessibilityLabel("Pause")
            Button {
                model.perform {
                    try await engine.pause()
                    try await engine.seek(toMs: 0)
                }
            } label: { ClassicLabel("[]") }
                .accessibilityLabel("Stop")
            Button { model.perform { try await engine.skipNext() } } label: { ClassicLabel(">|") }
                .accessibilityLabel("Next")
        }
        .buttonStyle(ClassicButtonStyle(width: 44, height: 36))
        .disabled(engine.status != .ready)
    }

    private var toggles: some View {
        HStack(spacing: 4) {
            Button {
                let enabled = !engine.state.shuffle
                model.perform { try await engine.setShuffle(enabled) }
            } label: { ClassicLabel("SHUF") }
                .buttonStyle(ClassicButtonStyle(lit: engine.state.shuffle, height: 26))
                .accessibilityLabel("Shuffle")
                .accessibilityValue(engine.state.shuffle ? "On" : "Off")
                .disabled(engine.status != .ready)
            Button {
                let next: RepeatMode = switch engine.state.repeatMode {
                case .off: .context
                case .context: .track
                case .track: .off
                }
                model.perform { try await engine.setRepeat(next) }
            } label: { ClassicLabel(engine.state.repeatMode == .track ? "REP 1" : "REP") }
                .buttonStyle(ClassicButtonStyle(lit: engine.state.repeatMode != .off, height: 26))
                .accessibilityLabel("Repeat")
                .accessibilityValue(engine.state.repeatMode.rawValue)
                .disabled(engine.status != .ready)
            Button { showsPlaylist.toggle() } label: { ClassicLabel("PL") }
                .buttonStyle(ClassicButtonStyle(lit: showsPlaylist, height: 26))
                .accessibilityLabel("Playlist")
                .accessibilityValue(showsPlaylist ? "Shown" : "Hidden")
            Button { showsVisualizer.toggle() } label: { ClassicLabel("VIS") }
                .buttonStyle(ClassicButtonStyle(lit: showsVisualizer, height: 26))
                .accessibilityLabel("Visualizer")
                .accessibilityValue(showsVisualizer ? "Shown" : "Hidden")
        }
    }
}

/// ▶, ❚❚ or ■ in LCD green.
struct ClassicStatusGlyph: View {
    let status: PlaybackStatus

    var body: some View {
        Canvas { context, size in
            let path: Path = switch status {
            case .playing, .buffering:
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                    path.addLine(to: CGPoint(x: 0, y: size.height))
                    path.closeSubpath()
                }
            case .paused:
                Path { path in
                    path.addRect(CGRect(x: 0, y: 0, width: size.width * 0.35, height: size.height))
                    path.addRect(CGRect(x: size.width * 0.65, y: 0, width: size.width * 0.35, height: size.height))
                }
            case .idle:
                Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
            }
            context.fill(path, with: .style(SkinColor.lcdText))
        }
        .frame(width: 12, height: 14)
        .accessibilityElement()
        .accessibilityLabel(status.rawValue.capitalized)
    }
}

/// Elapsed time in LED digits, "MM:SS".
struct ClassicElapsed: View {
    let state: PlaybackState
    var digitHeight: CGFloat = 34

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = state.item?.durationMs ?? 0
            let position = state.item == nil ? 0 : min(state.position.positionMs(at: context.date), duration)
            LEDTime(text: Self.format(ms: position), digitHeight: digitHeight)
                .accessibilityLabel("Elapsed \(Formatting.duration(ms: position))")
        }
    }

    /// "01:12"; minutes stop at 99 because the display has two digits.
    nonisolated static func format(ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        return String(format: "%02d:%02d", min(99, seconds / 60), seconds % 60)
    }
}

/// The long seek bar under the LCD, with the skin's accent as the thumb.
struct ClassicSeekBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.engine.state
        let duration = Double(state.item?.durationMs ?? 0)
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = Double(state.position.positionMs(at: context.date))
            ClassicSlider(label: "Position", value: duration > 0 ? position / duration : 0,
                          trackHeight: 14, thumbSize: CGSize(width: 28, height: 12),
                          track: Color(red: 0.08, green: 0.08, blue: 0.12), thumb: SkinColor.accent) { value in
                model.perform { try await model.engine.seek(toMs: Int(value * duration)) }
            }
            .disabled(duration == 0)
        }
    }
}

/// Cover art (required by Spotify's policy whenever something plays); links to Spotify.
struct ClassicCover: View {
    let item: PlayableItem?
    let size: CGFloat

    var body: some View {
        let image = AsyncImage(url: item?.covers["default"] ?? item?.largestCover) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(SkinColor.lcdBackground)
        }
        .frame(width: size, height: size)
        .clipped()
        .bevel(sunken: true)
        if let uri = item?.uri, let url = ContentLink.webURL(for: uri) {
            Link(destination: url) { image }
                .buttonStyle(.plain)
                .help("Open in Spotify")
                .accessibilityLabel("Cover art. Open in Spotify")
        } else {
            image.accessibilityHidden(true)
        }
    }
}
