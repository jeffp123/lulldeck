import SwiftUI

/// Text in LullDeck's 5×7 pixel font. `scale` is the size of one pixel in points.
struct PixelText: View {
    let text: String
    var scale: CGFloat = 1.5
    var style: AnyShapeStyle = AnyShapeStyle(SkinColor.text)

    init(_ text: String, scale: CGFloat = 1.5, style: some ShapeStyle = SkinColor.text) {
        self.text = text
        self.scale = scale
        self.style = AnyShapeStyle(style)
    }

    var body: some View {
        let characters = Array(text)
        Canvas { context, _ in
            var path = Path()
            for (index, character) in characters.enumerated() {
                let x0 = CGFloat(index * (PixelFont.width + 1))
                for (column, row) in PixelFont.pixels(for: character) {
                    path.addRect(CGRect(x: (x0 + CGFloat(column)) * scale, y: CGFloat(row) * scale,
                                        width: scale, height: scale))
                }
            }
            context.fill(path, with: .style(style))
        }
        .frame(width: CGFloat(PixelFont.columns(text)) * scale, height: CGFloat(PixelFont.height) * scale)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// "01:12" in seven-segment LED digits, with unlit segments faintly visible like a real LCD.
struct LEDTime: View {
    let text: String
    var digitHeight: CGFloat = 30

    var body: some View {
        let characters = Array(text)
        let digitWidth = digitHeight * 0.55
        let colonWidth = digitHeight * 0.3
        let gap = digitHeight * 0.12
        let width = characters.reduce(CGFloat(0)) { $0 + ($1 == ":" ? colonWidth : digitWidth) + gap } - gap
        Canvas { context, _ in
            var lit = Path()
            var unlit = Path()
            var x: CGFloat = 0
            for character in characters {
                if character == ":" {
                    let dot = digitHeight * 0.1
                    for y in [digitHeight * 0.3, digitHeight * 0.65] {
                        lit.addRect(CGRect(x: x + (colonWidth - dot) / 2, y: y, width: dot, height: dot))
                    }
                    x += colonWidth + gap
                    continue
                }
                let on = SevenSegment.segments(for: character)
                for segment in SevenSegment.Segment.allCases {
                    let shape = Self.segmentPath(segment, origin: CGPoint(x: x, y: 0),
                                                 width: digitWidth, height: digitHeight)
                    if on.contains(segment) { lit.addPath(shape) } else { unlit.addPath(shape) }
                }
                x += digitWidth + gap
            }
            context.fill(unlit, with: .style(SkinColor.lcdText.opacity(0.08)))
            context.fill(lit, with: .style(SkinColor.lcdText))
        }
        .frame(width: max(width, 0), height: digitHeight)
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    /// A segment as a slanted bar, so the digits read as an LED display rather than text.
    private static func segmentPath(_ segment: SevenSegment.Segment, origin: CGPoint,
                                    width: CGFloat, height: CGFloat) -> Path {
        let t = max(2, height * 0.11)          // thickness
        let half = height / 2
        let rect: CGRect = switch segment {
        case .a: CGRect(x: t * 0.6, y: 0, width: width - t * 1.2, height: t)
        case .g: CGRect(x: t * 0.6, y: half - t / 2, width: width - t * 1.2, height: t)
        case .d: CGRect(x: t * 0.6, y: height - t, width: width - t * 1.2, height: t)
        case .f: CGRect(x: 0, y: t * 0.6, width: t, height: half - t * 0.9)
        case .b: CGRect(x: width - t, y: t * 0.6, width: t, height: half - t * 0.9)
        case .e: CGRect(x: 0, y: half + t * 0.3, width: t, height: half - t * 0.9)
        case .c: CGRect(x: width - t, y: half + t * 0.3, width: t, height: half - t * 0.9)
        }
        return Path(roundedRect: rect.offsetBy(dx: origin.x, dy: origin.y), cornerRadius: t * 0.3)
    }
}

/// Classic-skin chrome: a raised or sunken bevel like Winamp 2.x.
struct Bevel: ViewModifier {
    var sunken = false

    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { geometry in
                let size = geometry.size
                let light = Color(red: 0x7A / 255, green: 0x7A / 255, blue: 0x98 / 255)
                let dark = Color(red: 0x10 / 255, green: 0x10 / 255, blue: 0x16 / 255)
                Path { path in
                    path.move(to: CGPoint(x: 0.5, y: size.height - 0.5))
                    path.addLine(to: CGPoint(x: 0.5, y: 0.5))
                    path.addLine(to: CGPoint(x: size.width - 0.5, y: 0.5))
                }
                .stroke(sunken ? dark : light, lineWidth: 1)
                Path { path in
                    path.move(to: CGPoint(x: size.width - 0.5, y: 0.5))
                    path.addLine(to: CGPoint(x: size.width - 0.5, y: size.height - 0.5))
                    path.addLine(to: CGPoint(x: 0.5, y: size.height - 0.5))
                }
                .stroke(sunken ? light : dark, lineWidth: 1)
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func bevel(sunken: Bool = false) -> some View {
        modifier(Bevel(sunken: sunken))
    }
}
