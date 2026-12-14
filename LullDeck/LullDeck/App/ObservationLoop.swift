import Observation

/// Runs `body` now and again whenever an `@Observable` property it read changes, until the
/// returned token is released. For model-to-system bridges that aren't views (Now Playing).
final class ObservationLoop {
    private var active = true

    init(_ body: @escaping @MainActor () -> Void) {
        run(body)
    }

    func cancel() {
        active = false
    }

    private func run(_ body: @escaping @MainActor () -> Void) {
        guard active else { return }
        withObservationTracking {
            body()
        } onChange: { [weak self] in
            // onChange fires before the new value is stored; re-run on the next main-actor turn.
            Task { @MainActor in self?.run(body) }
        }
    }
}
