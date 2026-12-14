// Phase 0 spike for LullDeck, kept as a debugging tool. Proves the risky pieces outside the app.
//
// Secrets never touch a command line or the repo. The Soloist key is prompted for without echo
// (or read from SOLOIST_API_KEY) and handed to `soloist setup-api-key` over stdin; Soloist keeps it
// in its data directory next to its session. Web API tokens live in memory only.
//
//   LULLDECK_CLIENT_ID   Spotify app Client ID (auth, all). Not secret, but keep it out of the repo.
//   SOLOIST_PATH         Path to the soloist binary you downloaded (setup-key, pair, soloist, all)
//   SOLOIST_DATA_DIR     Optional. Soloist data dir; default ~/Library/Application Support/LullDeck/Soloist

import CryptoKit
import Darwin
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

let usageText = """
usage:
  LullDeckSpike tap-tone                 (C) tap an afplay test tone; needs nothing from Spotify
  LullDeckSpike tap <pid> [seconds]      (C) tap any running process
  LullDeckSpike auth                     (B) PKCE sign-in, one search, devices, token refresh
  LullDeckSpike setup-key                (A) store the Soloist API key (prompted, no echo)
  LullDeckSpike pair                     (A) one-time pairing: pick "LullDeck" in a Spotify app
  LullDeckSpike soloist [uri]            (A+C) launch Soloist, control it, tap its audio
  LullDeckSpike all                      everything above, end to end, plus queue peek and autoplay
"""

func usage() -> Never {
    print(usageText)
    exit(2)
}

func environment(_ name: String) -> String? {
    guard let value = ProcessInfo.processInfo.environment[name]?.trimmingCharacters(in: .whitespaces),
          !value.isEmpty else { return nil }
    return value
}

func secret(_ name: String, prompt: String) -> String {
    if let value = environment(name) { return value }
    var buffer = [CChar](repeating: 0, count: 512)
    guard let line = readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) else {
        log("error", "\(name) is not set and there is no terminal to prompt on")
        exit(2)
    }
    return String(cString: line)
}

func soloistBinary() -> URL {
    guard let path = environment("SOLOIST_PATH") else {
        log("error", "Set SOLOIST_PATH to the soloist binary you downloaded from Spotify for Developers")
        exit(2)
    }
    return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
}

func makeSoloist() -> SoloistProcess {
    guard let path = environment("SOLOIST_DATA_DIR") else { return SoloistProcess(binary: soloistBinary()) }
    let directory = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    return SoloistProcess(binary: soloistBinary(), dataDirectory: directory)
}

func clientID() -> String {
    guard let id = environment("LULLDECK_CLIENT_ID") else {
        log("error", "Set LULLDECK_CLIENT_ID to your Spotify app's Client ID")
        exit(2)
    }
    return id
}

/// Ctrl-C stops the Soloist child too, so it never outlives the spike.
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
signal(SIGINT, SIG_IGN)
interrupt.setEventHandler {
    SoloistProcess.current?.terminate()
    exit(130)
}
interrupt.resume()

/// Launches Soloist, connects, and returns nil (after explaining) if it isn't paired yet.
func startSoloist() async throws -> (SoloistProcess, SoloistSpike)? {
    let soloist = makeSoloist()
    try soloist.launch()
    let endpoint = try await soloist.waitForEndpoint()
    let (spike, loggedIn) = try await SoloistSpike.connect(to: endpoint)
    guard loggedIn else {
        log("soloist", "Soloist is running but not logged in. Run `LullDeckSpike pair` first, then pick "
            + "\"LullDeck\" in the Spotify app on a phone or computer on this network.")
        soloist.terminate()
        return nil
    }
    return (soloist, spike)
}

do {
    switch arguments.first {
    case "selftest":
        // RFC 7636 appendix B test vector for S256.
        let challenge = WebAPISpike.base64URL(Data(SHA256.hash(data: Data("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk".utf8))))
        log("selftest", "PKCE S256 vector: \(challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM" ? "PASS" : "FAIL \(challenge)")")
        let verifier = WebAPISpike.randomURLSafe(byteCount: 64)
        log("selftest", "verifier length \(verifier.count) (43...128): \((43...128).contains(verifier.count) ? "PASS" : "FAIL")")
        let form = WebAPISpike.formEncode(["redirect_uri": WebAPISpike.redirectURI, "scope": "a b+c"])
        log("selftest", "form encoding: \(form == "redirect_uri=http%3A%2F%2F127.0.0.1%3A43821%2Fcallback&scope=a%20b%2Bc" ? "PASS" : "FAIL \(form)")")
        log("selftest", "loopback listener up; send it a request within 30 s")
        let query = try await LoopbackReceiver(port: WebAPISpike.redirectPort).waitForCallback(timeout: .seconds(30))
        log("selftest", "loopback received: \(query.sorted { $0.key < $1.key })")

    case "tap-tone":
        try await TapSpike.runToneTest(seconds: 6)

    case "tap":
        guard arguments.count >= 2, let pid = pid_t(arguments[1]) else { usage() }
        let seconds = arguments.count >= 3 ? Double(arguments[2]) ?? 10 : 10
        try await TapSpike.meter(pid: pid, seconds: seconds)

    case "auth":
        let api = WebAPISpike(clientID: clientID())
        try await api.signIn()
        _ = try await api.search("boards of canada")
        _ = try await api.devices()
        try await api.refresh()

    case "setup-key":
        try makeSoloist().storeAPIKey(secret("SOLOIST_API_KEY", prompt: "Soloist API key: "))

    case "pair":
        let soloist = makeSoloist()
        log("pair", "waiting: open Spotify on your phone or another computer on this network and choose \"LullDeck\"")
        let status = try soloist.pair()
        log("pair", status == 0 ? "paired; session stored in \(soloist.dataDirectory.path)" : "pairing exited with \(status)")

    case "soloist":
        guard let (soloist, spike) = try await startSoloist() else { exit(1) }
        defer { soloist.terminate() }
        _ = try await spike.activate()
        if arguments.count >= 2, try await spike.play(arguments[1]) {
            try await spike.transportChecks()
            try await spike.fetchQueue()
            try await TapSpike.meter(pid: soloist.pid, seconds: 8)
            try await spike.socket.send("pause")
        }
        try await Task.sleep(for: .seconds(1))

    case "all":
        let api = WebAPISpike(clientID: clientID())
        try await api.signIn()
        let findings = try await api.search("boards of canada")
        guard let (soloist, spike) = try await startSoloist() else { exit(1) }
        defer { soloist.terminate() }

        log("phase0", "--- Connect device before activate (Web API view)")
        _ = try await api.devices()
        let active = try await spike.activate()
        log("phase0", "--- Connect device after activate")
        let devices = try await api.devices()
        if !active, let id = devices.first(where: { ($0["name"] as? String) == "LullDeck" })?["id"] as? String {
            try await api.transferPlayback(to: id)
        }

        guard let album = findings.albumURI else { throw TapError(description: "Search found no album") }
        log("phase0", "--- Play an album and tap Soloist's audio")
        if try await spike.play(album) {
            try await TapSpike.meter(pid: soloist.pid, seconds: 8)
            log("phase0", "--- Transport commands")
            try await spike.transportChecks()
            try await spike.fetchQueue()
        }
        if let foreign = findings.foreignPlaylistURI {
            log("phase0", "--- Peek a playlist you don't own via the queue")
            try await spike.peek(foreign)
        }
        if let editorial = findings.editorialPlaylistURI {
            log("phase0", "--- play on a Spotify-owned editorial playlist")
            _ = try await spike.play(editorial)
            try await spike.socket.send("pause")
        }
        log("phase0", "--- Autoplay after the album ends")
        try await spike.autoplayTest(album: album)
        try await Task.sleep(for: .seconds(1))
        log("phase0", "done")

    default:
        usage()
    }
} catch {
    log("error", "\(error)")
    SoloistProcess.current?.terminate()
    exit(1)
}
