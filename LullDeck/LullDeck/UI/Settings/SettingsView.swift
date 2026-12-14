import SwiftUI

/// The Settings window (⌘,).
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            Tab("Account", systemImage: "person.crop.circle") { AccountSettings() }
            Tab("Player", systemImage: "hifispeaker") { PlayerSettings() }
            Tab("Visualizer", systemImage: "waveform.path") { VisualizerSettings() }
            Tab("Appearance", systemImage: "paintpalette") { AppearanceSettings() }
            Tab("Diagnostics", systemImage: "stethoscope") { DiagnosticsSettings() }
        }
        .frame(width: 540, height: 420)
        .skinned(model.skins)
    }
}

/// Who's signed in, and Disconnect (Developer Policy: users must be able to disconnect).
struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var forgetPairing = false

    var body: some View {
        Form {
            LabeledContent("Spotify account", value: model.account?.name ?? "Not signed in")
            LabeledContent("Client ID", value: model.settings.clientID.isEmpty ? "Not set" : model.settings.clientID)
            if let tokens = model.tokens {
                LabeledContent("Sign-in good until") {
                    Text(tokens.refreshExpiresAt, format: .dateTime.day().month().year())
                }
            }
            Section {
                Toggle("Also forget the Soloist pairing", isOn: $forgetPairing)
                Button("Disconnect Spotify…", role: .destructive) { confirming = true }
            } footer: {
                Text("Signs out, deletes the saved sign-in and Soloist key from your Keychain, and deletes Soloist's cache. Forgetting the pairing means pairing again from a Spotify app.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Disconnect LullDeck from Spotify?", isPresented: $confirming) {
            Button("Disconnect", role: .destructive) {
                Task { await model.disconnect(forgetPlayerSession: forgetPairing) }
            }
        }
    }
}

struct PlayerSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Soloist") {
                SoloistBinaryPicker()
                SoloistKeyField()
                LabeledContent("Status", value: model.engine.status.summary)
            }
            Section {
                Toggle("Show LullDeck in the menu bar", isOn: Bindable(model.settings).showsMenuBarExtra)
                Toggle("Stop when an album or playlist ends", isOn: Bindable(model.engine).stopsAtContextEnd)
            }
        }
        .formStyle(.grouped)
    }
}

/// Soloist's recent warnings and errors, to help when something goes wrong.
struct DiagnosticsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Soloist warnings and errors").font(.headline)
            ScrollView {
                Text(model.soloist.recentLog.isEmpty ? "Nothing yet." : model.soloist.recentLog.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
        }
        .padding()
    }
}
