import SwiftUI

/// First-run setup: the user's own Spotify app, sign-in, their Soloist download and key, pairing.
struct SetupView: View {
    enum Step: Int, CaseIterable {
        case spotifyApp, signIn, player, pairing

        var title: String {
            switch self {
            case .spotifyApp: "Your Spotify app"
            case .signIn: "Sign in"
            case .player: "Soloist"
            case .pairing: "Pair"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var step: Step = .spotifyApp

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                Group {
                    switch step {
                    case .spotifyApp: ClientIDStep { step = .signIn }
                    case .signIn: SignInStep { step = .player }
                    case .player: PlayerStep { step = .pairing }
                    case .pairing: PairingStep()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
        }
        .frame(minWidth: 560, minHeight: 480)
        .onAppear { step = firstUnfinishedStep }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Text("Set up LullDeck").font(.title2.bold())
            Spacer()
            ForEach(Step.allCases, id: \.self) { item in
                Button(item.title) { step = item }
                    .buttonStyle(.plain)
                    .foregroundStyle(item == step ? AnyShapeStyle(SkinColor.accent) : AnyShapeStyle(.secondary))
                    .fontWeight(item == step ? .semibold : .regular)
                    .disabled(item.rawValue > firstUnfinishedStep.rawValue)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    /// Resume where the user left off.
    private var firstUnfinishedStep: Step {
        if model.settings.trimmedClientID.isEmpty { return .spotifyApp }
        if !model.isSignedIn { return .signIn }
        if !model.soloist.isConfigured { return .player }
        return .pairing
    }
}

/// A numbered instruction line.
struct SetupInstruction: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
            Text(text)
        }
    }
}
