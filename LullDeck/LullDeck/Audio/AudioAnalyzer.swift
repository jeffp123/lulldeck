import Accelerate
import Foundation

/// Turns the newest audio into an `AudioFrame` each video frame. Runs on the render thread.
///
/// The spectrum mimics the Web Audio `AnalyserNode` defaults Shadertoy uses (REFERENCE.md §4):
/// 2048-sample frames, Blackman window, |X[k]| / N, smoothing 0.8, bytes from -100 to -30 dB.
/// Automatic gain lifts quiet sources first (Soloist measured about -50 dBFS RMS).
nonisolated final class AudioAnalyzer {
    static let fftSize = 2048
    static let minDecibels: Float = -100
    static let maxDecibels: Float = -30
    static let smoothing: Float = 0.8

    /// Lift quiet audio toward this RMS (about -14 dBFS), by at most `maxGain`.
    var automaticGain = true
    static let targetRMS: Float = 0.2
    static let maxGain: Float = 100

    private let log2n = vDSP_Length(11)
    private let fft: FFTSetup
    private var window = [Float](repeating: 0, count: fftSize)
    private var left = [Float](repeating: 0, count: fftSize)
    private var right = [Float](repeating: 0, count: fftSize)
    private var mono = [Float](repeating: 0, count: fftSize)
    private var windowed = [Float](repeating: 0, count: fftSize)
    private var real = [Float](repeating: 0, count: fftSize / 2)
    private var imaginary = [Float](repeating: 0, count: fftSize / 2)
    private var smoothed = [Float](repeating: 0, count: fftSize / 2)

    private(set) var gain: Float = 1
    private var envelope: Float = 0
    private var vuLeft: Float = 0
    private var vuRight: Float = 0
    private var bassAverage: Float = 0
    private var beat: Float = 0
    private var lastBeatTime: TimeInterval = 0
    private var lastTime: TimeInterval?

    init() {
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        // Web Audio's Blackman window: a0 = 0.42, a1 = 0.5, a2 = 0.08, over n / N.
        let n = Float(Self.fftSize)
        for i in 0..<Self.fftSize {
            let x = Float(i) / n
            window[i] = 0.42 - 0.5 * cos(2 * .pi * x) + 0.08 * cos(4 * .pi * x)
        }
    }

    deinit {
        vDSP_destroy_fftsetup(fft)
    }

    func reset() {
        smoothed = [Float](repeating: 0, count: Self.fftSize / 2)
        gain = 1
        envelope = 0
        vuLeft = 0
        vuRight = 0
        bassAverage = 0
        beat = 0
        lastTime = nil
    }

    /// Analyzes the newest 2048 frames in the ring.
    func analyze(_ ring: SampleRing, sampleRate: Double, at time: TimeInterval) -> AudioFrame {
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                _ = ring.copyLatest(Self.fftSize, left: l.baseAddress!, right: r.baseAddress!)
            }
        }
        return analyzeLoaded(sampleRate: Float(sampleRate), at: time)
    }

    /// Analyzes given channels (tests and other sources). Each must hold `fftSize` samples.
    func analyze(left newLeft: [Float], right newRight: [Float], sampleRate: Float, at time: TimeInterval) -> AudioFrame {
        left = Array(newLeft.prefix(Self.fftSize))
        right = Array(newRight.prefix(Self.fftSize))
        return analyzeLoaded(sampleRate: sampleRate, at: time)
    }

    private func analyzeLoaded(sampleRate: Float, at time: TimeInterval) -> AudioFrame {
        let dt = Float(lastTime.map { max(0, min(time - $0, 0.25)) } ?? (1.0 / 60))
        lastTime = time
        var frame = AudioFrame()
        frame.sampleRate = sampleRate

        // Mono mix, then automatic gain from a slow RMS envelope (fast attack, slow release).
        vDSP.add(left, right, result: &mono)
        vDSP.multiply(0.5, mono, result: &mono)
        let recentRMS = rms(mono, last: 1024)
        if recentRMS > envelope {
            envelope += (recentRMS - envelope) * min(1, dt / 0.3)
        } else {
            envelope += (recentRMS - envelope) * min(1, dt / 4)
        }
        if automaticGain {
            // Below about -80 dBFS treat it as silence: don't amplify the noise floor.
            let wanted = envelope > 1e-4 ? min(Self.maxGain, max(1, Self.targetRMS / envelope)) : gain
            gain += (wanted - gain) * min(1, dt / 1.5)
        } else {
            gain = 1
        }
        if gain != 1 {
            vDSP.multiply(gain, mono, result: &mono)
            vDSP.multiply(gain, left, result: &left)
            vDSP.multiply(gain, right, result: &right)
        }

        // Waveform: the last 512 samples, byte = 128 * (1 + sample).
        let waveStart = Self.fftSize - AudioFrame.textureWidth
        for i in 0..<AudioFrame.textureWidth {
            let value = 128 * (1 + mono[waveStart + i])
            frame.waveform[i] = UInt8(max(0, min(255, value)))
        }

        computeSpectrum(into: &frame)
        computeBands(into: &frame, sampleRate: sampleRate)
        computeLevels(into: &frame, dt: dt)
        computeBeat(into: &frame, dt: dt, time: time)
        return frame
    }

    private func computeSpectrum(into frame: inout AudioFrame) {
        vDSP.multiply(mono, window, result: &windowed)
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Self.fftSize / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(Self.fftSize / 2))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
            }
        }
        // vDSP's real FFT is scaled by 2; Web Audio divides |X| by N. Bin 0 packs DC and Nyquist.
        let scale = 1 / (2 * Float(Self.fftSize))
        let range = Self.maxDecibels - Self.minDecibels
        for k in 0..<(Self.fftSize / 2) {
            let re = real[k]
            let im = k == 0 ? 0 : imaginary[k]
            let magnitude = (re * re + im * im).squareRoot() * scale
            smoothed[k] = Self.smoothing * smoothed[k] + (1 - Self.smoothing) * magnitude
            if k < AudioFrame.textureWidth {
                let db = 20 * log10(max(smoothed[k], 1e-12))
                let byte = (db - Self.minDecibels) / range * 255
                frame.spectrum[k] = UInt8(max(0, min(255, byte)))
            }
        }
    }

    /// Bass 20–250 Hz, mid 250–4 kHz, treble 4–11 kHz, from the spectrum bytes (0 to 1).
    private func computeBands(into frame: inout AudioFrame, sampleRate: Float) {
        let binWidth = sampleRate / Float(Self.fftSize)
        func band(_ low: Float, _ high: Float) -> Float {
            let first = max(1, Int(low / binWidth))
            let last = min(AudioFrame.textureWidth - 1, Int(high / binWidth))
            guard last >= first else { return 0 }
            var sum: Float = 0
            for k in first...last { sum += Float(frame.spectrum[k]) }
            return sum / Float(last - first + 1) / 255
        }
        frame.bass = band(20, 250)
        frame.mid = band(250, 4000)
        frame.treble = band(4000, 11000)
    }

    /// VU: RMS of the last ~1024 frames per channel, 300 ms ballistics, (dB + 40) / 43.
    private func computeLevels(into frame: inout AudioFrame, dt: Float) {
        func vu(_ samples: [Float]) -> Float {
            let value = rms(samples, last: 1024)
            return max(0, min(1, (20 * log10(max(value, 1e-6)) + 40) / 43))
        }
        let coefficient = min(1, dt / 0.3)
        vuLeft += (vu(left) - vuLeft) * coefficient
        vuRight += (vu(right) - vuRight) * coefficient
        frame.levelLeft = vuLeft
        frame.levelRight = vuRight
    }

    /// A beat is bass well above its running average, at most every 250 ms; it decays over ~150 ms.
    private func computeBeat(into frame: inout AudioFrame, dt: Float, time: TimeInterval) {
        let bass = frame.bass
        beat *= exp(-dt / 0.15)
        if bass > 0.35, bass > bassAverage * 1.25, time - lastBeatTime > 0.25 {
            beat = 1
            lastBeatTime = time
        }
        bassAverage += (bass - bassAverage) * min(1, dt / 1.0)
        frame.beat = beat
    }

    private func rms(_ samples: [Float], last count: Int) -> Float {
        let slice = samples.suffix(count)
        guard !slice.isEmpty else { return 0 }
        return slice.withContiguousStorageIfAvailable { vDSP.rootMeanSquare($0) } ?? 0
    }
}
