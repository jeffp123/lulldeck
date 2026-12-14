import SwiftUI

/// Shows the first-run setup until it's finished, then the main window.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if model.settings.setupFinished {
                MainView()
            } else {
                SetupView()
            }
        }
        .tint(.lullAmber)
        .task {
            model.openMainWindow = { [openWindow] in openWindow(id: "main") }
            await model.launch()
        }
    }
}

extension Color {
    /// The Modern skin's accent. Deliberately not Spotify green.
    static let lullAmber = Color(red: 0xF2 / 255, green: 0xA9 / 255, blue: 0x3B / 255)
}
