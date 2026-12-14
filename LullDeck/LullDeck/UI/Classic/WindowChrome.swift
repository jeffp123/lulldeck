import AppKit
import SwiftUI

/// Restyles the hosting window: Classic hides the title and paints the title bar in the skin's
/// background; Modern puts the standard look back.
struct WindowChrome: NSViewRepresentable {
    let classic: Bool
    let background: Color

    func makeNSView(context: Context) -> ChromeView {
        ChromeView()
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.classic = classic
        view.background = NSColor(background)
        view.apply()
    }

    final class ChromeView: NSView {
        var classic = false
        var background = NSColor.windowBackgroundColor

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            window.titlebarAppearsTransparent = classic
            window.titleVisibility = classic ? .hidden : .visible
            window.backgroundColor = classic ? background : .windowBackgroundColor
        }
    }
}
