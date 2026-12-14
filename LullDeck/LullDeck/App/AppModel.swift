import AppKit
import Foundation
import Observation
import os

/// The composition root: owns settings, the Web API client and the playback engine,
/// and runs the account-level flows (sign in, disconnect).
@Observable
final class AppModel {
    enum SignInState: Equatable {
        case idle
        case waitingForBrowser
        case failed(String)
    }

    let settings: AppSettings
    let soloist: SoloistManager
    let engine: SoloistEngine
    let api: WebAPIClient

    private(set) var account: UserProfile?
    private(set) var tokens: WebAPITokens?
    private(set) var signInState: SignInState = .idle

    @ObservationIgnored private let authorizer: WebAPIAuthorizer
    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "app")

    init(settings: AppSettings = AppSettings(), keychain: KeychainStore = KeychainStore()) {
        self.settings = settings
        self.keychain = keychain
        authorizer = WebAPIAuthorizer(clientID: settings.trimmedClientID,
                                      storage: KeychainTokenStorage(keychain: keychain))
        api = WebAPIClient(authorizer: authorizer)
        soloist = SoloistManager(settings: settings, keychain: keychain)
        engine = SoloistEngine(manager: soloist, settings: settings)
    }

    var isSignedIn: Bool { tokens != nil }

    /// Called once at launch: restores the session and starts the player if setup is done.
    func launch() async {
        tokens = await authorizer.currentTokens
        if let path = settings.soloistPath {
            try? await soloist.inspectBinary(at: URL(fileURLWithPath: path))
        }
        if isSignedIn { await loadAccount() }
        if settings.setupFinished { await engine.start() }
    }

    func shutdown() {
        engine.stop()
    }

    // MARK: Spotify account

    func applyClientID(_ id: String) async {
        settings.clientID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        await authorizer.setClientID(settings.trimmedClientID)
    }

    /// Opens the browser for PKCE sign-in and waits for the redirect.
    func signIn() {
        signInTask?.cancel()
        signInState = .waitingForBrowser
        signInTask = Task {
            do {
                await authorizer.setClientID(settings.trimmedClientID)
                tokens = try await authorizer.signIn { url in
                    await MainActor.run { _ = NSWorkspace.shared.open(url) }
                }
                signInState = .idle
                await loadAccount()
            } catch is CancellationError {
                signInState = .idle
            } catch {
                signInState = .failed(Self.message(for: error))
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        signInState = .idle
    }

    func loadAccount() async {
        do {
            account = try await api.currentUser()
            tokens = await authorizer.currentTokens
        } catch WebAPIError.sessionExpired, WebAPIError.notSignedIn {
            tokens = nil
            account = nil
        } catch {
            Self.log.error("Couldn't load the account: \(Self.message(for: error), privacy: .public)")
        }
    }

    // MARK: Disconnect

    /// "Disconnect Spotify" (Developer Policy: users must be able to disconnect, and their data
    /// must be deleted). Stops playback, forgets the tokens and Soloist key, deletes Soloist's
    /// cache and, if asked, its stored session (which means pairing again).
    func disconnect(forgetPlayerSession: Bool) async {
        engine.stop()
        cancelSignIn()
        do {
            try await authorizer.signOut()
            try soloist.forgetAPIKey()
        } catch {
            Self.log.error("Disconnect: \(Self.message(for: error), privacy: .public)")
        }
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: AppPaths.soloistCache)
        if forgetPlayerSession {
            try? fileManager.removeItem(at: AppPaths.soloistData)
        }
        tokens = nil
        account = nil
        settings.setupFinished = false
    }

    static func message(for error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
