import Synchronization

/// A single-producer ring of interleaved stereo `Float` samples.
///
/// The Core Audio IO block is the only writer; the render thread reads the most recent frames.
/// Writing never allocates or locks: samples go into preallocated storage and one atomic counter
/// is published with release ordering. A reader can race the writer on the oldest slots, which
/// is fine for visualization.
nonisolated final class SampleRing: @unchecked Sendable {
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
        guard channels > 0, frames > 0 else { return }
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
        guard frames > 0 else { return }
        let start = framesWritten.load(ordering: .relaxed)
        for frame in 0..<frames {
            let slot = ((start + frame) % capacityFrames) * 2
            storage[slot] = left[frame]
            storage[slot + 1] = right?[frame] ?? left[frame]
        }
        framesWritten.store(start + frames, ordering: .releasing)
    }

    /// Copies the newest `count` frames, oldest first, into separate channel buffers.
    /// Missing history (right after start) is zero-filled at the front. Returns the end frame index.
    @discardableResult
    func copyLatest(_ count: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) -> Int {
        let end = framesWritten.load(ordering: .acquiring)
        let available = min(count, end, capacityFrames)
        let missing = count - available
        for index in 0..<missing {
            left[index] = 0
            right[index] = 0
        }
        for index in 0..<available {
            let slot = ((end - available + index) % capacityFrames) * 2
            left[missing + index] = storage[slot]
            right[missing + index] = storage[slot + 1]
        }
        return end
    }

    /// Copies interleaved frames written after `position` (at most `maxFrames`, newest kept) and
    /// returns the frame count and the new position. For consumers that need every frame (projectM).
    func read(after position: Int, maxFrames: Int, into destination: UnsafeMutablePointer<Float>) -> (frames: Int, position: Int) {
        let end = framesWritten.load(ordering: .acquiring)
        let pending = min(end - position, maxFrames, capacityFrames)
        guard pending > 0 else { return (0, end) }
        let first = end - pending
        for index in 0..<pending {
            let slot = ((first + index) % capacityFrames) * 2
            destination[index * 2] = storage[slot]
            destination[index * 2 + 1] = storage[slot + 1]
        }
        return (pending, end)
    }
}
