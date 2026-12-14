import Foundation
import Observation
import os

/// Owns the Soloist child process: checks the binary, stores the API key, pairs, launches with the
/// WebSocket on a loopback port, and reports exits. LullDeck never bundles or downloads Soloist.
@Observable
final class SoloistManager {
    enum ProcessState: Equatable {
        case stopped
        case starting
        case running(URL)
        case pairing
        /// Exited on its own with this status (not asked to stop).
        case exited(Int32)
        /// Exit status 10: the build is past its 90 days.
        case expired
    }

    struct Failure: Error, LocalizedError {
        let errorDescription: String?
    }

    static let deviceName = "LullDeck"
    static let expiredExitStatus: Int32 = 10

    private(set) var processState: ProcessState = .stopped
    private(set) var build: SoloistBuild?
    /// Recent output lines (warnings, errors, expiry notices), for Settings › Diagnostics.
    private(set) var recentLog: [String] = []

    /// Called when Soloist exits without being asked to (crash or expiry).
    @ObservationIgnored var onUnexpectedExit: ((Int32) -> Void)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "soloist")

    init(settings: AppSettings, keychain: KeychainStore) {
        self.settings = settings
        self.keychain = keychain
        hasStoredAPIKey = ((try? keychain.string(for: .soloistAPIKey)) ?? nil) != nil
    }

    var binaryURL: URL? {
        settings.soloistPath.map { URL(fileURLWithPath: $0) }
    }

    /// Whether an API key has been saved. The Keychain copy is the source of truth; Soloist gets
    /// it again with `setup-api-key` whenever its own copy needs restoring.
    private(set) var hasStoredAPIKey = false

    var isConfigured: Bool {
        binaryURL != nil && hasStoredAPIKey
    }

    // MARK: Setup

    /// Runs `soloist --version` to check the file really is Soloist and read its build date.
    @discardableResult
    func inspectBinary(at url: URL) async throws -> SoloistBuild {
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw Failure(errorDescription: "That file isn't an executable program.")
        }
        let (status, output) = try await Self.runOnce(url, ["--version"])
        guard status == 0, let parsed = SoloistBuild(versionOutput: output) else {
            throw Failure(errorDescription: "That doesn't look like Spotify Soloist (`--version` said: \(output.prefix(120))).")
        }
        settings.soloistPath = url.path
        build = parsed
        return parsed
    }

    /// Saves the key in the Keychain (LullDeck's copy) and hands it to `soloist setup-api-key`
    /// over stdin, so it never appears in a process's arguments.
    func storeAPIKey(_ key: String) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure(errorDescription: "Enter your Soloist API key.") }
        guard let binary = binaryURL else { throw Failure(errorDescription: "Choose the Soloist program first.") }
        try FileManager.default.createDirectory(at: AppPaths.soloistData, withIntermediateDirectories: true)
        let (status, output) = try await Self.runOnce(
            binary, ["setup-api-key", "--data-dir", AppPaths.soloistData.path], stdin: Data((trimmed + "\n").utf8))
        guard status == 0 else {
            throw Failure(errorDescription: "Soloist didn't accept the key (exit \(status)): \(output.prefix(200))")
        }
        try keychain.set(trimmed, for: .soloistAPIKey)
        hasStoredAPIKey = true
    }

    /// Forgets the key (Disconnect). Soloist's own copy goes when its data folder is removed.
    func forgetAPIKey() throws {
        try keychain.delete(.soloistAPIKey)
        hasStoredAPIKey = false
    }

    /// One-time pairing: Soloist waits until a Spotify app on the same network selects "LullDeck",
    /// stores the session and exits. Cancelling the task stops it.
    func pair() async throws {
        guard let binary = binaryURL else { throw Failure(errorDescription: "Choose the Soloist program first.") }
        guard process == nil else { throw Failure(errorDescription: "Stop playback before pairing.") }
        let pairing = Process()
        pairing.executableURL = binary
        pairing.arguments = baseArguments + ["--pair"]
        processState = .pairing
        defer { processState = .stopped }
        let status = try await withTaskCancellationHandler {
            try await Self.waitForExit(of: pairing)
        } onCancel: {
            pairing.terminate()
        }
        try Task.checkCancellation()
        if status == Self.expiredExitStatus { throw Failure(errorDescription: Self.expiredMessage) }
        guard status == 0 else { throw Failure(errorDescription: "Pairing ended with exit status \(status).") }
    }

    // MARK: Running

    /// Starts the daemon and returns its WebSocket URL once `ws.port` appears.
    func launch() async throws -> URL {
        guard let binary = binaryURL else { throw Failure(errorDescription: "Choose the Soloist program first.") }
        if case .running(let url) = processState { return url }
        try AppPaths.createUserFolders()
        await stopOrphanedDaemon()
        for name in ["ws.port", "ws.addr"] {
            try? FileManager.default.removeItem(at: AppPaths.soloistData.appendingPathComponent(name))
        }

        let daemon = Process()
        daemon.executableURL = binary
        daemon.arguments = baseArguments + ["--ws", "127.0.0.1:0"]
        attachOutput(to: daemon)
        daemon.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor in self?.processDidExit(finished, status: status) }
        }
        stopRequested = false
        processState = .starting
        try daemon.run()
        process = daemon
        try? String(daemon.processIdentifier).write(to: pidFile, atomically: true, encoding: .utf8)
        Self.log.info("Soloist launched, pid \(daemon.processIdentifier)")

        let url = try await waitForWebSocket(of: daemon)
        processState = .running(url)
        return url
    }

    func stop() {
        stopRequested = true
        process?.terminate()
    }

    /// PID of the running daemon, for the audio tap.
    var pid: pid_t? {
        process?.isRunning == true ? process?.processIdentifier : nil
    }

    // MARK: Private

    private var baseArguments: [String] {
        ["--device-name", Self.deviceName,
         "--data-dir", AppPaths.soloistData.path,
         "--cache-dir", AppPaths.soloistCache.path]
    }

    private var pidFile: URL {
        AppPaths.soloistData.appendingPathComponent("lulldeck.pid")
    }

    /// If LullDeck crashed, its Soloist may still be running on the same data folder.
    /// Stop it, but only if that PID really is the Soloist binary we launch.
    private func stopOrphanedDaemon() async {
        guard let text = try? String(contentsOf: pidFile, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0,
              let binary = binaryURL else { return }
        defer { try? FileManager.default.removeItem(at: pidFile) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        guard URL(fileURLWithPath: path).resolvingSymlinksInPath() == binary.resolvingSymlinksInPath() else { return }
        Self.log.notice("Stopping Soloist left over from a previous run, pid \(pid)")
        kill(pid, SIGTERM)
        for _ in 0..<30 where kill(pid, 0) == 0 {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private static let expiredMessage =
        "This Soloist build has expired. Download a newer one from Spotify for Developers."

    private func processDidExit(_ finished: Process, status: Int32) {
        guard finished === process else { return }
        process = nil
        try? FileManager.default.removeItem(at: pidFile)
        if stopRequested {
            processState = .stopped
        } else {
            Self.log.error("Soloist exited unexpectedly with status \(status)")
            processState = status == Self.expiredExitStatus ? .expired : .exited(status)
            onUnexpectedExit?(status)
        }
    }

    private func waitForWebSocket(of daemon: Process) async throws -> URL {
        let portFile = AppPaths.soloistData.appendingPathComponent("ws.port")
        for _ in 0..<200 {  // 20 s; it normally appears within 50 ms
            guard daemon.isRunning else {
                if daemon.terminationStatus == Self.expiredExitStatus { throw Failure(errorDescription: Self.expiredMessage) }
                throw Failure(errorDescription: "Soloist quit while starting (exit \(daemon.terminationStatus)).")
            }
            if let text = try? String(contentsOf: portFile, encoding: .utf8),
               let port = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return URL(string: "ws://127.0.0.1:\(port)")!
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        stop()
        throw Failure(errorDescription: "Soloist started but never opened its control socket.")
    }

    /// Keeps warnings, errors and the expiry notice; Soloist's info logs are very chatty.
    private func attachOutput(to daemon: Process) {
        let pipe = Pipe()
        daemon.standardOutput = pipe
        daemon.standardError = pipe
        let pending = OSAllocatedUnfairLock(initialState: "")
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let lines = pending.withLock { tail -> [String] in
                tail += String(decoding: data, as: UTF8.self)
                guard let lastBreak = tail.lastIndex(of: "\n") else { return [] }
                let complete = tail[..<lastBreak].split(separator: "\n").map(String.init)
                tail = String(tail[tail.index(after: lastBreak)...])
                return complete
            }
            let kept = lines.filter {
                ($0.contains(" W [") || $0.contains(" E [") || $0.contains("expires in")) && !$0.contains("TimeMeasurement")
            }
            guard !kept.isEmpty else { return }
            Task { @MainActor in self?.appendLog(kept) }
        }
    }

    private func appendLog(_ lines: [String]) {
        recentLog.append(contentsOf: lines)
        if recentLog.count > 300 { recentLog.removeFirst(recentLog.count - 300) }
    }

    /// Runs Soloist for a one-off command and returns its exit status and combined output.
    nonisolated private static func runOnce(_ binary: URL, _ arguments: [String],
                                            stdin: Data? = nil) async throws -> (Int32, String) {
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        if let stdin {
            // Small enough to sit in the pipe's buffer until the child reads it, then EOF.
            let input = Pipe()
            try input.fileHandleForWriting.write(contentsOf: stdin)
            try input.fileHandleForWriting.close()
            process.standardInput = input
        }
        let status = try await waitForExit(of: process)
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (status, text)
    }

    /// Starts the process and resumes when it exits.
    nonisolated private static func waitForExit(of process: Process) async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
