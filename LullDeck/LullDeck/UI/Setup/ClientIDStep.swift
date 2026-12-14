import AppKit
import SwiftUI

/// Step 1: the user registers their own Spotify developer app and pastes its Client ID.
struct ClientIDStep: View {
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @State private var clientID = ""
    @State private var copied = false

    private static let dashboard = URL(string: "https://developer.spotify.com/dashboard")!

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("LullDeck talks to Spotify through a developer app that you own. It's free and takes a minute.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                SetupInstruction(number: 1, text: "Open the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and create an app.")
                SetupInstruction(number: 2, text: "Under **Redirect URIs**, add exactly this address:")
                HStack {
                    Text(LoopbackRedirectServer.redirectURI)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.quaternary, in: .rect(cornerRadius: 4))
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(LoopbackRedirectServer.redirectURI, forType: .string)
                        copied = true
                    }
                }
                .padding(.leading, 22)
                SetupInstruction(number: 3, text: "Under **Which API/SDKs are you planning to use?**, tick **Web API**, then save.")
                SetupInstruction(number: 4, text: "Copy the app's **Client ID** and paste it here:")
            }

            TextField("Client ID", text: $clientID)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .frame(maxWidth: 380)
                .onSubmit(save)

            Text("The Client ID isn't a secret, but it is yours: it stays on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Continue", action: save)
                .keyboardShortcut(.defaultAction)
                .disabled(!Self.looksValid(clientID))
        }
        .onAppear { clientID = model.settings.clientID }
    }

    private func save() {
        guard Self.looksValid(clientID) else { return }
        Task {
            await model.applyClientID(clientID)
            onContinue()
        }
    }

    /// Spotify Client IDs are 32 hex characters.
    static func looksValid(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count == 32 && trimmed.allSatisfy(\.isHexDigit)
    }
}
