import Foundation

/// A look for LullDeck (REFERENCE.md §6): colors, the LCD font, how strongly the visualizer
/// shows behind the Now Playing bar, and which chrome to use. Built-ins plus JSON files in
/// `~/Library/Application Support/LullDeck/Skins/`.
nonisolated struct Skin: Codable, Hashable, Sendable, Identifiable {
    enum Style: String, Codable, Sendable {
        /// A clean native Mac window where only the visualizer goes retro.
        case modern
        /// A Winamp 2.x homage: dark chrome, green LED digits, pixel type, beveled buttons.
        case classic
    }

    struct Colors: Codable, Hashable, Sendable {
        var background: RGBColor
        var panel: RGBColor
        var text: RGBColor
        var secondaryText: RGBColor
        var accent: RGBColor
        var lcdBackground: RGBColor
        var lcdText: RGBColor
    }

    var name: String
    var style: Style
    var colors: Colors
    /// A font name for LCD text (track names, times); falls back to the system monospaced font.
    var lcdFont: String?
    var visualizerOpacity: Double

    var id: String { name }

    static let modern = Skin(
        name: "Modern", style: .modern,
        colors: Colors(background: "#141416", panel: "#1B1B1E", text: "#EDEDF0", secondaryText: "#9A9AA3",
                       accent: "#F2A93B", lcdBackground: "#0C0C0E", lcdText: "#F2A93B"),
        lcdFont: "Menlo", visualizerOpacity: 0.28)

    static let classic = Skin(
        name: "Classic", style: .classic,
        colors: Colors(background: "#1F2B36", panel: "#2E2E44", text: "#E6E6F0", secondaryText: "#A9B6C2",
                       accent: "#F2C94C", lcdBackground: "#000000", lcdText: "#5DFF9A"),
        lcdFont: "Menlo", visualizerOpacity: 0.9)

    static let builtIns = [modern, classic]

    static func decode(_ data: Data) throws -> Skin {
        try JSONDecoder().decode(Skin.self, from: data)
    }
}

nonisolated extension Skin {
    private enum CodingKeys: String, CodingKey {
        case name, style, colors, lcdFont, visualizerOpacity
    }

    /// Missing fields fall back to the built-in of the same style, so a skin can change just a few colors.
    nonisolated init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let style = try container.decodeIfPresent(Style.self, forKey: .style) ?? .modern
        let base = style == .classic ? Skin.classic : Skin.modern
        name = try container.decode(String.self, forKey: .name)
        self.style = style
        colors = try container.decodeIfPresent(PartialColors.self, forKey: .colors)?.merged(over: base.colors) ?? base.colors
        lcdFont = try container.decodeIfPresent(String.self, forKey: .lcdFont) ?? base.lcdFont
        let opacity = try container.decodeIfPresent(Double.self, forKey: .visualizerOpacity) ?? base.visualizerOpacity
        visualizerOpacity = min(1, max(0, opacity))
    }

    nonisolated private struct PartialColors: Decodable {
        var background, panel, text, secondaryText, accent, lcdBackground, lcdText: RGBColor?

        func merged(over base: Colors) -> Colors {
            Colors(background: background ?? base.background, panel: panel ?? base.panel,
                   text: text ?? base.text, secondaryText: secondaryText ?? base.secondaryText,
                   accent: accent ?? base.accent, lcdBackground: lcdBackground ?? base.lcdBackground,
                   lcdText: lcdText ?? base.lcdText)
        }
    }
}

/// An sRGB color written as `"#RRGGBB"` (or `"#RGB"`) in skin files.
nonisolated struct RGBColor: Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    init(stringLiteral value: String) {
        self = RGBColor(hex: value) ?? RGBColor(red: 1, green: 0, blue: 1)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    /// This color moved `amount` (0 to 1) of the way toward `other`; Classic chrome derives its
    /// title bars and button faces this way so a user skin re-tints them too.
    func mixed(with other: RGBColor, by amount: Double) -> RGBColor {
        let t = min(1, max(0, amount))
        return RGBColor(red: red + (other.red - red) * t, green: green + (other.green - green) * t,
                        blue: blue + (other.blue - blue) * t)
    }

    static let black = RGBColor(red: 0, green: 0, blue: 0)
    static let white = RGBColor(red: 1, green: 1, blue: 1)

    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let color = RGBColor(hex: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "\(text) isn't a #RRGGBB color"))
        }
        self = color
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}
