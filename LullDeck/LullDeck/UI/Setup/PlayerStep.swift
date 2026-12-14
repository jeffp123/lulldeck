import SwiftUI
import UniformTypeIdentifiers

/// Step 3: the user's own Soloist download and API key. LullDeck never downloads Soloist.
struct PlayerStep: View {
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("LullDeck plays music through **Spotify Soloist**, Spotify's official player for developers. Spotify doesn't allow apps to include it, so you download it yourself.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                SetupInstruction(number: 1, text: "Download Soloist for macOS from [Spotify for Developers](https://developer.spotify.com/documentation/soloist) and unpack it anywhere you like.")
                SetupInstruction(number: 2, text: "Choose the `soloist` program below.")
                SetupInstruction(number: 3, text: "Create a Soloist API key on the same page and paste it below.")
            }

            SoloistBinaryPicker()
            SoloistKeyField()

            Button("Continue", action: onContinue)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.soloist.isConfigured || model.soloist.build == nil)
        }
    }
}

/// Chooses and checks the Soloist binary. Also used in Settings.
struct SoloistBinaryPicker: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(model.soloist.binaryURL == nil ? "Choose Soloist…" : "Choose Another…") { choosing = true }
                if let path = model.soloist.binaryURL?.path {
                    Text(path)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
            }
            if let build = model.soloist.build {
                SoloistBuildSummary(build: build)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.unixExecutable, .item]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do {
                    try await model.soloist.inspectBinary(at: url)
                    error = nil
                } catch {
                    self.error = AppModel.message(for: error)
                }
            }
        }
    }
}

/// Version and days left before the build stops working.
struct SoloistBuildSummary: View {
    let build: SoloistBuild

    var body: some View {
        let now = Date()
        let daysLeft = build.daysLeft(at: now)
        if daysLeft == 0 {
            Label("Soloist \(build.version) has expired. [Download a newer build.](\(SoloistBuild.downloadPage.absoluteString))",
                  systemImage: "xmark.octagon")
                .foregroundStyle(.red)
        } else if build.needsReplacingSoon(at: now) {
            Label("Soloist \(build.version) stops working in \(daysLeft) days. [Download a newer build.](\(SoloistBuild.downloadPage.absoluteString))",
                  systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(.orange)
        } else {
            Label("Soloist \(build.version), good for \(daysLeft) more days", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }
}

/// The Soloist API key. Kept in the Keychain and handed to Soloist over stdin.
struct SoloistKeyField: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SecureField(model.soloist.hasStoredAPIKey ? "Saved; paste a new key to replace it" : "Soloist API key",
                            text: $key)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 380)
                    .onSubmit(save)
                Button("Save Key", action: save)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || saving || model.soloist.binaryURL == nil)
                if saving { ProgressView().controlSize(.small) }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.soloist.hasStoredAPIKey {
                Label("Key saved in your Keychain", systemImage: "key.fill")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.soloist.storeAPIKey(key)
                key = ""
                error = nil
            } catch {
                self.error = AppModel.message(for: error)
            }
        }
    }
}
