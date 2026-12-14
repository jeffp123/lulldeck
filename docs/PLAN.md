# LullDeck: a bare-bones native Spotify client for macOS

Plan as of Dec 13, 2026

## Recommendation

Build LullDeck as a native Swift app (SwiftUI, with AppKit where windows need custom chrome) that plays audio through Spotify Soloist, Spotify's official headless player, and uses the Spotify Web API for search, library and playlists. Nothing available today meets every requirement: native Mac, bare bones, no recommendations, and a retro audio-reactive visualizer.

- **Playback is solved by Soloist.** Spotify released it in August 2026 and added Apple Silicon Macs in October. It runs as a hidden child process that LullDeck controls over a local WebSocket.
- **librespot is no longer a safe foundation.** Spotify is refusing librespot's audio-key requests on a growing share of accounts, which breaks ncspot, Psst-style cores and their forks.
- **Swift beats Rust here.** Rust's main draw was librespot. Without it, Swift gives the most native feel, the smallest footprint, and direct access to Core Audio, Metal and the system Now Playing controls.
- **The visualizer reacts to the real music.** LullDeck taps Soloist's audio with Core Audio process taps (macOS 14.2+) and runs an FFT, feeding spectrum bars, an oscilloscope, VU needles and MilkDrop-style visuals.
- **No recommendations comes almost for free.** Spotify's API for personal apps no longer offers recommendations, related artists, browse categories or new releases, so there is nothing to hide.

## Existing clients

Two projects come close: Spotifast has the retro features but also a recommendations Home and a non-native UI, and Spotifly is native and minimal but has no visualizer and rides on librespot's protocol. Worth ten minutes each before building.

| Client | Stack | Playback | What fits | What misses |
| --- | --- | --- | --- | --- |
| [Spotifast](https://github.com/crmne/spotifast) | Rust + egui | Soloist or librespot | Native-speed, Winamp-style mini player, MilkDrop visualizers, Mac EQ (macOS 14.2+) | Home view shows recommendations; very feature-rich; egui widgets don't feel like a Mac app |
| [Spotifly](https://github.com/ralph/Spotifly) | SwiftUI | Pure-Swift port of librespot's protocol | Native, lightweight, library, search, queue, keyboard shortcuts | Needs macOS 27; uses Spotify's private endpoints and desktop client ID; no visualizer |
| [Psst](https://github.com/jpochyla/psst) | Rust + Druid | librespot-derived core | Native GUI, no Electron | Self-described as very early, lacking features and stability |
| [spotify-qt](https://github.com/kraxarn/spotify-qt) | C++ + Qt | Needs a separate player (librespot) | Light, cross-platform | Remote control only; Qt look; no visualizer |
| [ncspot](https://github.com/hrkfdn/ncspot) | Rust TUI | librespot | Fast, keyboard-driven | Text only; exposed to librespot audio-key refusals |
| [Spoty](https://github.com/ladroxd/Spoty) | Rust + egui | Soloist | Tiny, about 30 MB RAM | Windows only |
| [Pod](https://github.com/Iskrata/pod) | SwiftUI + AppKit, Rust bridge | Embedded Rust bridge | Retro fun, native | An iPod Classic recreation, not a Spotify browser |

## The 2026 landscape

Three changes this year decide the architecture: librespot is being locked out, Soloist arrived as the official replacement, and the Web API for personal apps shrank.

### librespot audio keys are being refused

Spotify moved to a newer copy-protection scheme and migrates accounts in groups. Once an account moves, every librespot audio-key request is refused for every track, whatever the client or librespot version ([librespot PR 1844](https://github.com/librespot-org/librespot/pull/1844), [SpotOn troubleshooting](https://github.com/stiefenm/spoton/blob/main/TROUBLESHOOTING.md)). Older accounts can still work today but may be moved later. This rules out building on ncspot, librespot, or a port of its protocol.

### Spotify Soloist is the official headless player

- Runs on Apple Silicon Macs (macOS 13+), Linux and Windows; shows up as a Spotify Connect device ([docs](https://developer.spotify.com/documentation/soloist)).
- Each user generates their own Soloist API key in the developer dashboard; the key's account needs Premium.
- Binaries must not be redistributed, so LullDeck links to the official download page. Builds expire after 90 days and must be replaced.
- Start with `--ws 127.0.0.1:0` to open a local WebSocket; the chosen port is written to `ws.port` in its data directory. It has no authentication, so bind to loopback only ([features](https://developer.spotify.com/documentation/soloist/features)).
- Commands: `play {uri}` (track, album or playlist), `pause`, `skip_next`, `skip_prev`, `seek`, `set_volume`, `set_shuffle`, `set_repeat_context`, `set_repeat_track`, `add_to_queue`, `activate`, `deactivate`, `get_state`, `get_queue` ([WebSocket reference](https://developer.spotify.com/documentation/soloist/reference/websocket-api)).
- Events: `playback_state`, `track_changed`, `position_sync`, `queue_changed`. The queue carries full metadata for up to 80 upcoming tracks.
- Premium gets lossless audio up to 24-bit/44.1 kHz.

### Web API limits for personal apps

- Development Mode is now the Personal tier: your own Client ID, owner on Premium, at most 5 users per app.
- Search returns at most 10 results per page (default 5), down from 50, so results need paging.
- Removed: artist top tracks, new releases, browse categories, and the batch "get several" endpoints. Recommendations, related artists and audio features were already closed to new apps in November 2024.
- Playlists you don't own return metadata only, with no track list. Spotify-owned editorial playlists are not readable. *(Phase 0 found otherwise for public playlists owned by other users: their tracks came back in full. Editorial playlists show up as `null` in search. See REFERENCE.md §2.)*
- Still available: search, albums, album tracks, artists, artist albums, your playlists (create, edit, add, remove, reorder), library save and remove, and the player endpoints ([migration guide](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide)).
- Updated Developer Terms bind all apps from January 7, 2027 ([announcement](https://developer.spotify.com/blog/2026-12-08-updates-to-spotify-for-developers)).

## Requirements

- **Target:** Apple Silicon Mac, macOS 15 or newer. Spotify Premium. Personal use (the 5-user cap is fine).
- **Core:** search tracks, albums, artists and playlists; create, edit and search your own playlists.
- **Also in v1:** Your Library (liked songs, saved albums, followed artists), a queue view, a Winamp-size mini player, media keys, Now Playing and a menu bar control.
- **Look:** two skins. *Classic* is a Winamp 2.x homage (dark chrome, green LED digits, pixel type, beveled buttons). *Modern* is a clean native Mac window where only the visualizer goes retro.
- **Visualizer:** all four modes, cycled by clicking the display as Winamp did: spectrum bars with falling peaks, oscilloscope, analog VU needles, and MilkDrop-style flow.
- **Never:** Home feeds, recommendations, Made For You, radio, podcasts, audiobooks, social features, Canvas videos.

## Platform decision

Swift with SwiftUI and AppKit, plus Soloist for audio, is the choice. A GUI on top of ncspot is not viable, and a Rust GUI is a reasonable second place only if you later want Windows or Linux.

| Option | Verdict | Reasoning |
| --- | --- | --- |
| Swift: SwiftUI + AppKit + Soloist | **Chosen** | Native controls, text and accessibility for free; Core Audio taps, Accelerate (FFT) and Metal are first-party; MPNowPlayingInfoCenter and media keys are one framework away; smallest binary and memory use |
| Rust GUI (egui, iced or GPUI) + Soloist | Runner-up | Cross-platform, and Spotifast proves it can look retro; but widgets, text input and menus don't behave like a Mac app, and Core Audio needs bindings |
| GUI on top of ncspot | Rejected | ncspot's playback is librespot, which inherits the audio-key refusals; you would still write every screen yourself |
| Fork Spotifly | Rejected | Requires macOS 27 and depends on Spotify's private endpoints and desktop client ID |
| Tauri or another webview shell | Rejected | Lighter than Electron, but still a web UI, which is what you want to escape |

**How the UI is split.** SwiftUI handles lists, search, navigation and settings. AppKit handles the windows SwiftUI can't style: the borderless Classic skin window, the always-on-top mini player (an `NSPanel`), and the menu bar extra. The visualizer is an OpenGL view, because both Shadertoy shaders and MilkDrop presets are written for OpenGL (see Visualizer).

## Architecture

LullDeck never speaks Spotify's streaming protocol. It sends commands to Soloist, asks the Web API for catalog and library data, and only listens to the sound Soloist is already playing.

![LullDeck architecture](architecture.png)

Soloist is the only accented part because it is the only piece LullDeck does not own: it must be downloaded by you, kept under 90 days old, and treated as an external dependency behind a `PlaybackEngine` protocol.

## v1 features

Five places in the app, no more: Search, Library, Playlists, Queue and Now Playing. Every screen answers "what do I want to hear?" and nothing suggests an answer.

| Area | What it does | API source | Constraint to design around |
| --- | --- | --- | --- |
| Search | One field, scoped to Tracks, Albums, Artists or Playlists; Return plays, ⌘Return queues | Web API `GET /search` | 10 results per page, so fetch the next page on scroll |
| Album | Cover, tracklist, play, save to library, add tracks to a playlist | `GET /albums/{id}`, album tracks | None |
| Artist | Discography grouped into Albums, Singles, Compilations | `GET /artists/{id}`, artist albums | No top tracks, no related artists: this is a feature here |
| Playlists | List yours; create, rename, describe, add, remove and reorder tracks; filter your own locally; find public ones via search | `GET /me/playlists`, `POST /me/playlists`, `/playlists/{id}/items` | Other people's playlists show no track list (see below) |
| Library | Liked songs, saved albums, followed artists; heart to save or remove | `GET /me/tracks`, `/me/albums`, `/me/following`, `PUT`/`DELETE /me/library` | None |
| Queue | Up next with full metadata; add to queue from anywhere | Soloist `get_queue`, `queue_changed`, `add_to_queue` | Soloist doesn't expose reordering or removal, so v1 shows and appends only |
| Now Playing | Art, title, artist, album, scrubber, volume, shuffle, repeat, visualizer behind | Soloist events | None |
| Mini player | Always-on-top panel, full size or a one-line window-shade strip, in either skin | Same as Now Playing | None |
| System | Media keys, Control Center Now Playing, menu bar extra with track and controls | MPRemoteCommandCenter, MPNowPlayingInfoCenter, MenuBarExtra | None |

**Playlists you don't own.** Phase 0 showed the Web API *does* return the tracks of public playlists owned by other users, so LullDeck shows them like any other playlist. If a playlist comes back without tracks, LullDeck shows the header (name, owner, cover) with Play and Save. Peeking through Soloist's queue is not worth it: it starts playback and right after `play` returned only 3 upcoming tracks.

**Deliberately left out:** Home, recommendations, Made For You, Discover, Smart Shuffle, DJ, radio, podcasts, audiobooks, lyrics, friend activity, Canvas videos, notifications. Soloist's Autoplay (similar tracks after a context ends) must be switched off or stopped by LullDeck; see Risks.

## Visualizer

LullDeck plays Shadertoy-compatible shaders and MilkDrop presets, both driven by the real audio Soloist is playing. Dropping a file into a folder adds it, and the app ships with a starter set.

**Audio pipeline**

1. LullDeck launches Soloist itself, so it knows the child's PID, and translates it to a Core Audio process object (`kAudioHardwarePropertyTranslatePIDToProcessObject`).
2. It creates a `CATapDescription` for a stereo mixdown of that process, left unmuted, then `AudioHardwareCreateProcessTap` and a private aggregate device that reads the tap.
3. The IO callback copies float PCM into a lock-free ring buffer. Nothing else runs on the audio thread.
4. Each frame, the analyzer takes the latest 2,048 samples, applies a Hann window and runs an FFT with Accelerate's vDSP. It produces 512 spectrum values and 512 waveform samples, plus bass, mid, treble, left and right levels, and a beat flag.

The tap needs the Audio Recording permission (`NSAudioCaptureUsageDescription` in Info.plist). macOS asks once.

**Shadertoy compatibility**

- A visualizer is a `.glsl` file with Shadertoy's entry point: `void mainImage(out vec4 fragColor, in vec2 fragCoord)`.
- LullDeck provides Shadertoy's uniforms: `iResolution`, `iTime`, `iTimeDelta`, `iFrame`, `iMouse`, `iDate`, `iSampleRate`, `iChannel0` to `iChannel3` and `iChannelResolution`.
- Audio arrives the way Shadertoy delivers it: a 512 x 2 texture on `iChannel0`, row 0 the spectrum and row 1 the waveform. Most audio-reactive shaders from shadertoy.com paste in unchanged.
- An optional sidecar `name.json` sets title, author, license, channel inputs and a Buffer A pass for feedback effects. Full multipass (Buffers B to D, Common) comes later.
- Extra uniforms for new shaders: `iBass`, `iMid`, `iTreble`, `iLevelL`, `iLevelR`, `iBeat`. Shaders that don't declare them are unaffected.
- Shadertoy code is GLSL ES 3.0; LullDeck wraps it in a small header so it compiles as desktop GLSL 4.1.
- Folder: `~/Library/Application Support/LullDeck/Visualizers/Shadertoy/`. Files reload when saved, and compile errors appear over the display.

**MilkDrop presets**

- Rendered by libprojectM 4.1 or newer (LGPL-2.1, which combines with LullDeck's GPL-3.0), fed the same audio.
- Folder: `~/Library/Application Support/LullDeck/Visualizers/MilkDrop/` for `.milk` files and their textures. Point it at any pack, such as Cream of the Crop (about 10,000 presets).
- Big community packs are not bundled: their licensing is mixed and some filenames are offensive. `.milk2` (MilkDrop 3) files aren't supported by projectM.

**Included presets**

| Preset | Format | Look | License |
| --- | --- | --- | --- |
| Phosphor Bars | Shadertoy | Segmented spectrum bars, green to amber to red, with falling peak caps | MIT (LullDeck) |
| Scope | Shadertoy | Glowing oscilloscope trace with phosphor persistence | MIT (LullDeck) |
| Twin VU | Shadertoy | Two analog needles on a cream dial, red zone past 0 dB | MIT (LullDeck) |
| Lava Lull | Shadertoy | Feedback-warped color flow that pulses on beats (uses Buffer A) | MIT (LullDeck) |
| Six presets by M0Rf30, including Aurora Cathedral and Nebula Forge | MilkDrop | Original MilkDrop 2 presets with warp and comp shaders | MIT, credited |

Bundled shaders are MIT so anyone can reuse them. Community shaders from shadertoy.com are not bundled: their default license is CC BY-NC-SA 3.0, which doesn't mix with GPL. Users add their own.

**Rendering:** one OpenGL 4.1 view hosts both engines, behind a `VisualizerEngine` protocol. Apple has deprecated OpenGL but still ships it; a Metal path can replace it later without touching the rest of the app. Click the display to cycle visualizers. Rendering pauses when the window is hidden, and the built-ins should stay under 5% CPU.

## Build phases

Seven phases, each ending in something you can run. Phase 0 is a throwaway spike that proves the three risky pieces before any UI work; if one fails, revisit the plan there.

1. **Phase 0: spikes (gate).** A command-line Swift target that (a) launches Soloist with `--ws 127.0.0.1:0`, reads `ws.port`, and plays a hard-coded album URI; (b) signs in to the Web API with PKCE and runs one search; (c) taps Soloist's audio and prints RMS levels. Also test: first-run pairing without another Spotify app, `activate`, Autoplay behavior, and peeking a non-owned playlist via the queue.
2. **Phase 1: shell and plumbing.** Xcode project, app structure, Keychain storage for tokens and the Soloist key, a `SoloistManager` (find binary, launch, restart on crash, watch the 90-day build expiry), a `SpotifyAPI` client with 429 back-off, and a first-run setup flow.
3. **Phase 2: browse and play.** Search with paging, album and artist pages, playing anything, a basic Now Playing bar. Keyboard-first: ⌘F, arrows, Return.
4. **Phase 3: playlists and library.** Playlist CRUD, add to playlist (context menu and drag), reorder, liked songs, saved albums, followed artists.
5. **Phase 4: visualizer.** The tap pipeline, then the Shadertoy host with the four bundled shaders, then projectM for MilkDrop presets, with hot reload and click to cycle.
6. **Phase 5: system integration.** Queue view, mini player panel, menu bar extra, media keys and Now Playing.
7. **Phase 6: skins and polish.** Classic (Winamp 2.x) and Modern skins, bitmap-style fonts, accessibility labels, empty and error states, ad-hoc code signing for your own Mac.

**Later:** load real Winamp classic skins (`.wsz` files, a ZIP of bitmaps) in the Classic skin, and full Shadertoy multipass.

## Risks and open questions

| Risk | Likelihood | Mitigation |
| --- | --- | --- |
| Soloist is four months old; its CLI or WebSocket protocol may change | Medium | Keep all Soloist code behind one `PlaybackEngine` protocol; pin to a tested build; log unknown messages instead of crashing |
| Soloist builds expire after 90 days and can't be bundled | Certain | Settings shows the build's age; at 75 days LullDeck links to the official download page |
| Autoplay keeps playing similar tracks after an album or playlist ends | Low (was High) | Phase 0: Soloist has no flag, but at the end of an album it reset to track 1 and paused; no autoplay. Keep the guard (pause only if something outside the context is *playing*) and re-test with the account's Autoplay setting on |
| First run requires choosing the Soloist device once from another Spotify app | Certain (once) | Verified: `--pair` plus picking "LullDeck" in a Spotify app on the same network, once. Afterwards `activate` is enough. The setup screen shows a one-screen pairing guide |
| New Developer Terms on January 7, 2027 | Low | LullDeck uses only the public Web API and Spotify's own player; reread the terms before Phase 1 |
| **Developer Policy vs. the audio-reactive visualizer.** §III.13: "Do not analyze the Spotify Content … for any purpose"; §III.6: "Do not synchronize any sound recordings with any visual media …". An FFT of Spotify audio driving visuals plausibly falls under both (found Dec 13, 2026) | Unknown, possibly high | **Decided Dec 14, 2026 (human): build it as planned.** LullDeck is a personal project with custom visualizations; capturing the output audio is no different in kind from a standalone visualizer listening to the system output. The risk to the personal developer app is accepted. Nothing from the analysis is stored or sent anywhere |
| Refresh tokens expire 6 months after sign-in (since July 2026) | Certain | Store `authorizedAt`, show the date in Settings, handle `invalid_grant` by going straight back to sign-in |
| Web API quota (shared per developer account) and the 10-result search cap | Medium | Cache album and artist pages in memory; debounce search by 250 ms; back off on 429 |
| Process tap of a child process fails or needs a different permission | Low | Spotifast does this today on macOS 14.2+; fallback is a decorative visualizer driven by play state |

**Open questions for Claude Code's planning pass**

- [x] Does `play {uri}` work for Spotify-owned editorial playlists you can find in search? *Moot: search returns them as `null`, so they can't be found. Untested with a pasted link.*
- [x] Can Soloist pick an output device, or does it always use the system default? *System default, or any Core Audio device via `--audio-device <UID>` (Soloist 2.0; REFERENCE.md §1).*
- [x] Exact Soloist CLI flags for data directory, cache and bitrate on macOS. *`--data-dir`, `--cache-dir`, `--cache-size`; there is no bitrate flag (REFERENCE.md §1).*

## Building

The build is done by a coding agent in Xcode. `CLAUDE.md` at the repo root holds its rules and project facts, and `docs/REFERENCE.md` holds the verified API details. Start with Phase 0.

## Sources

- [Spotify Soloist documentation](https://developer.spotify.com/documentation/soloist), [features](https://developer.spotify.com/documentation/soloist/features), [WebSocket API](https://developer.spotify.com/documentation/soloist/reference/websocket-api), [basic integration](https://developer.spotify.com/documentation/soloist/howtos/basic-integration), [introduction post](https://developer.spotify.com/blog/2026-08-13-introducing-spotify-soloist), [GitHub](https://github.com/spotify/soloist)
- [Web API February 2026 migration guide](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide), [July 2026 quota update](https://developer.spotify.com/blog/2026-07-23-web-api-quota-updates), [December 2026 developer updates](https://developer.spotify.com/blog/2026-12-08-updates-to-spotify-for-developers)
- [TechCrunch on the Developer Mode changes](https://techcrunch.com/2026/02/06/spotify-changes-developer-mode-api-to-require-premium-accounts-limits-test-users/)
- librespot audio keys: [librespot PR 1844](https://github.com/librespot-org/librespot/pull/1844), [SpotOn troubleshooting](https://github.com/stiefenm/spoton/blob/main/TROUBLESHOOTING.md), [cliamp issue 694](https://github.com/bjarneo/cliamp/issues/694)
- [Spotifast: how it connects](https://spotifast.rocks/how-it-connects/), [what Spotify allows](https://spotifast.rocks/what-spotify-allows/)
- [Spotifly README](https://github.com/ralph/Spotifly), [Spotifly DEVELOPMENT.md](https://raw.githubusercontent.com/ralph/Spotifly/main/DEVELOPMENT.md)

* Visualizers: [projectM](https://github.com/projectM-visualizer/projectm), [M0Rf30 MilkDrop presets (MIT)](https://github.com/M0Rf30/projectm-presets), [Shadertoy audio texture details](https://gist.github.com/soulthreads/2efe50da4be1fb5f7ab60ff14ca434b8)
