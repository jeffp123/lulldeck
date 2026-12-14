import SwiftUI

@main
struct LullDeckApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("LullDeck", id: "main") {
            RootView()
                .environment(delegate.model)
        }
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
                .environment(delegate.model)
        }
    }
}
