import Foundation
import Observation

/// The installed visualizers, which one is showing, and hot reload while any is on screen.
@Observable
final class VisualizerModel {
    let audio: AudioCapture
    private(set) var items: [VisualizerItem] = []
    private(set) var current: VisualizerItem?
    /// The compile or load error of the current visualizer, shown over it.
    private(set) var error: String?
    /// libprojectM 4 was found, so MilkDrop presets are offered.
    let milkDropAvailable: Bool

    /// Show the current visualizer faintly behind the Now Playing bar.
    var showsInNowPlayingBar: Bool {
        didSet { UserDefaults.standard.set(showsInNowPlayingBar, forKey: Keys.inBar) }
    }

    /// Show a small visualizer in the mini player.
    var showsInMiniPlayer: Bool {
        didSet { UserDefaults.standard.set(showsInMiniPlayer, forKey: Keys.inMiniPlayer) }
    }

    @ObservationIgnored private let engines: [any VisualizerEngine] = [ShadertoyEngine(), MilkDropEngine()]
    @ObservationIgnored private var demand = 0
    @ObservationIgnored private var watcher: Task<Void, Never>?

    private enum Keys {
        static let current = "visualizer"
        static let inBar = "visualizerInNowPlayingBar"
        static let inMiniPlayer = "visualizerInMiniPlayer"
    }

    init(audio: AudioCapture) {
        self.audio = audio
        milkDropAvailable = MilkDropEngine.isAvailable
        showsInNowPlayingBar = UserDefaults.standard.object(forKey: Keys.inBar) as? Bool ?? true
        showsInMiniPlayer = UserDefaults.standard.object(forKey: Keys.inMiniPlayer) as? Bool ?? true
        rescan()
    }

    // MARK: Choosing

    /// Click to cycle: the next visualizer, wrapping around.
    func cycle(by step: Int = 1) {
        guard !items.isEmpty else { return }
        let index = current.flatMap { item in items.firstIndex { $0.id == item.id } } ?? -step
        select(items[(index + step + items.count) % items.count])
    }

    func select(_ item: VisualizerItem) {
        current = item
        error = nil
        UserDefaults.standard.set(item.id, forKey: Keys.current)
    }

    /// A renderer for the current visualizer, or nil with `error` set.
    func makeRenderer(for item: VisualizerItem) -> (any LDRenderer)? {
        guard let engine = engines.first(where: { $0.canRender(item) }) else { return nil }
        do {
            return try engine.makeRenderer(for: item, audio: audio)
        } catch {
            report(error.localizedDescription, for: item)
            return nil
        }
    }

    /// Called by the view after compiling: nil means it worked.
    func report(_ message: String?, for item: VisualizerItem) {
        guard item.id == current?.id else { return }
        error = message
    }

    // MARK: On screen

    /// A visualizer view appeared: capture audio and watch the files.
    func acquire() {
        audio.acquire()
        demand += 1
        guard demand == 1 else { return }
        rescan()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                self?.rescan()
            }
        }
    }

    func release() {
        audio.release()
        demand = max(0, demand - 1)
        guard demand == 0 else { return }
        watcher?.cancel()
        watcher = nil
    }

    /// Picks up added, removed and edited files. Editing a file changes its item's `modified`,
    /// which makes the views build a fresh renderer (hot reload).
    func rescan() {
        let found = VisualizerCatalog.scan(includeMilkDrop: milkDropAvailable)
        if found != items { items = found }
        let wanted = current?.id ?? UserDefaults.standard.string(forKey: Keys.current)
        let next = found.first { $0.id == wanted } ?? found.first
        if next != current {
            if next?.id != current?.id { error = nil }
            current = next
        }
    }
}
