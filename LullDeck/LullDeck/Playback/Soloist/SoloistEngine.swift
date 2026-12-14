import Foundation
import Observation
import os

/// `PlaybackEngine` backed by Spotify Soloist: launches it through `SoloistManager`, drives it over
/// the WebSocket, keeps `state` in step with its events, and pauses Autoplay when a context ends.
@Observable
final class SoloistEngine: PlaybackEngine {
    private(set) var status: EngineStatus = .stopped
    private(set) var state = PlaybackState()
    private(set) var upcoming: [QueueEntry] = []
    private(set) var lastError: String?

    var stopsAtContextEnd: Bool {
        get { settings.stopAtContextEnd }
        set {
            settings.stopAtContextEnd = newValue
            autoplayGuard.isEnabled = newValue
        }
    }

    let manager: SoloistManager

    /// Starts a context at a given track. Soloist's `play` has no offset, so the app supplies
    /// this through the Web API (`PUT /me/player/play` on Soloist's device).
    @ObservationIgnored var contextStarter: (@Sendable (_ contextURI: String, _ itemURI: String) async throws -> Void)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var connection: SoloistConnection?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var autoplayGuard = AutoplayGuard()
    @ObservationIgnored private var loggedIn = false
    @ObservationIgnored private var recentRestarts: [Date] = []
    @ObservationIgnored private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "engine")

    /// Restart a crashed Soloist at most this many times in `restartWindow`.
    private static let maxRestarts = 5
    private static let restartWindow: TimeInterval = 600
    /// A freshly launched Soloist reports `logged_in: false` first, then `true` about 200 ms later.
    private static let loginWait: Duration = .seconds(15)

    init(manager: SoloistManager, settings: AppSettings) {
        self.manager = manager
        self.settings = settings
        autoplayGuard.isEnabled = settings.stopAtContextEnd
        manager.onUnexpectedExit = { [weak self] exitStatus in
            self?.handleUnexpectedExit(exitStatus)
        }
    }

    // MARK: Lifecycle

    func start() async {
        guard manager.isConfigured else {
            status = .notConfigured
            return
        }
        switch status {
        case .starting, .ready: return
        default: break
        }
        status = .starting
        lastError = nil
        do {
            let url = try await manager.launch()
            connect(to: url)
            try await send(.getAuthState)
            if await waitUntil(timeout: Self.loginWait, { $0.loggedIn }) {
                status = .ready
                try await send(.getState)
                try await send(.getQueue(limit: 0))
            } else {
                status = .notPaired
            }
        } catch {
            if manager.processState == .expired || (error as? SoloistManager.Failure)?.errorDescription?.contains("expired") == true {
                status = .expired
            } else {
                fail(error)
            }
        }
    }

    func stop() {
        restartTask?.cancel()
        restartTask = nil
        disconnect()
        manager.stop()
        loggedIn = false
        state = PlaybackState()
        upcoming = []
        status = manager.isConfigured ? .stopped : .notConfigured
    }

    // MARK: Commands

    func play(uri: String) async throws {
        try await ensureActive()
        autoplayGuard.userInitiatedChange()
        try await send(.play(uri: uri))
    }

    func play(contextURI: String, startingAt itemURI: String) async throws {
        try await ensureActive()
        autoplayGuard.userInitiatedChange()
        if let contextStarter {
            do {
                try await contextStarter(contextURI, itemURI)
                return
            } catch {
                Self.log.error("Couldn't start \(contextURI, privacy: .public) at a track: \(String(describing: error), privacy: .public)")
            }
        }
        // Fallback: the track on its own (then playback stops when it ends).
        try await send(.play(uri: itemURI))
    }

    func resume() async throws {
        try await ensureActive()
        autoplayGuard.userResumed()
        try await send(.play(uri: nil))
    }

    func pause() async throws { try await send(.pause) }

    /// Not marked as the user's own change: skipping past a context's last track is exactly
    /// when Autoplay would take over.
    func skipNext() async throws { try await send(.skipNext) }

    func skipPrevious() async throws {
        autoplayGuard.userInitiatedChange()
        try await send(.skipPrevious)
    }

    func seek(toMs position: Int) async throws { try await send(.seek(positionMs: position)) }
    func setVolume(_ volume: Int) async throws { try await send(.setVolume(volume)) }
    func setShuffle(_ enabled: Bool) async throws { try await send(.setShuffle(enabled)) }

    func setRepeat(_ mode: RepeatMode) async throws {
        for command in SoloistCommand.setRepeat(mode) {
            try await send(command)
        }
    }

    func addToQueue(uri: String) async throws { try await send(.addToQueue(uri: uri)) }
    func refreshQueue() async throws { try await send(.getQueue(limit: 0)) }

    // MARK: Connection

    private func connect(to url: URL) {
        disconnect()
        let socket = SoloistConnection(url: url)
        connection = socket
        socket.open()
        eventTask = Task { [weak self] in
            for await event in socket.events {
                self?.apply(event)
            }
            self?.connectionEnded(socket)
        }
    }

    private func disconnect() {
        eventTask?.cancel()
        eventTask = nil
        connection?.close()
        connection = nil
    }

    private func connectionEnded(_ socket: SoloistConnection) {
        guard socket === connection else { return }
        connection = nil
        // A crash is handled by the exit handler; this covers the socket dropping on its own.
        if case .running = manager.processState, status == .ready {
            status = .failed("Lost the connection to Soloist.")
        }
    }

    private func send(_ command: SoloistCommand) async throws {
        guard let connection else {
            throw SoloistManager.Failure(errorDescription: "The player isn't running.")
        }
        try await connection.send(command)
    }

    /// The first play after launch needs Soloist to be the active Connect device.
    private func ensureActive() async throws {
        guard !state.isActiveDevice else { return }
        try await send(.activate)
        _ = await waitUntil(timeout: .seconds(5)) { $0.state.isActiveDevice }
    }

    private func waitUntil(timeout: Duration, _ condition: (SoloistEngine) -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if condition(self) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition(self)
    }

    // MARK: Events

    private func apply(_ event: SoloistEvent) {
        let previousURI = state.item?.uri
        switch event {
        case .authState(let isLoggedIn, let isActive, _):
            loggedIn = isLoggedIn
            state.isActiveDevice = isActive
        case .playbackState(let snapshot):
            state = snapshot
        case .trackChanged(let item):
            state.item = item
        case .playbackChanged(let newStatus):
            state.status = newStatus
        case .volumeChanged(let volume):
            state.volume = volume
        case .deviceChanged(let isActive, _):
            state.isActiveDevice = isActive
        case .contextChanged(let context):
            state.context = context
        case .optionsChanged(let shuffle, let repeatMode):
            state.shuffle = shuffle
            state.repeatMode = repeatMode
        case .positionSync(let position):
            state.position = position
        case .queueChanged(_, let next):
            upcoming = next
            autoplayGuard.queueChanged(upcoming: next, status: state.status)
        case .commandResult:
            break
        case .error(let message):
            Self.log.error("Soloist error: \(message, privacy: .public)")
            lastError = message
        case .unknown:
            break
        }

        if let uri = state.item?.uri, uri != previousURI {
            autoplayGuard.trackChanged(to: uri)
        }
        if autoplayGuard.shouldPause(currentURI: state.item?.uri, status: state.status) {
            Self.log.info("Pausing: Autoplay started a track after the album or playlist ended")
            Task { try? await self.send(.pause) }
        }
    }

    // MARK: Crashes

    private func handleUnexpectedExit(_ exitStatus: Int32) {
        disconnect()
        loggedIn = false
        state.status = .idle
        if exitStatus == SoloistManager.expiredExitStatus {
            status = .expired
            return
        }
        let now = Date()
        recentRestarts = recentRestarts.filter { now.timeIntervalSince($0) < Self.restartWindow } + [now]
        guard recentRestarts.count <= Self.maxRestarts else {
            status = .failed("Soloist keeps quitting (exit status \(exitStatus)). See Settings › Diagnostics.")
            return
        }
        // 1, 2, 4, 8, 16 seconds.
        let delay = Duration.seconds(1 << (recentRestarts.count - 1))
        status = .starting
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.status = .stopped
            await self.start()
        }
    }

    private func fail(_ error: any Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        Self.log.error("Engine failed: \(message, privacy: .public)")
        status = .failed(message)
    }
}
