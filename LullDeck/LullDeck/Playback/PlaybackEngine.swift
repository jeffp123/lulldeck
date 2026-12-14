import Foundation

/// Where the engine is in its lifecycle, as the UI needs to explain it.
nonisolated enum EngineStatus: Sendable, Equatable {
    /// Setup isn't finished (no player binary or key yet).
    case notConfigured
    case stopped
    case starting
    /// Running but has no stored session: the one-time pairing hasn't been done.
    case notPaired
    case ready
    /// The player build is too old to run and must be replaced.
    case expired
    case failed(String)
}

/// Everything LullDeck asks of a player. The only implementation today is `SoloistEngine`;
/// keeping it behind this protocol means a Soloist protocol change stays in one place.
@MainActor
protocol PlaybackEngine: AnyObject, Observable {
    var status: EngineStatus { get }
    var state: PlaybackState { get }
    /// Up next, as far as the player has told us (up to about 80 entries).
    var upcoming: [QueueEntry] { get }
    /// "Stop when an album or playlist ends."
    var stopsAtContextEnd: Bool { get set }

    func start() async
    func stop()

    /// Plays a track, album or playlist URI from the start. Makes this the active device if needed.
    func play(uri: String) async throws
    /// Plays an album or playlist starting at one of its tracks.
    func play(contextURI: String, startingAt itemURI: String) async throws
    func resume() async throws
    func pause() async throws
    func skipNext() async throws
    func skipPrevious() async throws
    func seek(toMs position: Int) async throws
    func setVolume(_ volume: Int) async throws
    func setShuffle(_ enabled: Bool) async throws
    func setRepeat(_ mode: RepeatMode) async throws
    /// Appends a track to the queue.
    func addToQueue(uri: String) async throws
    func refreshQueue() async throws
}
