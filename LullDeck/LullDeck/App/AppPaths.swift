import Foundation

/// Every folder LullDeck reads or writes outside its bundle.
nonisolated enum AppPaths {
    /// True when the app is only hosting unit tests or SwiftUI previews (Xcode sets these).
    /// Such hosts leave the Keychain, Soloist and sign-in alone.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    /// `~/Library/Application Support/LullDeck`
    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LullDeck", isDirectory: true)
    }

    /// Soloist's own data directory: its stored session (pairing) and API key live here.
    /// Kept separate from Soloist's default so LullDeck's pairing is its own.
    static var soloistData: URL {
        applicationSupport.appendingPathComponent("Soloist", isDirectory: true)
    }

    /// Soloist's playback cache. Passed explicitly; otherwise Soloist also writes to ~/Library/Caches/soloist.
    static var soloistCache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LullDeck/Soloist", isDirectory: true)
    }

    static var userShadertoy: URL {
        applicationSupport.appendingPathComponent("Visualizers/Shadertoy", isDirectory: true)
    }

    static var userMilkDrop: URL {
        applicationSupport.appendingPathComponent("Visualizers/MilkDrop", isDirectory: true)
    }

    static var userSkins: URL {
        applicationSupport.appendingPathComponent("Skins", isDirectory: true)
    }

    /// Creates the user-editable folders so people can find them and drop files in.
    static func createUserFolders() throws {
        for folder in [soloistData, soloistCache, userShadertoy, userMilkDrop, userSkins] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }
}
