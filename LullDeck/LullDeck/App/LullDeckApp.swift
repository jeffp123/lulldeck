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
        .commands { PlaybackCommands(model: delegate.model) }

        MenuBarExtra(isInserted: Bindable(delegate.model.settings).showsMenuBarExtra) {
            MenuBarPlayer()
                .environment(delegate.model)
        } label: {
            Image(systemName: delegate.model.engine.state.status.isAudible ? "waveform" : "waveform.path")
                .accessibilityLabel("LullDeck")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(delegate.model)
        }
    }
}
