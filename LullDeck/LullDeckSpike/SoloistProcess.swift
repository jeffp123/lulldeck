// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import Foundation
import os

/// Launches the user's Soloist binary as a child process and discovers its WebSocket endpoint.
final class SoloistProcess: @unchecked Sendable {
    let binary: URL
    let dataDirectory: URL
    let deviceName = "LullDeck"
    private let process = Process()

    /// The child currently running, so a Ctrl-C handler can stop it.
    nonisolated(unsafe) static var current: SoloistProcess?

    /// LullDeck keeps its own Soloist data directory so its pairing is separate from any other Soloist use.
    static var defaultDataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LullDeck/Soloist", isDirectory: true)
    }

    init(binary: URL, dataDirectory: URL = SoloistProcess.defaultDataDirectory) {
        self.binary = binary
        self.dataDirectory = dataDirectory
    }

    /// Stores the API key in the data directory with `soloist setup-api-key` (Soloist 1.4+).
    /// The key goes over stdin, so it never appears in a process's arguments where `ps` could see it.
    func storeAPIKey(_ key: String) throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let setup = Process()
        setup.executableURL = binary
        setup.arguments = ["setup-api-key", "--data-dir", dataDirectory.path]
        let input = Pipe()
        setup.standardInput = input
        try setup.run()
        input.fileHandleForWriting.write(Data((key + "\n").utf8))
        try input.fileHandleForWriting.close()
        setup.waitUntilExit()
        guard setup.terminationStatus == 0 else {
            throw TapError(description: "soloist setup-api-key exited with \(setup.terminationStatus)")
        }
        log("soloist", "API key stored in \(dataDirectory.path)")
    }

    var pid: pid_t { process.processIdentifier }
    var isRunning: Bool { process.isRunning }

    /// Normal daemon mode with the WebSocket API on a loopback port the OS picks.
    func launch() throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        // Stale files from a crashed run would point at a dead port.
        for name in ["ws.port", "ws.addr"] {
            try? FileManager.default.removeItem(at: dataDirectory.appendingPathComponent(name))
        }
        try start(extra: ["--ws", "127.0.0.1:0", "--verbose"])
    }

    /// One-time pairing: Soloist waits until a Spotify app selects the device, stores the session, exits.
    func pair() throws -> Int32 {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        try start(extra: ["--pair"])
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func start(extra: [String]) throws {
        process.executableURL = binary
        // No --api-key: Soloist uses the key stored by setup-api-key.
        // Explicit cache dir: without it Soloist also used the shared ~/Library/Caches/soloist.
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LullDeck/Soloist", isDirectory: true)
        process.arguments = ["--device-name", deviceName, "--data-dir", dataDirectory.path,
                             "--cache-dir", cache.path] + extra
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        // Soloist's info logs are very chatty; show only warnings and errors unless SOLOIST_VERBOSE is set.
        let verbose = ProcessInfo.processInfo.environment["SOLOIST_VERBOSE"] != nil
        // Reads arrive in arbitrary chunks, so keep the unfinished tail and only filter whole lines.
        let pending = OSAllocatedUnfairLock(initialState: "")
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let lines = pending.withLock { tail -> [Substring] in
                tail += String(decoding: data, as: UTF8.self)
                guard let lastBreak = tail.lastIndex(of: "\n") else { return [] }
                let complete = tail[..<lastBreak].split(separator: "\n")
                tail = String(tail[tail.index(after: lastBreak)...])
                return complete
            }
            for line in lines
            where verbose || ((line.contains(" W [") || line.contains(" E [") || line.contains("expires in"))
                              && !line.contains("TimeMeasurement")) {
                print("  [soloist] " + line)
            }
        }
        process.terminationHandler = { process in
            let status = process.terminationStatus
            let meaning = status == 10 ? " (build expired: download a newer Soloist)" : ""
            log("soloist", "process exited with status \(status)\(meaning)")
        }
        try process.run()
        Self.current = self
        log("soloist", "launched pid \(process.processIdentifier), data dir \(dataDirectory.path)")
    }

    /// Polls the data directory for ws.port / ws.addr (format undocumented, so both are logged raw).
    func waitForEndpoint(timeout: Duration = .seconds(20)) async throws -> URL {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            guard process.isRunning else { throw TapError(description: "Soloist exited before opening its WebSocket") }
            let port = read("ws.port")
            let addr = read("ws.addr")
            if let port, let number = Int(port) {
                log("soloist", "ws.port = \"\(port)\", ws.addr = \"\(addr ?? "<missing>")\"")
                return URL(string: "ws://127.0.0.1:\(number)")!
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw TapError(description: "No ws.port in \(dataDirectory.path) after \(timeout)")
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        process.waitUntilExit()
    }

    private func read(_ name: String) -> String? {
        guard let data = FileManager.default.contents(atPath: dataDirectory.appendingPathComponent(name).path) else {
            return nil
        }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
