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
    let navigator = Navigator()
    let search: SearchModel
    let library: LibraryModel
    let visualizers: VisualizerModel
    let miniPlayer = MiniPlayerController()
    let skins = SkinStore()
    /// Opens (or brings forward) the main window; set by the main window's root view.
    @ObservationIgnored var openMainWindow: (() -> Void)?
    /// Track URIs waiting for the "New Playlist" sheet (from "Add to Playlist › New Playlist…").
    var newPlaylistRequest: NewPlaylistRequest?

    private(set) var account: UserProfile?
    private(set) var tokens: WebAPITokens?
    private(set) var signInState: SignInState = .idle

    @ObservationIgnored private let authorizer: WebAPIAuthorizer
    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var systemNowPlaying: SystemNowPlaying?
    @ObservationIgnored private var launched = false
    @ObservationIgnored private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "app")

    init(settings: AppSettings = AppSettings(), keychain: KeychainStore = KeychainStore()) {
        self.settings = settings
        self.keychain = keychain
        authorizer = WebAPIAuthorizer(clientID: settings.trimmedClientID,
                                      storage: KeychainTokenStorage(keychain: keychain))
        api = WebAPIClient(authorizer: authorizer)
        search = SearchModel(api: api)
        library = LibraryModel(api: api)
        let soloist = SoloistManager(settings: settings, keychain: keychain)
        let engine = SoloistEngine(manager: soloist, settings: settings)
        self.soloist = soloist
        self.engine = engine
        let audio = AudioCapture(playerPID: { soloist.pid }, isPlaying: { engine.state.status.isAudible })
        visualizers = VisualizerModel(audio: audio)
        library.userID = { [weak self] in self?.account?.id }
        engine.contextStarter = { [api] contextURI, itemURI in
            try await api.startPlayback(onDeviceNamed: SoloistManager.deviceName,
                                        contextURI: contextURI, offsetURI: itemURI)
        }
    }

    /// The last failed user action (play, queue, ...), shown briefly in the main window.
    private(set) var actionError: String?

    /// Runs a user action and reports a failure instead of throwing it at a view.
    func perform(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                actionError = nil
            } catch is CancellationError {
            } catch {
                actionError = Self.message(for: error)
            }
        }
    }

    func dismissActionError() {
        actionError = nil
    }

    var isSignedIn: Bool { tokens != nil }

    /// Called once at launch: restores the session and starts the player if setup is done.
    /// Runs once, even though the main window (which calls it) can be closed and reopened.
    func launch() async {
        // A test host shouldn't start Soloist or sign in; the tests build their own objects.
        guard !launched, !AppPaths.isRunningTests else { return }
        launched = true
        tokens = await authorizer.currentTokens
        let nowPlaying = SystemNowPlaying(model: self)
        nowPlaying.start()
        systemNowPlaying = nowPlaying
        miniPlayer.restore(model: self)
        if let path = settings.soloistPath {
            _ = try? await soloist.inspectBinary(at: URL(fileURLWithPath: path))
        }
        if isSignedIn { await loadAccount() }
        if settings.setupFinished { await engine.start() }
        #if DEBUG
        if DebugProbe.isEnabled { await DebugProbe.run(self) }
        #endif
    }

    func shutdown() {
        systemNowPlaying?.stop()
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
            await library.loadPlaylists()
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
        await api.clearCache()
        library.reset()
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

/// A request to show the New Playlist sheet, optionally with tracks to add.
struct NewPlaylistRequest: Identifiable {
    let id = UUID()
    var uris: [String] = []
}
