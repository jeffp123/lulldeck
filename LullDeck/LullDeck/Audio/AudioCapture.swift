import CoreAudio
import Foundation
import Observation
import os

/// Runs the process tap on Soloist while a visualizer is on screen, and hands each video frame
/// its analysis. Retries until Soloist has opened audio, restarts when Soloist or the output
/// device changes, and notices silence that probably means Audio Recording permission is off.
@Observable
final class AudioCapture {
    enum State: Equatable {
        /// No visualizer is showing, so nothing is captured.
        case idle
        /// Waiting for Soloist to start and open audio.
        case waitingForPlayer
        case capturing
        case failed(String)
    }

    private(set) var state: State = .idle
    /// Playing for a while but the tap hears only silence: most likely the permission is off.
    private(set) var hearsOnlySilence = false

    /// Tap every sound the Mac plays (except LullDeck) instead of only Soloist.
    var systemWide: Bool {
        didSet {
            UserDefaults.standard.set(systemWide, forKey: Self.systemWideKey)
            if systemWide != oldValue { restart() }
        }
    }

    @ObservationIgnored let ring = SampleRing(capacityFrames: 96_000)
    @ObservationIgnored private let analyzer = AudioAnalyzer()
    @ObservationIgnored private var tap: ProcessTap?
    @ObservationIgnored private var tappedPID: pid_t?
    @ObservationIgnored private var demand = 0
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var lastFrame = AudioFrame.silent
    @ObservationIgnored private var lastAnalysis: TimeInterval = 0
    @ObservationIgnored private var lastTotalFrames = 0
    @ObservationIgnored private var lastHeard = Date.now
    @ObservationIgnored private let playerPID: () -> pid_t?
    @ObservationIgnored private let isPlaying: () -> Bool

    private static let systemWideKey = "visualizeSystemAudio"
    private static let log = Logger(subsystem: "com.jeffpeck.LullDeck", category: "audio")

    init(playerPID: @escaping () -> pid_t?, isPlaying: @escaping () -> Bool) {
        self.playerPID = playerPID
        self.isPlaying = isPlaying
        systemWide = UserDefaults.standard.bool(forKey: Self.systemWideKey)
    }

    /// The automatic gain currently applied (for projectM's PCM, which gets the same lift).
    var gain: Float { analyzer.gain }

    var sampleRate: Double { tap?.sampleRate ?? 48_000 }

    // MARK: Demand

    /// A visualizer appeared. Capturing runs while at least one is on screen.
    func acquire() {
        demand += 1
        guard demand == 1 else { return }
        analyzer.reset()
        lastHeard = .now
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func release() {
        demand = max(0, demand - 1)
        guard demand == 0 else { return }
        monitor?.cancel()
        monitor = nil
        stopTap()
        state = .idle
        hearsOnlySilence = false
    }

    func restart() {
        stopTap()
        if demand > 0 { check() }
    }

    // MARK: Per frame

    /// The analysis for the current video frame. Several visualizers on screen share one analysis.
    func frame() -> AudioFrame {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastAnalysis > 0.004 else { return lastFrame }
        lastAnalysis = now
        lastFrame = analyzer.analyze(ring, sampleRate: sampleRate, at: now)
        return lastFrame
    }

    /// For projectM: a reader that hands out every new interleaved stereo frame once, with the
    /// same automatic gain the analyzer applies.
    func makePCMReader() -> (UnsafeMutablePointer<Float>, Int) -> Int {
        var position = ring.totalFrames
        let ring = ring
        return { [weak self] destination, maxFrames in
            let result = ring.read(after: position, maxFrames: maxFrames, into: destination)
            position = result.position
            let gain = self?.gain ?? 1
            if gain != 1 {
                for index in 0..<(result.frames * 2) {
                    destination[index] = max(-1, min(1, destination[index] * gain))
                }
            }
            return result.frames
        }
    }

    // MARK: Monitoring

    private func check() {
        if tap == nil {
            startTap()
            return
        }
        // Soloist restarted, or the sound now goes to another device: build the tap again.
        let total = ring.totalFrames
        let stalled = total == lastTotalFrames && isPlaying()
        lastTotalFrames = total
        let outputChanged = (try? ProcessTap.defaultOutputDeviceUID()) != tap?.outputDeviceUID
        if (!systemWide && playerPID() != tappedPID) || outputChanged || stalled {
            Self.log.info("Restarting the tap (player changed: \(self.playerPID() != self.tappedPID), output changed: \(outputChanged), stalled: \(stalled))")
            stopTap()
            startTap()
            return
        }
        updateSilence()
    }

    private func startTap() {
        let source: ProcessTap.Source
        if systemWide {
            source = .systemWide
        } else {
            guard let pid = playerPID(), let object = ProcessTap.audioProcessObject(for: pid) else {
                state = .waitingForPlayer
                return
            }
            tappedPID = pid
            source = .process(object)
        }
        let tap = ProcessTap(ring: ring)
        do {
            try tap.start(source)
            self.tap = tap
            lastTotalFrames = -1
            lastHeard = .now
            state = .capturing
            Self.log.info("Tap started at \(tap.sampleRate) Hz")
        } catch {
            state = .failed(String(describing: error))
            Self.log.error("Tap failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func stopTap() {
        tap?.stop()
        tap = nil
        tappedPID = nil
    }

    /// Peak of the last second; a tap without permission delivers exact zeros.
    private func updateSilence() {
        var left = [Float](repeating: 0, count: 48_000)
        var right = [Float](repeating: 0, count: 48_000)
        _ = left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                ring.copyLatest(48_000, left: l.baseAddress!, right: r.baseAddress!)
            }
        }
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        if peak > 0 || !isPlaying() {
            lastHeard = .now
        }
        let silent = Date.now.timeIntervalSince(lastHeard) > 6
        if silent != hearsOnlySilence { hearsOnlySilence = silent }
    }
}
