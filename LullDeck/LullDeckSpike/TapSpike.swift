// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import AVFoundation
import CoreAudio
import Foundation

/// Spike C: tap a process and print RMS levels.
enum TapSpike {
    /// Waits for the process to open audio, taps it, and prints levels for `seconds`.
    static func meter(pid: pid_t, seconds: Double) async throws {
        log("tap", "waiting for pid \(pid) to open audio...")
        var processObject: AudioObjectID?
        for _ in 0..<40 {
            processObject = ProcessTap.audioProcessObject(for: pid)
            if processObject != nil { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        guard let processObject else {
            throw TapError(description: "pid \(pid) never appeared as a Core Audio process (is it playing?)")
        }
        log("tap", "process object \(processObject); creating tap")

        let tap = ProcessTap()
        try tap.start(processObject: processObject)
        defer { tap.stop() }
        let format = tap.format
        log("tap", "format: \(format.mSampleRate) Hz, \(format.mChannelsPerFrame) ch, "
            + "\(format.mBitsPerChannel)-bit float, interleaved: \(format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0)")

        var loudest: Float = 0
        let ticks = Int(seconds * 4)
        for _ in 0..<ticks {
            try await Task.sleep(for: .milliseconds(250))
            let levels = tap.ring.rms(lastFrames: 2048)
            loudest = max(loudest, levels.left, levels.right)
            print("  L \(meter(levels.left))  R \(meter(levels.right))  frames \(tap.ring.totalFrames)")
        }
        if tap.ring.totalFrames == 0 {
            log("tap", "RESULT: no frames arrived. The IO proc never ran.")
        } else if loudest == 0 {
            log("tap", "RESULT: frames arrived but all silent. Audio Recording permission is probably denied "
                + "(System Settings > Privacy & Security > Screen & System Audio Recording).")
        } else {
            log("tap", "RESULT: OK, captured \(tap.ring.totalFrames) frames, peak RMS \(dB(loudest))")
        }
    }

    /// Self-contained check that needs no Spotify: play a known tone with afplay and tap it.
    /// Left channel is a 0.5-amplitude sine (expect -9.0 dBFS RMS), right is 0.25 (expect -15.1 dBFS).
    static func runToneTest(seconds: Double) async throws {
        let url = try writeToneFile(seconds: seconds + 4)
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [url.path]
        try player.run()
        log("tap", "afplay pid \(player.processIdentifier) playing a 440 Hz test tone")
        defer {
            player.terminate()
            try? FileManager.default.removeItem(at: url)
        }
        try await meter(pid: player.processIdentifier, seconds: seconds)
        log("tap", "expected: L about -9.0 dBFS, R about -15.1 dBFS (before any system volume)")
    }

    private static func writeToneFile(seconds: Double) throws -> URL {
        let sampleRate = 48_000.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw TapError(description: "Could not create tone format")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lulldeck-tone-\(UUID().uuidString).caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames = AVAudioFrameCount(sampleRate * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else {
            throw TapError(description: "Could not create tone buffer")
        }
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let value = Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate))
            channels[0][frame] = 0.5 * value
            channels[1][frame] = 0.25 * value
        }
        try file.write(from: buffer)
        return url
    }

    private static func dB(_ rms: Float) -> String {
        rms > 0 ? String(format: "%6.1f dBFS", 20 * log10(rms)) : "  -inf dBFS"
    }

    private static func meter(_ rms: Float) -> String {
        let db = rms > 0 ? 20 * log10(rms) : -90
        let filled = max(0, min(30, Int((db + 60) / 2)))
        return "[" + String(repeating: "#", count: filled) + String(repeating: " ", count: 30 - filled) + "] " + dB(rms)
    }
}

func log(_ area: String, _ message: String) {
    print("[\(area)] \(message)")
}
