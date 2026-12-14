// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import Synchronization

/// A single-producer ring of interleaved stereo `Float` samples.
///
/// The Core Audio IO block is the only writer; any other thread may read the most
/// recent frames. Writing never allocates or locks: samples go into preallocated
/// storage and a single atomic counter is published with release ordering.
/// A reader can race the writer on the oldest slots, which is acceptable for
/// level metering and visualization.
final class SampleRing: @unchecked Sendable {
    let capacityFrames: Int
    private let storage: UnsafeMutablePointer<Float>
    private let framesWritten = Atomic<Int>(0)

    init(capacityFrames: Int) {
        self.capacityFrames = capacityFrames
        storage = .allocate(capacity: capacityFrames * 2)
        storage.initialize(repeating: 0, count: capacityFrames * 2)
    }

    deinit {
        storage.deallocate()
    }

    /// Total frames written since creation.
    var totalFrames: Int { framesWritten.load(ordering: .acquiring) }

    /// Audio thread only. `source` holds `frames * channels` interleaved samples.
    func writeInterleaved(_ source: UnsafePointer<Float>, frames: Int, channels: Int) {
        guard channels > 0 else { return }
        let start = framesWritten.load(ordering: .relaxed)
        for frame in 0..<frames {
            let slot = ((start + frame) % capacityFrames) * 2
            let left = source[frame * channels]
            storage[slot] = left
            storage[slot + 1] = channels > 1 ? source[frame * channels + 1] : left
        }
        framesWritten.store(start + frames, ordering: .releasing)
    }

    /// Audio thread only. Non-interleaved buffers; mono if `right` is nil.
    func writePlanar(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int) {
        let start = framesWritten.load(ordering: .relaxed)
        for frame in 0..<frames {
            let slot = ((start + frame) % capacityFrames) * 2
            storage[slot] = left[frame]
            storage[slot + 1] = right?[frame] ?? left[frame]
        }
        framesWritten.store(start + frames, ordering: .releasing)
    }

    /// RMS of each channel over the most recent `frameCount` frames.
    func rms(lastFrames frameCount: Int) -> (left: Float, right: Float) {
        let end = framesWritten.load(ordering: .acquiring)
        let count = min(frameCount, end, capacityFrames)
        guard count > 0 else { return (0, 0) }
        var sumLeft: Float = 0
        var sumRight: Float = 0
        for frame in (end - count)..<end {
            let slot = (frame % capacityFrames) * 2
            sumLeft += storage[slot] * storage[slot]
            sumRight += storage[slot + 1] * storage[slot + 1]
        }
        return ((sumLeft / Float(count)).squareRoot(), (sumRight / Float(count)).squareRoot())
    }
}
