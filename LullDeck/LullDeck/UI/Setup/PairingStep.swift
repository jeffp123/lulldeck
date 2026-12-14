import SwiftUI

/// Step 4: the one-time pairing. Soloist waits until a Spotify app on the same network picks
/// "LullDeck" as its device, stores the session and exits; after that LullDeck needs no other app.
struct PairingStep: View {
    private enum Phase: Equatable {
        case idle, pairing, testing
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @State private var phase: Phase = .idle
    @State private var pairingTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("One last thing, needed only once: Soloist has to be introduced to your Spotify account.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                SetupInstruction(number: 1, text: "Click **Start Pairing**.")
                SetupInstruction(number: 2, text: "On your phone or another computer **on the same Wi-Fi**, open Spotify and play anything.")
                SetupInstruction(number: 3, text: "Open the device picker and choose **LullDeck**.")
                SetupInstruction(number: 4, text: "LullDeck notices and finishes by itself. You can stop the music on the other device.")
            }

            switch phase {
            case .idle:
                HStack {
                    Button("Start Pairing", action: startPairing)
                        .keyboardShortcut(.defaultAction)
                    Button("I've Already Paired", action: test)
                }
            case .pairing:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for you to choose LullDeck in a Spotify app…")
                    Button("Cancel") { pairingTask?.cancel() }
                }
            case .testing:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Starting Soloist…")
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Start Pairing", action: startPairing)
                    Button("Try Again", action: test)
                }
            }
        }
        .onDisappear { pairingTask?.cancel() }
    }

    private func startPairing() {
        model.engine.stop()
        phase = .pairing
        pairingTask = Task {
            do {
                try await model.soloist.pair()
                await verify()
            } catch is CancellationError {
                phase = .idle
            } catch {
                phase = Task.isCancelled ? .idle : .failed(AppModel.message(for: error))
            }
        }
    }

    private func test() {
        pairingTask = Task { await verify() }
    }

    /// Launches Soloist normally and checks it comes up logged in.
    private func verify() async {
        phase = .testing
        await model.engine.start()
        switch model.engine.status {
        case .ready:
            model.settings.setupFinished = true
        case .notPaired:
            model.engine.stop()
            phase = .failed("Soloist started but isn't paired yet. Click Start Pairing and choose LullDeck in a Spotify app.")
        case .expired:
            phase = .failed("This Soloist build has expired. Download a newer one, then choose it in the previous step.")
        case .failed(let message):
            phase = .failed(message)
        default:
            phase = .failed("Soloist didn't start. Check the previous step.")
        }
    }
}
