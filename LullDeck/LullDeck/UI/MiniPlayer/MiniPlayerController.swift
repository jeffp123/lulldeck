import AppKit
import Observation
import SwiftUI

/// The always-on-top mini player: a borderless `NSPanel` that floats over other apps, in full
/// size or as a one-line strip ("window shade"). Its position and mode are remembered.
@Observable
final class MiniPlayerController {
    static let fullSize = NSSize(width: 340, height: 124)
    static let shadeSize = NSSize(width: 340, height: 30)
    /// The Classic skin's mini player is always Winamp's shaded strip.
    static let classicSize = NSSize(width: 600, height: 34)

    private(set) var isVisible = false
    private(set) var isShaded: Bool

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var model: AppModel?

    private enum Keys {
        static let visible = "miniPlayerVisible"
        static let shaded = "miniPlayerShaded"
        static let frame = "LullDeckMiniPlayer"
    }

    init() {
        isShaded = UserDefaults.standard.bool(forKey: Keys.shaded)
    }

    /// Shows the panel again at launch if it was open when the app quit.
    func restore(model: AppModel) {
        self.model = model
        if UserDefaults.standard.bool(forKey: Keys.visible) { show() }
    }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        let panel = panel ?? makePanel()
        if panel.contentView == nil || !(panel.contentView is NSHostingView<AnyView>), let model {
            let hosting = NSHostingView(rootView: AnyView(MiniPlayerView(controller: self).skinned(model.skins).environment(model)))
            hosting.sizingOptions = []
            panel.contentView = hosting
        }
        panel.orderFrontRegardless()
        isVisible = true
        UserDefaults.standard.set(true, forKey: Keys.visible)
    }

    func hide() {
        panel?.orderOut(nil)
        // Drop the content so its visualizer stops and audio capture can end.
        panel?.contentView = nil
        isVisible = false
        UserDefaults.standard.set(false, forKey: Keys.visible)
    }

    /// Switches between full size and the strip, keeping the top-left corner where it is.
    func toggleShade() {
        guard model?.skins.current.style != .classic else { return }
        isShaded.toggle()
        UserDefaults.standard.set(isShaded, forKey: Keys.shaded)
        resize(animate: true)
    }

    /// The size for the current skin and mode.
    private var size: NSSize {
        if model?.skins.current.style == .classic { return Self.classicSize }
        return isShaded ? Self.shadeSize : Self.fullSize
    }

    /// Fits the panel to the current skin and mode, keeping the top-left corner where it is.
    func resize(animate: Bool = false) {
        guard let panel, panel.frame.size != size else { return }
        let size = size
        var frame = panel.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        panel.setFrame(frame, display: true, animate: animate)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.title = "LullDeck Mini Player"
        if !panel.setFrameUsingName(Keys.frame) {
            panel.center()
        }
        panel.setContentSize(size)
        panel.setFrameAutosaveName(Keys.frame)
        self.panel = panel
        return panel
    }
}
