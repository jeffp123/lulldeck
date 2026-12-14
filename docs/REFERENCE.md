# LullDeck technical reference

Facts gathered from official docs and working open-source clients in December 2026. Anything marked **unverified** must be checked before relying on it; update this file when you learn more.

## 1. Spotify Soloist (playback)

Official docs: https://developer.spotify.com/documentation/soloist (features, WebSocket API reference, basic integration how-to). GitHub: https://github.com/spotify/soloist

- Official headless Spotify Connect player. macOS support: Apple Silicon, macOS 13+. Premium needed on the account that creates the API key.
- Each user generates a **Soloist API key** in the Spotify for Developers dashboard and downloads the build themselves. **Do not redistribute binaries.** Builds **expire after 90 days**; LullDeck should show the build's age and link to the official download page as it nears expiry.
- Launch (from the basic integration how-to):

  ```
  soloist --device-name "LullDeck" --api-key "$SOLOIST_API_KEY" --ws 127.0.0.1:0
  ```

  `--ws ADDR:PORT` enables the local WebSocket API. Port `0` lets the OS pick; Soloist then writes `ws.addr` and `ws.port` to its **data directory** (location on macOS **unverified**; alternatively pick a free port yourself and pass it). The socket has **no authentication**: bind to 127.0.0.1 only. `soloist ctl status|now|queue|play|pause` and `soloist ctl -w 127.0.0.1:PORT now --json` are handy for debugging.
- One-time pairing: other clients say the device may need to be picked once from another Spotify app before it's usable (**unverified**; try the `activate` command and Web API "Transfer Playback" first).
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

- `auth_state`: `logged_in`, `is_active`, `device_name` (sent on connect).
- `playback_state`: `status` (`idle` / `playing` / `paused` / `buffering`), `item`, `context`, `position` {`position_ms`, `timestamp_ms`, `speed`}, `volume`, `is_active`, `options` {`shuffle`, `repeat` (`off`/`context`/`track`), `playback_speed`, `modes`}, `available_actions`.
- `track_changed` {`item`}, `playback_changed` {`status`}, `volume_changed` {`volume`}, `device_changed` {`is_active`, `device_name`}, `context_changed` {`context`}, `options_changed` {`options`}.
- `position_sync` {`position`}: interpolate locally; `speed` 0 means not advancing.
- `queue_changed` {`previous`, `upcoming`}: entries have `uid`, `source` (`context` / `queue` / `autoplay`), `item`. Broadcasts are capped at 10 entries; `get_queue` can return up to about 80 upcoming tracks.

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

Setting "Stop when an album or playlist ends" (on by default): keep the latest `upcoming` list; when `track_changed` delivers an item whose matching queue entry has `source == "autoplay"`, send `pause`. Also check whether Soloist offers a flag or account setting to disable Autoplay (**unverified**) and prefer that if it exists.

## 2. Spotify Web API (catalog, library, playlists)

Docs: https://developer.spotify.com/documentation/web-api. Migration guide for the February 2026 changes: https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide

- **Personal tier** (formerly Development Mode): the app owner needs Premium; at most 5 users per app; quota is counted per developer account.
- **Auth:** Authorization Code with PKCE, no client secret. Redirect URI: loopback, `http://127.0.0.1:<port>/callback` (Spotify no longer accepts `localhost`). LullDeck uses port 43821 and a tiny local HTTP listener (Network.framework `NWListener`). Token endpoint `POST https://accounts.spotify.com/api/token` (form-encoded); refresh with `grant_type=refresh_token` and `client_id`.
- **Scopes:** `user-read-private user-library-read user-library-modify playlist-read-private playlist-read-collaborative playlist-modify-private playlist-modify-public user-follow-read user-read-playback-state user-modify-playback-state user-read-currently-playing`.
- Handle HTTP 429 with `Retry-After`; on 401 refresh once and retry.

Endpoints LullDeck uses (all still available to Personal-tier apps):

| Need | Endpoint | Notes |
| --- | --- | --- |
| Profile | `GET /me` | `country`, `email`, `product` fields were removed |
| Search | `GET /search?q=&type=track,album,artist,playlist&limit=&offset=` | **max `limit` is 10** (default 5): page with `offset` |
| Album | `GET /albums/{id}`, `GET /albums/{id}/tracks` | album `label`, `popularity`, `available_markets` removed |
| Artist | `GET /artists/{id}`, `GET /artists/{id}/albums` | no top tracks, no related artists; `album_group` removed, group by `album_type` |
| Your playlists | `GET /me/playlists`, `POST /me/playlists` | `POST /users/{id}/playlists` was removed |
| Playlist | `GET /playlists/{id}`, `PUT /playlists/{id}` (details) | only **your own** playlists include tracks; others return metadata only |
| Playlist tracks | `GET/POST/PUT/DELETE /playlists/{id}/items` | replaces `/tracks`; response field renames: `tracks` to `items`, `tracks.track` to `items.item` |
| Liked songs | `GET /me/tracks` | |
| Saved albums | `GET /me/albums` | |
| Followed artists | `GET /me/following?type=artist` | cursor paging |
| Save / remove / check | `PUT /me/library`, `DELETE /me/library`, `GET /me/library/contains` | replace the per-type endpoints; exact parameter shape (`uris` query vs body) **unverified** |
| Devices | `GET /me/player/devices` | find Soloist by device name |
| Start playback | `PUT /me/player/play?device_id=` | body `context_uri`, `uris`, `offset` {`uri`} |
| Queue, state | `GET /me/player/queue`, `GET /me/player` | |

Removed or closed (do not use): recommendations, related artists, audio features and analysis, new releases, browse categories, featured and category playlists, artist top tracks, all "get several" batch endpoints, `GET /users/{id}/playlists`, `GET /users/{id}`.

Playlist search results may contain `null` entries; decode lossily. Request bodies for removing playlist items (`items` vs legacy `tracks` array) are **unverified**: check the reference page.

Liked Songs can be played as a context: `spotify:user:<user_id>:collection` with an `offset` URI.

## 3. Core Audio process tap (visualizer input)

macOS 14.2+ API. Reference implementation to study: AudioCap by insidegui (https://github.com/insidegui/AudioCap).

1. Translate Soloist's PID to an audio process object: `AudioObjectGetPropertyData` on `kAudioObjectSystemObject` with selector `kAudioHardwarePropertyTranslatePIDToProcessObject` and the PID as qualifier. It returns `kAudioObjectUnknown` until the process has opened audio, so retry every couple of seconds.
2. `CATapDescription(stereoMixdownOfProcesses: [processObject])`, set `uuid`, `muteBehavior = .unmuted`, `isPrivate = true`; `AudioHardwareCreateProcessTap`.
3. Create a private aggregate device whose main sub-device is the default system output (`kAudioHardwarePropertyDefaultSystemOutputDevice` → `kAudioDevicePropertyDeviceUID`) and whose tap list holds the tap's UUID (`kAudioAggregateDeviceTapListKey`, `kAudioSubTapUIDKey`, `kAudioAggregateDeviceTapAutoStartKey: true`, `kAudioAggregateDeviceIsPrivateKey: true`). `AudioHardwareCreateAggregateDevice`.
4. Read the tap format (`kAudioTapPropertyFormat`), add an IO proc with `AudioDeviceCreateIOProcIDWithBlock`, `AudioDeviceStart`. The block copies float samples into a lock-free ring buffer.
5. Tear down in reverse order. Needs `NSAudioCaptureUsageDescription`.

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
- Built-ins in `Resources/Visualizers/Shadertoy`: Phosphor Bars, Scope, Twin VU, Lava Lull. All compile against the header above (checked with glslangValidator).

## 5. MilkDrop presets (projectM)

- libprojectM 4.1+ (https://github.com/projectM-visualizer/projectm), LGPL-2.1, dynamically linked. C API in `<projectM-4/projectM.h>`; pkg-config name likely `projectM-4` (**unverified**). Check whether Homebrew packages it; otherwise build from source with CMake.
- Core calls (names **unverified** against the installed header): `projectm_create()` (needs a current OpenGL context), `projectm_set_window_size`, `projectm_load_preset_file(handle, path, smooth)`, `projectm_pcm_add_float(handle, samples, frames, PROJECTM_STEREO)`, `projectm_opengl_render_frame`, `projectm_set_texture_search_paths`, `projectm_destroy`.
- Feed it the same stereo PCM from the ring buffer, only frames not yet sent.
- Presets: `.milk` files in `Resources/Visualizers/MilkDrop` (bundled, MIT, by M0Rf30) and `~/Library/Application Support/LullDeck/Visualizers/MilkDrop` (user). Big packs like "Cream of the Crop" (about 10,000 presets) are user downloads, never bundled. `.milk2` (MilkDrop 3) isn't supported by projectM.
- MilkDrop should be optional at build time so the app builds without projectM installed.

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
