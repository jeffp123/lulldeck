# LullDeck technical reference

Facts gathered from official docs and working open-source clients in December 2026. Anything marked **unverified** must be checked before relying on it; update this file when you learn more.

## 1. Spotify Soloist (playback)

Official docs: https://developer.spotify.com/documentation/soloist (features, WebSocket API reference, basic integration how-to). GitHub: https://github.com/spotify/soloist

- Official headless Spotify Connect player. macOS support: Apple Silicon, macOS 13+. Premium needed on the account that creates the API key.
- Each user generates a **Soloist API key** in the Spotify for Developers dashboard and downloads the build themselves. **Do not redistribute binaries.** Builds **expire after 90 days**; LullDeck should show the build's age and link to the official download page as it nears expiry.
- Launch. Store the key once, then start without `--api-key` (verified with Soloist 2.0.0.25):

  ```
  printf '%s\n' "$KEY" | soloist setup-api-key --data-dir "$DATA"   # key over stdin, never in argv
  soloist --device-name "LullDeck" --data-dir "$DATA" --ws 127.0.0.1:0
  ```

  `--ws ADDR:PORT` enables the local WebSocket API. Port `0` lets the OS pick; Soloist then writes `ws.addr` and `ws.port` to its **data directory**. The socket has **no authentication**: bind to 127.0.0.1 only. If the port can't bind, Soloist starts anyway without the socket and logs a warning, so treat a missing `ws.port` as an error. `soloist ctl status|now|queue|play|pause` and `soloist ctl -w 127.0.0.1:PORT now --json` are handy for debugging.
- **Daemon flags** (verified Dec 13, 2026 with `soloist --help` from **2.0.0.25**, build date 2026-12-14; the web Command line reference lagged behind this build): `-n/--device-name` (required), `-k/--api-key` (optional: *overrides* the stored key for one run), `-D/--data-dir`, `-C/--cache-dir`, `-z/--cache-size MB` (0 = unlimited, else ≥ 100), `-d/--audio-device <CoreAudio device UID>`, `-i/--initial-volume 0-100` (default 40), `-s/--single-track URI` (Premium), `-p/--pair`, `-w/--ws`, `-v/--verbose`, `-V/--version`, `-h/--help`. Subcommands: `setup-api-key [--data-dir]` (reads the key from stdin, saves it, exits; 1.4+) and `ctl`. There are **no** flags for bitrate or Autoplay.
- **`soloist ctl`** (2.0): `status` (no login needed), `now [--json]`, `queue [n]`, `trace` (streams every WS event; great for debugging), `play [uri]`, `pause`, `next`, `prev`, `seek <ms>`, `volume <0-100>`, `shuffle <on|off>`, `repeat <off|context|track>`, `add-to-queue <uri>`, `activate`, `deactivate`; options `-D/--data-dir`, `-w/--ws addr:port`.
- Soloist logs `client expires in N days` at startup (89 on a one-day-old build), a second source for the expiry countdown.
- **Version and expiry**: `soloist --version` prints e.g. `soloist 2.0.0.25 build 1797206471 (20261214) (g9ed23c064a) (macos/aarch64)`. The `(YYYYMMDD)` field is the build date; use it for the 90-day expiry countdown in Settings.
- **Directories on macOS**: data `~/Library/Application Support/soloist`, cache `~/Library/Caches/soloist` by default. LullDeck passes `--data-dir ~/Library/Application Support/LullDeck/Soloist` so its pairing is its own, **and** `--cache-dir ~/Library/Caches/LullDeck/Soloist` (verified: without it, Soloist still wrote into the shared `~/Library/Caches/soloist`). While running, the data dir may hold `soloist.pid`, `ws.addr`, `ws.port`. Verified formats: `ws.port` is just the port number (e.g. `65217`), `ws.addr` is just the host (`127.0.0.1`). `ws.port` appears within about 50 ms of launch. The stored API key is `credentials/api_key`; the paired session also lives in the data dir.
- **Output device**: plays to the system default output unless `--audio-device <CoreAudio device UID>` is given (2.0; the CHANGELOG notes it only *follows* default-output changes during playback on Windows, so whether macOS follows a change of default output mid-playback is **unverified**). The process tap's aggregate device should use the same device Soloist plays to.
- **Exit codes**: `10` = build expired (install a newer build), `1` = invalid build timestamp (among other failures).
- **API key storage**: `setup-api-key` writes `credentials/api_key` in the data dir. The file is not plaintext (the key string does not appear in it) but has mode 0644. Passing `--api-key` instead exposes the key in `ps` to every process of the same user, so LullDeck never uses `--api-key`: it keeps the key in the Keychain (source of truth, for the setup screen) and pipes it into `setup-api-key` when the user enters or changes it.
- **Pairing** (verified against the Authentication concept page): Soloist never opens a browser. Run it once with `--pair` and the same data dir, then pick the device in a Spotify app (phone or desktop) **on the same local network**; Soloist stores the session in the data dir and exits. Later launches restore it. **Verified in Phase 0:** after pairing once, no other app is needed: `activate` alone makes Soloist the active device (`device_changed {is_active: true}`), and Transfer Playback is not needed. Soloist does **not** start playing on launch; `activate` restores the last track and context, **paused**. Soloist appears in Web API `GET /me/player/devices` (type `Speaker`) only after `activate`, and that list still said `is_active: false` right afterwards, so trust Soloist's own events over the Web API for device state.
- Soloist runs Spotify's own engine, including **Autoplay** after a context ends. LullDeck must stop that (see Autoplay guard).

### WebSocket protocol

Every client message: `{"type": "command", "command": "<name>", ...fields}`. No request IDs; replies are matched by type.

| Command | Fields | Notes |
| --- | --- | --- |
| `get_auth_state` | none | works before login |
| `get_state` | none | replies with a `playback_state` event |
| `get_queue` | `limit` (number, optional; 0 or missing = all) | |
| `play` | `uri` (optional) | track, album, playlist or episode URI; no `uri` = resume |
| `pause` | none | |
| `skip_next`, `skip_prev` | none | `skip_prev` restarts the track if near its start |
| `seek` | `position_ms` (number) | |
| `set_volume` | `volume` (0 to 100) | |
| `set_shuffle` | `enabled` (bool) | |
| `set_repeat_context` | `enabled` (bool) | for repeat-one: context false, then track true |
| `set_repeat_track` | `enabled` (bool) | |
| `add_to_queue` | `uri` (track URI only) | |
| `activate`, `deactivate` | none | make Soloist the active Connect device |

Replies: `{"type":"command_result","command":"pause"}` means dispatched, not done; watch events. Errors: `{"type":"error","message":"..."}` to the sender only.

Events:

- `auth_state`: `logged_in`, `is_active`, `device_name` (sent on connect). **Verified gotcha:** the WebSocket opens before Soloist has restored its stored session, so the `auth_state` sent on connect says `logged_in: false`; a second one with `logged_in: true` follows about 200 ms later. Treat "not logged in" as final only after waiting several seconds.
- `playback_state`: `status` (`idle` / `playing` / `paused` / `buffering`), `item`, `context`, `position` {`position_ms`, `timestamp_ms`, `speed`}, `volume`, `is_active`, `options` {`shuffle`, `repeat` (`off`/`context`/`track`), `playback_speed`, `modes`}, `available_actions`.
- `track_changed` {`item`}, `playback_changed` {`status`}, `volume_changed` {`volume`}, `device_changed` {`is_active`, `device_name`}, `context_changed` {`context`}, `options_changed` {`options`}.
- `position_sync` {`position`}: interpolate locally; `speed` 0 means not advancing.
- `queue_changed` {`previous`, `upcoming`}: entries have `uid`, `source` (`context` / `queue` / `autoplay`), `item`. Broadcasts are capped at 10 entries; `get_queue` can return up to about 80 upcoming tracks.
- **Verified event flow** (Phase 0, Soloist 2.0.0.25): `play {album uri}` and each `skip_next` produce `command_result`, `track_changed`, `queue_changed`, `playback_state` with `status: buffering` and `position.speed: 0`, then `playback_changed {status: playing}` and a `playback_state` with `speed: 1`, about 100 ms later. `context.uri` is the album URI. Default volume is 40. Broadcast `queue_changed` carried `previous=10` (capped) while `get_queue` returned `previous=17`. Soloist logs harmless `E ... TimeMeasurement for list_player_playback_latency was already built` lines on fast skips; ignore them.

Metadata uses one envelope for every entity (no flat name/artist fields):

```
{ "uri": "spotify:track:...", "entity_type": "track",
  "decorations": {
    "identity": { "name": "Roygbiv" },
    "creators": [ { "uri": "spotify:artist:...", "entity_type": "artist", "decorations": { "identity": { "name": "Boards of Canada" } } } ],
    "parent": { "entity": { "uri": "spotify:album:...", "decorations": { "identity": { "name": "Music Has the Right to Children" } } } },
    "visual_identity": { "cover": [ { "url": "https://...", "size": "large" } ] },
    "playback": { "duration_ms": 151000, "content_ratings": [] }
  } }
```

Cover sizes: `small`, `default`, `large`, `xlarge`. Parse defensively; treat missing fields as optional.

### Autoplay guard

Setting "Stop when an album or playlist ends" (on by default): keep the latest `upcoming` list; when `track_changed` delivers an item whose matching queue entry has `source == "autoplay"`, send `pause`.

**Verified in Phase 0:** on an album's last track, `get_queue` returned **zero** upcoming entries. Autoplay tracks are *not* listed ahead of time, so the source check alone can't catch the first autoplay track. The guard must also pause when `track_changed` delivers an item that was **not** in the last `upcoming` list and the user didn't start it, or when `playback_state.context.uri` stops matching the context LullDeck started. **Verified end of album (repeat off, Soloist 2.0.0.25):** the last track plays out, then `playback_changed idle`, `context_changed` to an empty context, then Soloist reloads the same album at track 1 and **pauses** (`track_changed` to track 1, `playback_changed paused`, a fresh `queue_changed` with the album's tracks). No autoplay track played. So the guard must only act when the status is **`playing`**: a track outside the last `upcoming` list, or a context change, while paused is just this reset. The Autoplay toggle in the human's Spotify settings at test time is unknown; re-test with it on before relying on Soloist never autoplaying.

Soloist has **no** CLI flag to disable Autoplay (verified: not in the Command line reference), and the WebSocket reference only lists `autoplay` as a queue source value. Whether the account-level Autoplay setting in Spotify's apps carries over to Soloist is **unverified**; the guard is required either way.

## 2. Spotify Web API (catalog, library, playlists)

Docs: https://developer.spotify.com/documentation/web-api. Migration guide for the February 2026 changes: https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide

- **Personal tier** (formerly Development Mode): the app owner needs Premium; at most 5 users per app; quota is counted per developer account.
- **Auth** (authorize and token parameters verified against the PKCE tutorial, Dec 13, 2026: `client_id`, `response_type=code`, `redirect_uri`, `state`, `scope`, `code_challenge_method=S256`, `code_challenge` = base64url SHA-256 of the 43 to 128 character verifier, no padding; token body `grant_type`, `code`, `redirect_uri`, `client_id`, `code_verifier`): Authorization Code with PKCE, no client secret. Redirect URI: loopback, `http://127.0.0.1:<port>/callback` (Spotify no longer accepts `localhost`). LullDeck uses port 43821 and a tiny local HTTP listener (Network.framework `NWListener`). Token endpoint `POST https://accounts.spotify.com/api/token` (form-encoded); refresh with `grant_type=refresh_token` and `client_id`.
- **Scopes:** `user-read-private user-library-read user-library-modify playlist-read-private playlist-read-collaborative playlist-modify-private playlist-modify-public user-follow-read user-read-playback-state user-modify-playback-state user-read-currently-playing`.
- Handle HTTP 429 with `Retry-After`; on 401 refresh once and retry.
- **Refresh tokens expire 6 months after the user authorized** (verified Dec 13, 2026 against the [June 18, 2026 post](https://developer.spotify.com/blog/2026-06-18-refresh-token-expiration)). Refreshing does not extend that lifetime, and the issuance time is not exposed, so LullDeck stores its own `authorizedAt`. An expired refresh token makes the token endpoint return `400` with `{"error": "invalid_grant"}`: do **not** retry; discard the tokens and ask the user to sign in again (scopes carry over). Settings shows when sign-in expires and nudges two weeks ahead.
- **Disconnect** (Developer Policy §I.1.2): there must be an easy way to disconnect the Spotify account, and on disconnect LullDeck deletes the user's personal data within 5 days. LullDeck does it immediately: Keychain tokens, cached Web API data, and optionally Soloist's data dir (its stored session).

Endpoints LullDeck uses (all still available to Personal-tier apps):

| Need | Endpoint | Notes |
| --- | --- | --- |
| Profile | `GET /me` | `country`, `email`, `product` fields were removed |
| Search | `GET /search?q=&type=track,album,artist,playlist&limit=&offset=` | **max `limit` is 10** (default 5): page with `offset`. Verified: `limit=11` returns HTTP 400 "Invalid limit" |
| Album | `GET /albums/{id}`, `GET /albums/{id}/tracks` | album `label`, `popularity`, `available_markets` removed |
| Artist | `GET /artists/{id}`, `GET /artists/{id}/albums` | no top tracks, no related artists; `album_group` removed, group by `album_type`. **Verified Dec 14, 2026: artist albums accepts `limit` ≤ 10** (11+ returns 400 "Invalid limit"), although the migration guide doesn't mention it; `include_groups=album,single,compilation` still works |
| Your playlists | `GET /me/playlists`, `POST /me/playlists` | `POST /users/{id}/playlists` was removed |
| Playlist | `GET /playlists/{id}`, `PUT /playlists/{id}` (details) | only **your own** playlists include tracks; others return metadata only |
| Playlist tracks | `GET/POST/PUT/DELETE /playlists/{id}/items` | replaces `/tracks`; response field renames: `tracks` to `items`, `tracks.track` to `items.item` |
| Liked songs | `GET /me/tracks` | |
| Saved albums | `GET /me/albums` | |
| Followed artists | `GET /me/following?type=artist` | cursor paging |
| Save / remove / check | `PUT /me/library`, `DELETE /me/library`, `GET /me/library/contains` | replace the per-type endpoints. **Verified Dec 14, 2026:** `uris` is a comma-separated **query** parameter, at most 40 per call, no body; accepts track, album, artist (follow), playlist (follow; removing your own playlist deletes it), show and episode URIs. `contains` returns a JSON array of booleans in request order (checked live) |
| Devices | `GET /me/player/devices` | find Soloist by device name |
| Start playback | `PUT /me/player/play?device_id=` | body `context_uri`, `uris`, `offset` {`uri`} |
| Queue, state | `GET /me/player/queue`, `GET /me/player` | |

Removed or closed (do not use): recommendations, related artists, audio features and analysis, new releases, browse categories, featured and category playlists, artist top tracks, all "get several" batch endpoints, `GET /users/{id}/playlists`, `GET /users/{id}`.

**Page sizes verified Dec 14, 2026** (Debug builds log these with `defaults write com.jeffpeck.LullDeck LullDeckProbe -bool YES`): `limit=50` works for album tracks, `/me/playlists`, `/me/tracks`, `/me/albums` and `/me/following`; artist albums and search cap at 10.

**Starting a context at a track:** Soloist's `play` has no offset, so LullDeck calls `PUT /me/player/play?device_id=<Soloist's id>` with `context_uri` and `offset.uri`. Soloist is listed by `GET /me/player/devices` (name `LullDeck`, type `Speaker`, with an `id`) once it has been activated; the call falls back to playing the track alone if it fails.

Playlist search results may contain `null` entries; decode lossily (verified: 3 of 10 entries were `null` in a "boards of canada" search). **Verified in Phase 0, contradicting the migration guide:** a public playlist owned by another user returned full tracks. `GET /playlists/{id}` embedded `items` (`total` 170, first page of 100) and `GET /playlists/{id}/items` returned entries with keys `added_at, added_by, is_local, item, primary_color, video_thumbnail`, where `item` is a full track with `is_playable`. The new field names (`items`, `item`) are confirmed; there was no legacy `track` key. Spotify-owned editorial playlists come back as **`null`** in search (6 of 10 for "today's top hits", none owned by `spotify`), so users can't find them. Write the playlist screen to use Web API tracks when present and fall back to the header-only view if Spotify tightens this. Playlist edits (reference pages checked Dec 14, 2026): add `POST /playlists/{id}/items` body `{"uris": [...], "position": n}` (≤ 100, 201 with `snapshot_id`); remove `DELETE /playlists/{id}/items` body `{"items": [{"uri": ...}], "snapshot_id": ...}` (≤ 100; removes every occurrence; the field is `items`, not `tracks`); reorder `PUT /playlists/{id}/items` body `{"range_start", "insert_before", "range_length", "snapshot_id"}` (positions counted before the move, same as SwiftUI's `onMove`); create `POST /me/playlists` body `{"name", "description", "public"}` (201 with the playlist); details `PUT /playlists/{id}`. `GET /playlists/{id}/items` accepts `limit=100` (live).

Liked Songs can be played as a context: `spotify:user:<user_id>:collection` with an `offset` URI.

## 3. Core Audio process tap (visualizer input)

macOS 14.2+ API. Reference implementation to study: AudioCap by insidegui (https://github.com/insidegui/AudioCap).

1. Translate Soloist's PID to an audio process object: `AudioObjectGetPropertyData` on `kAudioObjectSystemObject` with selector `kAudioHardwarePropertyTranslatePIDToProcessObject` and the PID as qualifier. It returns `kAudioObjectUnknown` until the process has opened audio, so retry every couple of seconds.
2. `CATapDescription(stereoMixdownOfProcesses: [processObject])`, set `uuid`, `muteBehavior = .unmuted`, `isPrivate = true`; `AudioHardwareCreateProcessTap`.
3. Create a private aggregate device whose main sub-device is the default system output (`kAudioHardwarePropertyDefaultSystemOutputDevice` → `kAudioDevicePropertyDeviceUID`) and whose tap list holds the tap's UUID (`kAudioAggregateDeviceTapListKey`, `kAudioSubTapUIDKey`, `kAudioAggregateDeviceTapAutoStartKey: true`, `kAudioAggregateDeviceIsPrivateKey: true`). `AudioHardwareCreateAggregateDevice`.
4. Read the tap format (`kAudioTapPropertyFormat`), add an IO proc with `AudioDeviceCreateIOProcIDWithBlock`, `AudioDeviceStart`. The block copies float samples into a lock-free ring buffer.
5. Tear down in reverse order. Needs `NSAudioCaptureUsageDescription`.

**Verified Dec 13, 2026 (macOS 27.2, Phase 0 spike `tap-tone`):** these steps work as written against a child process (`afplay`). The PID resolved to a process object within about 0.5 s of playback starting. Tap format: 48 kHz, 2 ch, 32-bit float, **interleaved** (one buffer). A test tone with 0.5 / 0.25 amplitude read -9.0 / -15.1 dBFS RMS, exactly the expected values, so the tap delivers the process's own signal in true stereo before system volume. About 48,000 frames/s arrived with no gaps. After the process stops, the aggregate device keeps delivering silent frames.

TCC charges audio capture to the *responsible* process. A CLI run from Terminal or Xcode inherits that parent's permission and doesn't prompt, so the real LullDeck.app permission prompt still has to be checked in Phase 4. Denied permission shows up as frames that are all zero, not as an error: detect that and show a hint.

**Verified on Soloist itself (Phase 0 `all`):** Soloist's PID resolved to a process object as soon as it began playing. The tap delivered 48 kHz stereo float with no gaps, and the music measured about -50 dBFS RMS (peaks of the RMS around -49) at Soloist volume 40, on a quiet album opening. Whether Soloist's volume scales the tapped signal is **unverified** (check in Phase 4 by changing volume while tapping). Either way the analyzer needs automatic gain so quiet music still moves the visualizers.

Settings option: "Visualize all system audio" uses `CATapDescription(stereoGlobalTapButExcludeProcesses:)` instead, for when Soloist was started outside LullDeck.

## 4. Shadertoy compatibility contract

Goal: an audio-reactive shader copied from shadertoy.com runs unchanged.

- File: `name.glsl` defining `void mainImage(out vec4 fragColor, in vec2 fragCoord)`. Optional sidecar `name.json` (below). Files ending `.bufferA.glsl` or `.common.glsl` are passes, not visualizers.
- Compile as GLSL 4.10 core by prepending a header, then `#line 1`, then the user's code, then a `main()` that calls `mainImage(color, gl_FragCoord.xy)` and writes the result (alpha forced to 1 for the image pass, kept for buffers). Header defines `#define texture2D texture` and `#define iGlobalTime iTime`. Strip or ignore `precision` statements if they cause trouble.
- Uniforms: `vec3 iResolution` (pixels, z = 1), `float iTime`, `float iTimeDelta`, `int iFrame`, `vec4 iMouse` (zeros is fine for v1), `vec4 iDate` (year, month, day, seconds since midnight), `float iSampleRate`, `vec3 iChannelResolution[4]`, `float iChannelTime[4]`, `sampler2D iChannel0..3`.
- LullDeck extras (declared in the header; Shadertoy shaders simply don't use them): `float iBass, iMid, iTreble` (0 to 1), `float iLevelL, iLevelR` (VU levels with about 300 ms ballistics, 0 to 1 where 0.93 is about 0 dBFS), `float iBeat` (1 on a beat, decays).
- **Audio texture** (what Shadertoy feeds a "music" channel): 512 x 2, one 8-bit red channel (`GL_R8`), linear filtering, clamp to edge.
  - Row 0 (sample at `y = 0.25`): spectrum. Mimic the Web Audio `AnalyserNode` defaults Shadertoy uses: 2048-sample frames, Blackman window, magnitude = |X[k]| / N, smoothing `s = 0.8 * s + 0.2 * mag`, dB = 20·log10(s), byte = clamp((dB + 100) / 70) × 255. Only the first 512 of the 1024 bins are uploaded.
  - Row 1 (sample at `y = 0.75`): the last 512 mono samples, byte = clamp(sample × 128 + 128).
- Passes in v1: Image plus an optional Buffer A rendered into a ping-pong pair of RGBA16F textures the size of the view (a pass reading itself sees the previous frame). Full multipass (Buffers B to D, Common) comes later.
- Sidecar JSON:

  ```json
  {
    "title": "Phosphor Bars",
    "author": "LullDeck",
    "license": "MIT",
    "bufferA": { "file": "phosphor-bars.bufferA.glsl", "channels": ["audio", "bufferA"] },
    "image": { "channels": ["bufferA"] }
  }
  ```

  `channels` lists iChannel0 to iChannel3 in order: `"audio"`, `"bufferA"`, or `"none"`. Defaults: image `["audio"]`; Buffer A `["audio", "bufferA"]`.
- Hot reload: watch the file, its sidecar and pass files; recompile on change and show compile errors over the visualizer (line numbers line up thanks to `#line 1`).
- Built-ins in `LullDeck/LullDeck/Resources/Visualizers/Shadertoy`: Phosphor Bars, Scope, Twin VU, Lava Lull. All compile against the header above (checked with glslangValidator, and on macOS's OpenGL 4.1 core driver by the `ShaderCompileTests` unit test, Dec 14, 2026).

## 5. MilkDrop presets (projectM)

- libprojectM 4.1+ (https://github.com/projectM-visualizer/projectm), LGPL-2.1, dynamically linked. C API in `<projectM-4/projectM.h>`; pkg-config name likely `projectM-4` (**unverified**). Check whether Homebrew packages it; otherwise build from source with CMake.
- Core calls (names **unverified** against the installed header): `projectm_create()` (needs a current OpenGL context), `projectm_set_window_size`, `projectm_load_preset_file(handle, path, smooth)`, `projectm_pcm_add_float(handle, samples, frames, PROJECTM_STEREO)`, `projectm_opengl_render_frame`, `projectm_set_texture_search_paths`, `projectm_destroy`.
- Feed it the same stereo PCM from the ring buffer, only frames not yet sent.
- Presets: `.milk` files in `LullDeck/LullDeck/Resources/Visualizers/MilkDrop` (bundled, MIT, by M0Rf30) and `~/Library/Application Support/LullDeck/Visualizers/MilkDrop` (user). Big packs like "Cream of the Crop" (about 10,000 presets) are user downloads, never bundled. `.milk2` (MilkDrop 3) isn't supported by projectM.
- **Decided (Dec 13, 2026): load libprojectM at runtime with `dlopen`/`dlsym`**, never link it. The app builds and runs with no projectM installed; if the library isn't found, MilkDrop presets are simply hidden. Declare the handful of C function pointer types we need in Swift instead of importing the header. Search, in order: inside the app bundle's `Frameworks/`, then `/opt/homebrew/lib`, then `/usr/local/lib` (`libprojectM-4.dylib`). With Hardened Runtime on, loading a Homebrew dylib needs `com.apple.security.cs.disable-library-validation` (or embed and re-sign it); tell the human which.

## 6. Skins

JSON files in `~/Library/Application Support/LullDeck/Skins/`, plus two built-ins:

```json
{
  "name": "Modern", "style": "modern",
  "colors": { "background": "#141416", "panel": "#1B1B1E", "text": "#EDEDF0", "secondaryText": "#9A9AA3",
              "accent": "#F2A93B", "lcdBackground": "#0C0C0E", "lcdText": "#F2A93B" },
  "lcdFont": "Menlo", "visualizerOpacity": 0.28
}
```

Classic: `"style": "classic"`, background `#1F2B36`, panel `#2E2E44`, text `#E6E6F0`, secondaryText `#A9B6C2`, accent `#F2C94C`, lcdBackground `#000000`, lcdText `#5DFF9A`, visualizerOpacity 0.9, beveled chrome as in `docs/mockups/04-classic-skin.png`. Later: load real Winamp classic skins (`.wsz`, a ZIP of bitmaps).

## 7. Sources

- Soloist: https://developer.spotify.com/documentation/soloist, https://developer.spotify.com/documentation/soloist/reference/websocket-api, https://developer.spotify.com/documentation/soloist/howtos/basic-integration
- Web API changes: https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide, https://developer.spotify.com/blog/2026-12-08-updates-to-spotify-for-developers
- Developer Policy (branding, attribution): https://developer.spotify.com/policy/
- Shadertoy audio texture: https://gist.github.com/soulthreads/2efe50da4be1fb5f7ab60ff14ca434b8
- projectM: https://github.com/projectM-visualizer/projectm; MIT presets: https://github.com/M0Rf30/projectm-presets
- Working clients to learn from (do not copy GPL-incompatible code): Spotifast (https://github.com/crmne/spotifast, MIT), Spotifly (https://github.com/ralph/Spotifly, MIT)
