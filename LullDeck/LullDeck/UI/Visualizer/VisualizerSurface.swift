import AppKit
import SwiftUI

/// The current visualizer, drawn live with OpenGL. Clicking cycles to the next one when
/// `cyclesOnClick` is set. Audio is captured while at least one surface is on screen.
struct VisualizerSurface: NSViewRepresentable {
    let model: VisualizerModel
    var cyclesOnClick = true
    /// Only the main surface reports compile errors, so a second one doesn't overwrite them.
    var reportsErrors = true

    final class Coordinator {
        let model: VisualizerModel
        /// The item (including its modification date) the view's renderer was built from.
        var loaded: VisualizerItem?

        init(model: VisualizerModel) {
            self.model = model
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> LDVisualizerView {
        let view = LDVisualizerView(frame: .zero)
        let audio = model.audio
        view.audioProvider = { _, frame in
            frame.pointee = LDAudioFrame(audio.frame())
        }
        model.acquire()
        view.running = true
        return view
    }

    func updateNSView(_ view: LDVisualizerView, context: Context) {
        let model = model
        view.onClick = cyclesOnClick ? { model.cycle() } : nil
        let item = model.current
        guard item != context.coordinator.loaded else { return }
        context.coordinator.loaded = item
        guard let item else {
            view.renderer = nil
            return
        }
        view.renderer = model.makeRenderer(for: item)
        view.onPrepared = reportsErrors ? { message in model.report(message, for: item) } : nil
    }

    static func dismantleNSView(_ view: LDVisualizerView, coordinator: Coordinator) {
        view.running = false
        view.audioProvider = nil
        view.onClick = nil
        view.onPrepared = nil
        view.renderer = nil
        coordinator.model.release()
    }
}

extension LDAudioFrame {
    /// Copies Swift's analysis into the C struct the renderers read.
    init(_ frame: AudioFrame) {
        self.init()
        withUnsafeMutableBytes(of: &spectrum) { bytes in
            frame.spectrum.withUnsafeBytes { bytes.copyMemory(from: $0) }
        }
        withUnsafeMutableBytes(of: &waveform) { bytes in
            frame.waveform.withUnsafeBytes { bytes.copyMemory(from: $0) }
        }
        bass = frame.bass
        mid = frame.mid
        treble = frame.treble
        levelLeft = frame.levelLeft
        levelRight = frame.levelRight
        beat = frame.beat
        sampleRate = frame.sampleRate
    }
}
