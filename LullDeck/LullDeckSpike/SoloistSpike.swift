// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import Foundation

/// Spike A: drive a live Soloist through the Phase 0 checklist.
struct SoloistSpike {
    let socket: SoloistSocket

    /// Connects and reports the auth state Soloist sends on connect.
    static func connect(to url: URL) async throws -> (SoloistSpike, loggedIn: Bool) {
        let socket = SoloistSocket(url: url)
        socket.connect()
        // Soloist opens the socket before it has restored the stored session, so the auth_state sent
        // on connect usually says logged_in=false; about 200 ms later a second one says true.
        // Only treat it as "not paired" if logged_in never turns true.
        let isLoggedIn: (SoloistSocket.Event) -> Bool = { ($0.json["logged_in"] as? Bool) == true }
        var auth = await socket.waitFor("auth_state", after: 0, timeout: .seconds(15), where: isLoggedIn)
        if auth == nil {
            log("soloist", "still not logged in after 15 s; asking with get_auth_state")
            let mark = socket.mark
            try await socket.send("get_auth_state")
            auth = await socket.waitFor("auth_state", after: mark, timeout: .seconds(3), where: isLoggedIn)
        }
        return (SoloistSpike(socket: socket), auth != nil)
    }

    /// `activate`, then report whether Soloist became the active Connect device.
    func activate() async throws -> Bool {
        let mark = socket.mark
        try await socket.send("activate")
        let changed = await socket.waitFor("device_changed", after: mark, timeout: .seconds(8)) {
            ($0.json["is_active"] as? Bool) == true
        }
        try await socket.send("get_state")
        let state = await socket.waitFor("playback_state", after: mark, timeout: .seconds(5))
        let active = changed != nil || (state?.json["is_active"] as? Bool) == true
        log("check", "activate -> is_active \(active)")
        return active
    }

    /// Plays a URI and returns once Soloist reports `playing` with an item.
    func play(_ uri: String, timeout: Duration = .seconds(15)) async throws -> Bool {
        let mark = socket.mark
        try await socket.send("play", ["uri": uri])
        // Switching context while already playing may not emit playback_changed, so confirm with get_state.
        _ = await socket.waitFor("track_changed", after: mark, timeout: timeout)
        let stateMark = socket.mark
        try await socket.send("get_state")
        let state = await socket.waitFor("playback_state", after: stateMark, timeout: .seconds(5))
        let status = state?.json["status"] as? String ?? "no reply"
        let context = SoloistFormat.uri(state?.json["context"])
        let error = socket.eventsSince(mark).first { $0.type == "error" }?.json["message"]
        log("check", "play \(uri) -> status \(status), context \(context)" + (error.map { ", error \($0)" } ?? ""))
        return status == "playing" || status == "buffering"
    }

    /// Exercises the transport commands and logs what each produced.
    func transportChecks() async throws {
        try await expect("pause", [:], event: "playback_changed") { ($0.json["status"] as? String) == "paused" }
        try await expect("play", [:], event: "playback_changed") { ($0.json["status"] as? String) == "playing" }
        // Events only fire on a change, so move away from the default (40) and back.
        try await expect("set_volume", ["volume": 30], event: "volume_changed")
        try await expect("set_volume", ["volume": 40], event: "volume_changed")
        try await expect("seek", ["position_ms": 30_000], event: "position_sync")
        try await expect("skip_next", [:], event: "track_changed")
        try await expect("skip_prev", [:], event: "track_changed")
        try await expect("set_shuffle", ["enabled": true], event: "options_changed")
        try await expect("set_shuffle", ["enabled": false], event: "options_changed")
    }

    /// Full queue for the current context: how many upcoming tracks and from which source.
    @discardableResult
    func fetchQueue() async throws -> [[String: Any]] {
        let mark = socket.mark
        try await socket.send("get_queue", ["limit": 0])
        guard let queue = await socket.waitFor("queue_changed", after: mark, timeout: .seconds(5)) else {
            log("check", "get_queue -> no reply")
            return []
        }
        let upcoming = queue.json["upcoming"] as? [[String: Any]] ?? []
        log("check", "get_queue -> \(upcoming.count) upcoming, sources \(SoloistFormat.sourceTally(upcoming))")
        return upcoming
    }

    /// Can we read a non-owned playlist's tracks by starting it and reading the queue?
    func peek(_ uri: String) async throws {
        let mark = socket.mark
        let started = ContinuousClock.now
        try await socket.send("play", ["uri": uri])
        // Pause as soon as Soloist has loaded the context, to keep the audible blip short.
        _ = await socket.waitFor("context_changed", after: mark, timeout: .seconds(10))
        try await socket.send("pause")
        log("check", "peek paused \((ContinuousClock.now - started).formatted(.units(allowed: [.milliseconds]))) after play")
        let upcoming = try await fetchQueue()
        let names = upcoming.prefix(5).map { SoloistFormat.item($0["item"]) }
        log("check", "peek \(uri): \(upcoming.count) tracks readable. First: \(names.joined(separator: " | "))")
    }

    /// Plays an album through its end and checks what Soloist does next.
    /// Applies the Autoplay guard from REFERENCE.md: pause when the next item came from `autoplay`.
    func autoplayTest(album: String) async throws {
        guard try await play(album) else { return }
        try await Task.sleep(for: .seconds(2))

        // Skip to the album's last track.
        var upcoming = try await fetchQueue()
        var contextLeft = upcoming.filter { ($0["source"] as? String) == "context" }.count
        log("autoplay", "\(contextLeft) context tracks left; skipping to the last one")
        while contextLeft > 0 {
            let mark = socket.mark
            try await socket.send("skip_next")
            _ = await socket.waitFor("track_changed", after: mark, timeout: .seconds(8))
            contextLeft -= 1
        }
        upcoming = try await fetchQueue()
        log("autoplay", "on the last track, upcoming sources: \(SoloistFormat.sourceTally(upcoming))")

        // Seek near the end and watch the transition.
        try await socket.send("get_state")
        try await Task.sleep(for: .milliseconds(500))
        let duration = SoloistFormat.durationMS(socket.latest("playback_state")?.json["item"]) ?? 0
        let mark = socket.mark
        try await socket.send("seek", ["position_ms": max(0, duration - 6_000)])
        guard let next = await socket.waitFor("track_changed", after: mark, timeout: .seconds(25)) else {
            let status = socket.latest("playback_state")?.json["status"] ?? socket.latest("playback_changed")?.json["status"]
            log("autoplay", "RESULT: no track_changed after the album ended; status \(status ?? "?"). Playback stopped by itself.")
            return
        }
        let nextURI = (next.json["item"] as? [String: Any])?["uri"] as? String
        // Autoplay tracks are not listed in `upcoming` ahead of time (verified), so a track that wasn't
        // listed, or a context that no longer matches the album, also counts as autoplay.
        let entry = upcoming.first { (($0["item"] as? [String: Any])?["uri"] as? String) == nextURI }
        let source = entry?["source"] as? String
        let stateMark = socket.mark
        try await socket.send("get_state")
        let state = await socket.waitFor("playback_state", after: stateMark, timeout: .seconds(3))
        let context = SoloistFormat.uri(state?.json["context"])
        log("autoplay", "RESULT: after the album ended Soloist moved to \(SoloistFormat.item(next.json["item"])), "
            + "listed in upcoming: \(entry != nil), source \(source ?? "none"), context now \(context)")
        // Verified: with no Autoplay, Soloist reloads the album at track 1 *paused*. Only act if
        // something unlisted is actually playing.
        let playing = (state?.json["status"] as? String) == "playing"
        if playing && (source == "autoplay" || entry == nil || context != album) {
            try await socket.send("pause")
            log("autoplay", "guard fired: sent pause")
        } else {
            log("autoplay", "guard idle: status \(state?.json["status"] ?? "?"), nothing to stop")
        }
    }

    private func expect(_ command: String, _ fields: [String: Any], event: String,
                        where predicate: (SoloistSocket.Event) -> Bool = { _ in true }) async throws {
        let mark = socket.mark
        try await socket.send(command, fields)
        let result = await socket.waitFor("command_result", after: mark, timeout: .seconds(3))
        let seen = await socket.waitFor(event, after: mark, timeout: .seconds(6), where: predicate)
        let error = socket.eventsSince(mark).first { $0.type == "error" }?.json["message"]
        log("check", "\(command): command_result \(result != nil), \(event) \(seen != nil)"
            + (error.map { ", error \($0)" } ?? ""))
        try await Task.sleep(for: .milliseconds(800))
    }
}
