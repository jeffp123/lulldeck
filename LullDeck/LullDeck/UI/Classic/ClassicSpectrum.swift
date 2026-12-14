import SwiftUI

/// Groups the 512-byte audio spectrum into a few log-spaced bars for the Classic LCD.
nonisolated enum SpectrumBars {
    /// Each bar's level (0 to 1): the loudest bin in its band. Bands run from about 50 Hz to the
    /// top of the spectrum texture, spaced evenly in pitch the way the ear hears them.
    static func levels(_ spectrum: [UInt8], count: Int, sampleRate: Float, fftSize: Int = AudioAnalyzer.fftSize) -> [Float] {
        guard count > 0, !spectrum.isEmpty else { return [] }
        let binHz = sampleRate / Float(fftSize)
        let lowBin = max(1, 50 / binHz)
        let highBin = Float(spectrum.count)
        let ratio = highBin / lowBin
        return (0..<count).map { bar in
            let start = Int(lowBin * pow(ratio, Float(bar) / Float(count)))
            let end = max(start + 1, Int(lowBin * pow(ratio, Float(bar + 1) / Float(count))))
            let band = spectrum[min(start, spectrum.count - 1)..<min(end, spectrum.count)]
            return Float(band.max() ?? 0) / 255
        }
    }
}

/// The LCD's bar spectrum, green to red, in 2-point steps like Winamp's.
struct ClassicSpectrum: View {
    let audio: AudioCapture
    var bars = 19

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let frame = audio.frame()
            let levels = SpectrumBars.levels(frame.spectrum, count: bars, sampleRate: frame.sampleRate)
            Canvas { context, size in
                let gap: CGFloat = 2
                let width = (size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
                var lit = Path()
                for (index, level) in levels.enumerated() {
                    let height = (size.height * CGFloat(level) / 3).rounded(.down) * 3
                    lit.addRect(CGRect(x: CGFloat(index) * (width + gap), y: size.height - height,
                                       width: width, height: height))
                }
                // Scanlines: knock out every third row so bars read as LED steps.
                var steps = Path()
                for y in stride(from: size.height - 3, through: 0, by: -3) {
                    steps.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                }
                context.clip(to: lit)
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 0.18, green: 0.75, blue: 0.37), location: 0),
                        .init(color: Color(red: 0.36, green: 1, blue: 0.6), location: 0.55),
                        .init(color: Color(red: 0.95, green: 0.79, blue: 0.3), location: 0.8),
                        .init(color: Color(red: 1, green: 0.36, blue: 0.33), location: 1),
                    ]),
                    startPoint: CGPoint(x: 0, y: size.height), endPoint: .zero))
                context.fill(steps, with: .color(.black))
            }
        }
        .onAppear { audio.acquire() }
        .onDisappear { audio.release() }
        .accessibilityHidden(true)
    }
}
