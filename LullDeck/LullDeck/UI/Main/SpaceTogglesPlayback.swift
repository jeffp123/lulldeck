import AppKit
import SwiftUI

/// Space plays and pauses, unless someone is typing. Key presses from a sheet's text views
/// (multi-line fields like a playlist description) reach this handler too, so it checks
/// the key window's first responder rather than trusting text fields to claim Space first.
private struct SpaceTogglesPlayback: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        content.onKeyPress(.space) {
            guard model.engine.status == .ready, !Self.isEditingText else { return .ignored }
            togglePlayPause(model)
            return .handled
        }
    }

    /// A field editor or text view has focus (NSTextView, NSTextField's editor, search fields).
    private static var isEditingText: Bool {
        NSApp.keyWindow?.firstResponder is NSText
    }
}

extension View {
    func spaceTogglesPlayback(_ model: AppModel) -> some View {
        modifier(SpaceTogglesPlayback(model: model))
    }
}
