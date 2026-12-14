# LullDeck: instructions for coding agents

LullDeck is a quiet, native macOS player for your Spotify library. It does search, albums, artists, your playlists, your library, a queue, a mini player and retro audio-reactive visualizers. It never recommends anything. Open source, GPL-3.0.

Read these before writing code, every session:

1. `docs/PLAN.md`: the product plan, decisions and build phases. It is the source of truth for scope.
2. `docs/REFERENCE.md`: verified API details (Soloist WebSocket protocol, Spotify Web API after the February 2026 changes, Core Audio process taps, the Shadertoy compatibility contract, projectM). Prefer it over your memory; Spotify's APIs changed a lot in 2026.
3. `docs/mockups/*.png`: the target look. `docs/mockups/html/` holds the HTML source of each mockup, with exact colors, sizes and fonts.

## Hard rules

- **No recommendations, ever.** No home feed, "made for you", related artists, radio, autoplay suggestions, DJ, smart shuffle, podcasts, audiobooks, lyrics or social features. When a playlist or album ends, playback stops (see "Autoplay guard" in REFERENCE.md).
- **Playback only through Spotify Soloist**, Spotify's official headless player, launched as a child process and controlled over its local WebSocket. Never use librespot, a port of it, Spotify's private endpoints, or Spotify's desktop client ID. Keep all Soloist code behind a `PlaybackEngine` protocol.
- **Never bundle or download Soloist binaries.** Spotify's terms forbid redistributing them. The user downloads Soloist and points LullDeck at it.
- **Never commit secrets.** No Client IDs, tokens or Soloist API keys in the repo. Tokens and the Soloist key go in the Keychain; the Client ID goes in UserDefaults.
- **Spotify branding and attribution** (Spotify Developer Policy): show cover art and metadata whenever something plays; credit Spotify as the source and link back ("Open in Spotify"); keep the app visually distinct from Spotify (the Modern skin's accent is amber `#F2A93B`, not Spotify green; the green in the mockups is an earlier draft); never name anything starting with "Spot"; no commercial features.
- **Personal use model.** Each user registers their own Spotify developer app (Personal tier, up to 5 users) and their own Soloist API key. The app has a first-run setup screen for this.
- **No third-party Swift packages** without asking the human first. Apple frameworks only, plus libprojectM (C library, dynamically linked) for MilkDrop.
- **Licensing.** App code: GPL-3.0. Bundled shaders in `LullDeck/LullDeck/Resources/Visualizers/Shadertoy`: MIT (ours). Bundled MilkDrop presets in `LullDeck/LullDeck/Resources/Visualizers/MilkDrop/M0Rf30`: MIT, by M0Rf30, keep their LICENSE.txt. Never add shaders copied from shadertoy.com to the repo: their default license is CC BY-NC-SA 3.0. Update `THIRD_PARTY_NOTICES.md` when adding anything third-party.

## Project facts

- Xcode project: `LullDeck.xcodeproj`, created by the human with File › New › Project (it may sit at the repo root or in a `LullDeck/` subfolder). One macOS App target named `LullDeck`, SwiftUI lifecycle. `docs/` lives at the repo root. The bundled visualizers live inside the app folder at `LullDeck/LullDeck/Resources/Visualizers` (moved there by the human on Dec 14, 2026).
- Deployment target: macOS 15.0. Apple Silicon only (Soloist ships for arm64 Macs only).
- **App Sandbox must be off.** LullDeck launches the Soloist binary from a user-chosen path and taps another process's audio; the sandbox blocks both. Hardened Runtime can stay on. If loading a Homebrew `libprojectM` fails under Hardened Runtime, embed and re-sign the dylib, or add `com.apple.security.cs.disable-library-validation` to the entitlements, and tell the human which you did.
- Info.plist needs `NSAudioCaptureUsageDescription` (for example: "LullDeck listens to the music it plays so the visualizers can move with it.").
- `LullDeck/LullDeck/Resources/Visualizers` must be copied into the app bundle as a directory, so `Bundle.main.resourceURL/Visualizers/...` works. It sits in the synchronized `LullDeck` folder, so `project.xcproj` lists it under `opaque-folders` (Xcode's "Apply Once to Folder"); without that Xcode flattens the files into `Contents/Resources`.
- User-editable content lives in `~/Library/Application Support/LullDeck/`: `Visualizers/Shadertoy/`, `Visualizers/MilkDrop/`, `Skins/`. Bundled and user folders are both scanned; files reload when they change.
- UI: SwiftUI for screens; AppKit where SwiftUI can't style windows (Classic skin chrome, the floating mini player, the menu bar extra). Visualizer: an OpenGL 4.1 core view (both Shadertoy GLSL and projectM need OpenGL), behind a `VisualizerEngine` protocol.
- Concurrency: models are `@MainActor @Observable`. The Core Audio IO callback must not allocate, lock for long, or touch the main actor; it copies samples into a ring buffer and returns.

## How to work

- Follow the build phases in `docs/PLAN.md` in order. Phase 0 (spikes) comes first: prove Soloist control, PKCE sign-in plus one search, and the process tap before building UI. Report Phase 0 results to the human before moving on.
- Build after every meaningful change with Xcode's build tool, and fix all errors and new warnings before continuing.
- Where REFERENCE.md marks something **unverified**, check it against the live docs or a quick experiment before relying on it, and update REFERENCE.md with what you learned.
- Ask the human for anything only they can do: creating the Spotify developer app, entering the Client ID, generating the Soloist API key, downloading Soloist, approving the Audio Recording permission, signing settings.
- Keep files small and focused: one type per file where reasonable, grouped in folders (`App`, `Spotify`, `Playback`, `Audio`, `Visualizer`, `Skins`, `UI`).
- Write unit tests for logic that doesn't need the network or audio hardware: Web API JSON decoding (including playlist `items`/`item` field names and null entries), Soloist message parsing, the FFT-to-audio-texture mapping, Shadertoy sidecar parsing, and config loading.
- Prefer small, reviewable commits with clear messages. Don't push unless the human asks.
