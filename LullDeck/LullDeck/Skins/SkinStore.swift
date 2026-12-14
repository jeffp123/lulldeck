import AppKit
import Foundation
import Observation
import os

/// The built-in skins plus the user's JSON skins, and which one is in use (remembered by name).
/// User skins reload when LullDeck comes to the front and when the folder is rescanned.
@Observable
final class SkinStore {
    private(set) var skins: [Skin] = Skin.builtIns
    /// Problems with user skin files, by file name, shown in Settings.
    private(set) var problems: [String: String] = [:]
    private(set) var current: Skin = .modern

    @ObservationIgnored private var activationObserver: (any NSObjectProtocol)?
    private static let key = "skin"
    private nonisolated static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "skins")

    init() {
        rescan()
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rescan() }
        }
    }

    func select(_ skin: Skin) {
        current = skin
        UserDefaults.standard.set(skin.name, forKey: Self.key)
    }

    /// Reads `Skins/*.json`. A user skin with a built-in's name replaces it.
    func rescan() {
        let (loaded, problems) = Self.load(from: AppPaths.userSkins)
        var all = Skin.builtIns.filter { builtIn in !loaded.contains { $0.name == builtIn.name } }
        all.insert(contentsOf: loaded.filter { Skin.builtIns.map(\.name).contains($0.name) }, at: 0)
        all += loaded.filter { !Skin.builtIns.map(\.name).contains($0.name) }
        if all != skins { skins = all }
        if problems != self.problems { self.problems = problems }
        let wanted = UserDefaults.standard.string(forKey: Self.key) ?? current.name
        let next = all.first { $0.name == wanted } ?? .modern
        if next != current { current = next }
    }

    nonisolated static func load(from folder: URL) -> (skins: [Skin], problems: [String: String]) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        var skins: [Skin] = []
        var problems: [String: String] = [:]
        for file in files {
            do {
                let skin = try Skin.decode(Data(contentsOf: file))
                if !skins.contains(where: { $0.name == skin.name }) { skins.append(skin) }
            } catch {
                problems[file.lastPathComponent] = (error as? DecodingError).map(describe) ?? error.localizedDescription
                log.error("Skin \(file.lastPathComponent, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        return (skins, problems)
    }

    private nonisolated static func describe(_ error: DecodingError) -> String {
        switch error {
        case .dataCorrupted(let context), .typeMismatch(_, let context), .valueNotFound(_, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? context.debugDescription : "\(path): \(context.debugDescription)"
        case .keyNotFound(let key, _):
            return "Missing \"\(key.stringValue)\""
        @unknown default:
            return error.localizedDescription
        }
    }
}
