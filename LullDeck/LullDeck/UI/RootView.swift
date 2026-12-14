import SwiftUI

/// Shows the first-run setup until it's finished, then the main window.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let skin = model.skins.current
        let classic = skin.style == .classic && model.settings.setupFinished
        Group {
            if !model.settings.setupFinished {
                SetupView()
            } else if classic {
                ClassicMainView()
            } else {
                MainView()
            }
        }
        .background { WindowChrome(classic: classic, background: skin.colors.background.color) }
        .skinned(model.skins)
        .task {
            model.openMainWindow = { [openWindow] in openWindow(id: "main") }
            await model.launch()
        }
    }
}
