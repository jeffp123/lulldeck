import Foundation

/// One frame of analysis for the visualizers, in Shadertoy's terms plus LullDeck's extras.
nonisolated struct AudioFrame: Sendable {
    static let textureWidth = 512

    /// Row 0 of the audio texture: 512 spectrum bytes (Web Audio `getByteFrequencyData` scaling).
    var spectrum = [UInt8](repeating: 0, count: textureWidth)
    /// Row 1: the last 512 mono samples as bytes (128 = silence).
    var waveform = [UInt8](repeating: 128, count: textureWidth)
    /// 0 to 1.
    var bass: Float = 0
    var mid: Float = 0
    var treble: Float = 0
    /// VU levels with about 300 ms ballistics; 0.93 is about 0 dBFS.
    var levelLeft: Float = 0
    var levelRight: Float = 0
    /// 1 on a beat, decaying toward 0.
    var beat: Float = 0
    var sampleRate: Float = 48_000

    static let silent = AudioFrame()
}
