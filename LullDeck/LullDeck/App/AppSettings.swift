import Foundation
import Observation

/// Non-secret preferences, stored in UserDefaults. Secrets live in `KeychainStore`.
@Observable
final class AppSettings {
    private enum Key {
        static let clientID = "spotifyClientID"
        static let soloistPath = "soloistBinaryPath"
        static let stopAtContextEnd = "stopWhenContextEnds"
        static let setupFinished = "setupFinished"
        static let menuBarExtra = "showsMenuBarExtra"
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// The user's own Spotify app Client ID. Not secret, but never committed to the repo.
    var clientID: String {
        didSet { defaults.set(clientID, forKey: Key.clientID) }
    }

    /// Path to the Soloist binary the user downloaded. LullDeck never bundles or downloads it.
    var soloistPath: String? {
        didSet { defaults.set(soloistPath, forKey: Key.soloistPath) }
    }

    /// "Stop when an album or playlist ends": the Autoplay guard. On by default.
    var stopAtContextEnd: Bool {
        didSet { defaults.set(stopAtContextEnd, forKey: Key.stopAtContextEnd) }
    }

    /// The first-run setup has been completed once (sign-in, Soloist, pairing).
    var setupFinished: Bool {
        didSet { defaults.set(setupFinished, forKey: Key.setupFinished) }
    }

    /// The menu bar control with the current track. On by default.
    var showsMenuBarExtra: Bool {
        didSet { defaults.set(showsMenuBarExtra, forKey: Key.menuBarExtra) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        clientID = defaults.string(forKey: Key.clientID) ?? ""
        soloistPath = defaults.string(forKey: Key.soloistPath)
        stopAtContextEnd = defaults.object(forKey: Key.stopAtContextEnd) as? Bool ?? true
        setupFinished = defaults.bool(forKey: Key.setupFinished)
        showsMenuBarExtra = defaults.object(forKey: Key.menuBarExtra) as? Bool ?? true
    }

    var trimmedClientID: String {
        clientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
