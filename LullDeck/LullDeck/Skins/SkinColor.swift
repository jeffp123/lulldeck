import SwiftUI

nonisolated extension EnvironmentValues {
    /// The skin in use. Set once at each window's root.
    @Entry var skin: Skin = .modern
}

nonisolated extension RGBColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

/// A color from the current skin, usable anywhere a `ShapeStyle` is (foreground, fill, tint)
/// without each view reading the environment itself.
nonisolated struct SkinColor: ShapeStyle {
    enum Role: Sendable {
        case background, panel, text, secondaryText, accent, lcdBackground, lcdText
    }

    let role: Role

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let colors = environment.skin.colors
        let value = switch role {
        case .background: colors.background
        case .panel: colors.panel
        case .text: colors.text
        case .secondaryText: colors.secondaryText
        case .accent: colors.accent
        case .lcdBackground: colors.lcdBackground
        case .lcdText: colors.lcdText
        }
        return value.color.resolve(in: environment)
    }

    static let background = SkinColor(role: .background)
    static let panel = SkinColor(role: .panel)
    static let text = SkinColor(role: .text)
    static let secondaryText = SkinColor(role: .secondaryText)
    static let accent = SkinColor(role: .accent)
    static let lcdBackground = SkinColor(role: .lcdBackground)
    static let lcdText = SkinColor(role: .lcdText)
}

extension Font {
    /// The skin's LCD font at a size, falling back to the system monospaced design.
    static func lcd(_ skin: Skin, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if let name = skin.lcdFont, NSFont(name: name, size: size) != nil {
            return .custom(name, fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

extension View {
    /// Applies the current skin (environment value and accent tint), following changes.
    func skinned(_ store: SkinStore) -> some View {
        modifier(SkinModifier(store: store))
    }
}

private struct SkinModifier: ViewModifier {
    let store: SkinStore

    func body(content: Content) -> some View {
        content
            .tint(SkinColor.accent)
            .environment(\.skin, store.current)
    }
}
