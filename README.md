# LullDeck

A quiet, native macOS player for your Spotify library. Search, albums, artists, your playlists, a queue, a mini player, and retro visualizers that move with the music. No home feed, no recommendations, no autoplay. Just the music you chose.

| Modern | Classic |
| --- | --- |
| ![Modern skin: search, sidebar and the Now Playing bar](docs/screenshots/modern.png) | ![Classic skin: player, playlist and visualizer panels](docs/screenshots/classic.png) |

Now Playing with the built-in visualizers:

| Lava Lull | Phosphor Bars |
| --- | --- |
| ![Now Playing with the Lava Lull visualizer](docs/screenshots/now-playing-lava-lull.png) | ![Now Playing with the Phosphor Bars visualizer](docs/screenshots/now-playing-phosphor-bars.png) |
| **Scope** | **Twin VU** |
| ![Now Playing with the Scope visualizer](docs/screenshots/now-playing-scope.png) | ![Now Playing with the Twin VU visualizer](docs/screenshots/now-playing-twin-vu.png) |

> **Status:** early development. The plan and designs are in `docs/`; the app is being built.

## What it does

- Search tracks, albums, artists and playlists.
- Browse albums and artist discographies; play anything.
- Make and edit your playlists; Liked Songs, saved albums, followed artists.
- Queue view, a floating mini player, media keys, Control Center and a menu bar control.
- Two skins: **Modern** (clean Mac window) and **Classic** (late-90s desktop player). Make your own as JSON.
- Visualizers: **Shadertoy-compatible** GLSL shaders and **MilkDrop** presets (via projectM), driven by the real audio. Drop files in a folder to add your own.

## Requirements

- An Apple Silicon Mac running macOS 15 or later.
- Spotify Premium.
- Your own (free) Spotify developer app and Soloist API key. LullDeck walks you through both on first launch. Each person uses their own, so nothing is shared.
- [Spotify Soloist](https://developer.spotify.com/documentation/soloist), Spotify's official headless player, downloaded from Spotify (LullDeck can't bundle it).

## Add your own visualizers

- **Shadertoy:** put a `.glsl` file with a `mainImage` function in `~/Library/Application Support/LullDeck/Visualizers/Shadertoy/`. Audio arrives the way Shadertoy provides it: a 512 x 2 texture on `iChannel0` (row 0 spectrum, row 1 waveform). Most audio-reactive shaders from shadertoy.com work unchanged; respect each shader's license.
- **MilkDrop:** put `.milk` presets in `~/Library/Application Support/LullDeck/Visualizers/MilkDrop/`.

Details: [docs/REFERENCE.md](docs/REFERENCE.md#4-shadertoy-compatibility-contract).

## Not affiliated with Spotify

LullDeck is an independent project, not affiliated with, endorsed or sponsored by Spotify. Music, artwork and metadata are provided by Spotify; playback runs through Spotify's own Soloist player. For personal, non-commercial use.

## License

LullDeck is free software under the [GPL-3.0](LICENSE). The bundled built-in shaders are MIT. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for bundled presets and libraries.
