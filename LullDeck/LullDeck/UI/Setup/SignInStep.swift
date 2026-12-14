import SwiftUI

/// Step 2: PKCE sign-in in the browser.
struct SignInStep: View {
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sign in with your Spotify account. LullDeck opens your browser; when you agree, it comes back here on its own.")
                .fixedSize(horizontal: false, vertical: true)

            if let account = model.account, model.isSignedIn {
                Label("Signed in as \(account.name)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("Continue", action: onContinue)
                    .keyboardShortcut(.defaultAction)
            } else {
                switch model.signInState {
                case .waitingForBrowser:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for your browser…")
                        Button("Cancel") { model.cancelSignIn() }
                    }
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    signInButton
                case .idle:
                    signInButton
                }
            }

            Text("LullDeck asks to read and edit your library and playlists, see the artists you follow, and control playback. It never sees your password.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var signInButton: some View {
        Button("Sign in with Spotify") { model.signIn() }
            .keyboardShortcut(.defaultAction)
    }
}
