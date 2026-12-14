import SwiftUI

/// Phase 1's main window: account and player health, what's playing, and basic controls.
/// The real library and search screens replace this in Phase 2.
struct StatusView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Spotify account") {
                if let account = model.account {
                    LabeledContent("Signed in as", value: account.name)
                } else if model.isSignedIn {
                    LabeledContent("Signed in as") { ProgressView().controlSize(.small) }
                } else {
                    LabeledContent("Signed in as") {
                        Button("Sign In Again") { model.signIn() }
                    }
                }
                if let tokens = model.tokens {
                    LabeledContent("Sign-in good until") {
                        Text(tokens.refreshExpiresAt, format: .dateTime.day().month().year())
                    }
                }
            }

            Section("Player") {
                LabeledContent("Soloist", value: model.engine.status.summary)
                if let build = model.soloist.build {
                    SoloistBuildSummary(build: build)
                }
                if let error = model.engine.lastError {
                    LabeledContent("Last error", value: error)
                }
                HStack {
                    switch model.engine.status {
                    case .ready, .starting:
                        Button("Stop Soloist") { model.engine.stop() }
                    default:
                        Button("Start Soloist") { Task { await model.engine.start() } }
                    }
                }
            }

            Section("Now playing") {
                NowPlayingPanel()
            }

            Section {
                Toggle("Stop when an album or playlist ends", isOn: Bindable(model.engine).stopsAtContextEnd)
            } footer: {
                Text("Stops Spotify's Autoplay from continuing with music you didn't choose.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 560)
    }
}

extension EngineStatus {
    var summary: String {
        switch self {
        case .notConfigured: "Not set up"
        case .stopped: "Stopped"
        case .starting: "Starting…"
        case .notPaired: "Needs pairing (see Settings)"
        case .ready: "Ready"
        case .expired: "Build expired: download a newer Soloist"
        case .failed(let message): message
        }
    }
}
