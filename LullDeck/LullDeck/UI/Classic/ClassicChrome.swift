import SwiftUI

/// Classic chrome colors, derived from the skin so a user skin re-tints title bars and buttons too.
struct ClassicPalette {
    let skin: Skin

    var titleBar: Color { skin.colors.panel.mixed(with: .black, by: 0.22).color }
    var buttonFace: Color { skin.colors.panel.mixed(with: .white, by: 0.08).color }
    var label: Color { skin.colors.text.mixed(with: skin.colors.panel, by: 0.12).color }
    var stripe: Color { skin.colors.accent.mixed(with: skin.colors.panel, by: 0.4).color }
    /// Selected playlist row (Winamp blue).
    var selection: Color { Color(red: 0x1C / 255, green: 0x3A / 255, blue: 0x8A / 255) }
}

/// A Classic panel: a raised, beveled box with a pixel-font title bar.
struct ClassicPanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(spacing: 0) {
            ClassicTitleBar(title: title)
            content
        }
        .background(SkinColor.panel)
        .bevel()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title.capitalized)
    }
}

/// "════ LULLDECK ════" with the gold engraved stripes.
struct ClassicTitleBar: View {
    let title: String
    @Environment(\.skin) private var skin

    var body: some View {
        let palette = ClassicPalette(skin: skin)
        HStack(spacing: 8) {
            stripes(palette.stripe)
            PixelText(title, scale: 1.4, style: SkinColor.accent)
            stripes(palette.stripe)
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(palette.titleBar)
        .accessibilityHidden(true)
    }

    private func stripes(_ color: Color) -> some View {
        Canvas { context, size in
            var path = Path()
            for y in stride(from: 0, to: size.height, by: 3) {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
            }
            context.fill(path, with: .color(color))
        }
        .frame(height: 8)
        .frame(minWidth: 8, maxWidth: .infinity)
    }
}

/// The black, sunken LCD well that holds times, the marquee and the playlist.
struct ClassicWell: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(SkinColor.lcdBackground)
            .bevel(sunken: true)
    }
}

extension View {
    func classicWell() -> some View {
        modifier(ClassicWell())
    }
}

/// A raised button with a pixel-font label; pushes in while pressed. `lit` colors the label
/// like an LED, for toggles that are on.
struct ClassicButtonStyle: ButtonStyle {
    var lit = false
    var width: CGFloat?
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, lit: lit, width: width, height: height)
    }

    private struct Face: View {
        let configuration: Configuration
        let lit: Bool
        let width: CGFloat?
        let height: CGFloat
        @Environment(\.skin) private var skin
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let palette = ClassicPalette(skin: skin)
            configuration.label
                .foregroundStyle(lit ? AnyShapeStyle(SkinColor.lcdText) : AnyShapeStyle(palette.label))
                .padding(.horizontal, width == nil ? 8 : 0)
                .frame(width: width, height: height)
                .background(configuration.isPressed ? palette.titleBar : palette.buttonFace)
                .bevel(sunken: configuration.isPressed)
                .offset(y: configuration.isPressed ? 1 : 0)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(.rect)
        }
    }
}

/// A pixel-font label that takes its color from the button style.
struct ClassicLabel: View {
    let text: String
    var scale: CGFloat = 1.4

    init(_ text: String, scale: CGFloat = 1.4) {
        self.text = text
        self.scale = scale
    }

    var body: some View {
        PixelText(text, scale: scale, style: .foreground)
    }
}

/// A Winamp-style bar slider: a sunken track and a square thumb. Reports the value (0 to 1)
/// when a drag ends; VoiceOver sees an ordinary slider.
struct ClassicSlider<Track: ShapeStyle, Thumb: ShapeStyle>: View {
    let label: String
    /// The model's value, 0 to 1.
    let value: Double
    var trackHeight: CGFloat = 12
    var thumbSize = CGSize(width: 12, height: 18)
    let track: Track
    let thumb: Thumb
    let commit: (Double) -> Void

    @State private var dragValue: Double?

    var body: some View {
        let shown = min(1, max(0, dragValue ?? value))
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - thumbSize.width)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(track)
                    .frame(height: trackHeight)
                    .bevel(sunken: true)
                Rectangle()
                    .fill(thumb)
                    .frame(width: thumbSize.width, height: thumbSize.height)
                    .overlay { Rectangle().strokeBorder(Color.black.opacity(0.85), lineWidth: 1) }
                    .offset(x: travel * shown)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        dragValue = min(1, max(0, (drag.location.x - thumbSize.width / 2) / travel))
                    }
                    .onEnded { _ in
                        guard let target = dragValue else { return }
                        commit(target)
                        // Keep showing the target until the player reports the change.
                        Task {
                            try? await Task.sleep(for: .milliseconds(600))
                            dragValue = nil
                        }
                    }
            )
        }
        .frame(height: max(trackHeight, thumbSize.height))
        .accessibilityRepresentation {
            Slider(value: Binding(get: { shown }, set: { commit($0) }), in: 0...1) { Text(label) }
        }
    }
}

/// Text that scrolls sideways like Winamp's title display when it doesn't fit. Holds still
/// with Reduce Motion on.
struct ClassicMarquee: View {
    let text: String
    var font: Font

    @State private var textWidth: CGFloat = 0
    @State private var segmentWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let separator = "  ***  "
    private static let speed = 28.0   // points per second

    var body: some View {
        GeometryReader { geometry in
            let scrolls = !reduceMotion && textWidth > geometry.size.width && segmentWidth > 0
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !scrolls)) { context in
                let offset = scrolls
                    ? (context.date.timeIntervalSinceReferenceDate * Self.speed).truncatingRemainder(dividingBy: segmentWidth)
                    : 0
                HStack(spacing: 0) {
                    if scrolls {
                        Text(text + Self.separator)
                        Text(text + Self.separator)
                    } else {
                        Text(text)
                    }
                }
                .font(font)
                .fixedSize()
                .offset(x: -offset)
                .frame(maxHeight: .infinity)
            }
        }
        .clipped()
        .background {
            // Measured off screen, so the decision to scroll doesn't feed back into the layout.
            ZStack {
                Text(text).fixedSize()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { textWidth = $0 }
                Text(text + Self.separator).fixedSize()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { segmentWidth = $0 }
            }
            .font(font)
            .hidden()
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}
