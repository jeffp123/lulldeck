# LullDeck

A quiet, native macOS player for your Spotify library. Search, albums, artists, your playlists, a queue, a mini player, and retro visualizers that move with the music. No home feed, no recommendations, no autoplay. Just the music you chose.

### [⬇ Download LullDeck 0.6.0 beta 3 for Apple Silicon Macs](https://github.com/jeffp123/lulldeck/releases/download/v0.6.0-beta.3/LullDeck-0.6.0-beta.3-arm64.zip)

Then follow [Getting started](#getting-started). [All releases and release notes](https://github.com/jeffp123/lulldeck/releases).

| Modern | Classic |
| --- | --- |
| ![Modern skin: search, sidebar and the Now Playing bar](docs/screenshots/modern.png) | ![Classic skin: player, playlist and visualizer panels](docs/screenshots/classic.png) |

Now Playing with the built-in visualizers:

| Lava Lull | Phosphor Bars |
| --- | --- |
| ![Now Playing with the Lava Lull visualizer](docs/screenshots/now-playing-lava-lull.png) | ![Now Playing with the Phosphor Bars visualizer](docs/screenshots/now-playing-phosphor-bars.png) |
| **Scope** | **Twin VU** |
| ![Now Playing with the Scope visualizer](docs/screenshots/now-playing-scope.png) | ![Now Playing with the Twin VU visualizer](docs/screenshots/now-playing-twin-vu.png) |

> **Status: beta.** Everything described here works today. Found a bug? [Open an issue](https://github.com/jeffp123/lulldeck/issues).

## What it does

- **Search** tracks, albums, artists and playlists, or paste a Spotify link.
- **Your library:** Liked Songs, saved albums, followed artists, and your playlists. Create, rename, reorder, and add or remove tracks.
- **Plays what you chose, then stops.** When an album or playlist ends, the music ends. No radio, no "you might also like".
- **Queue** view, a floating **mini player** (⌥⌘M), a **menu bar** control, media keys and Control Center's Now Playing.
- **Two skins:** **Modern**, a clean Mac window, and **Classic**, a late-90s desktop player with LED digits, a bar spectrum and a scrolling title. Make your own skins as JSON.
- **Visualizers** that react to the music: four built-in shaders, your own **Shadertoy**-style GLSL shaders and **MilkDrop** presets. Click a visualizer to switch to the next one.

## Requirements

- An **Apple Silicon** Mac (M1 or later) running **macOS 15** or later. Spotify's player only exists for Apple Silicon.
- **Spotify Premium.**
- About **10 minutes** for the one-time setup below.

## Getting started

LullDeck doesn't come with its own Spotify credentials, and it can't include Spotify's player. You set up three things once: a Spotify **developer app** (which gives you a *Client ID*), **Spotify Soloist** (Spotify's official player) and a **Soloist API key**. All three are free with Premium. The app's setup screen walks you through the same steps, so you can keep it open beside this page.

### 1. Install LullDeck

1. [Download the latest build](https://github.com/jeffp123/lulldeck/releases/download/v0.6.0-beta.3/LullDeck-0.6.0-beta.3-arm64.zip) and unzip it.
2. Drag **LullDeck.app** into **Applications**.
3. Builds from beta 3 on are signed with a Developer ID and notarized by Apple, so LullDeck opens normally. If macOS asks, click **Open**.

   **Only beta 2 and older** aren't notarized, so macOS blocks them the first time. Open **Terminal** and run:

   ```sh
   xattr -dr com.apple.quarantine /Applications/LullDeck.app
   ```

   Or right-click LullDeck.app, choose **Open**, then **Open** again. If macOS still refuses, go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

### 2. Create your Spotify developer app (Client ID)

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and log in with your Spotify account. Accept the developer terms if it asks.
2. Click **Create app** and fill in:
   - **App name:** anything, for example `LullDeck`.
   - **App description:** anything, for example `My music player`.
   - **Redirect URI:** exactly `http://127.0.0.1:43821/callback`, then click **Add**. It has to match character for character: `127.0.0.1`, not `localhost`.
   - If it asks which APIs or SDKs you'll use, tick **Web API**.
3. Agree to the terms and click **Save**.
4. On the app's page, copy the **Client ID**, a long string of letters and numbers. You don't need the client secret; LullDeck never uses it.

> **Sharing with friends:** an app on Spotify's Personal tier can have up to 5 users. Each friend can create their own app (simplest), or you can add a friend under your app's **User Management** (their name and the email of their Spotify account) and give them your Client ID. Either way, each person needs their **own** Soloist API key (step 4).

### 3. Download Spotify Soloist

1. Open Soloist's [Downloads and updates](https://developer.spotify.com/personal/documentation/soloist/reference/downloads-and-updates) page.
2. Download the **Apple Silicon Mac (arm64)** build, `soloist_release_osx_arm64.tar.gz`.
3. Double-click it to unpack it. You get a folder containing a program called **`soloist`**. Move the folder somewhere permanent, for example your home folder or Applications, not Downloads. LullDeck asks for its location.

Soloist builds **expire after 90 days**. LullDeck shows how long yours has left (Settings › Player). When it runs out, download a fresh build and choose it there.

### 4. Create your Soloist API key

1. In the developer dashboard, open [**Spotify Soloist API Key**](https://developer.spotify.com/dashboard/soloist).
2. Click to **generate** a key and copy it. The account that creates the key needs Premium.
3. Treat it like a password: don't share it or post it. LullDeck keeps it in your Mac's Keychain.

### 5. Run LullDeck's setup

Open LullDeck. Setup takes four short screens:

1. **Spotify app:** paste your **Client ID**.
2. **Sign in:** your browser opens Spotify's sign-in page. Click **Agree**, and you're sent back to LullDeck automatically. LullDeck never sees your password.
3. **Player:** click **Choose Soloist…**, select the `soloist` program from step 3, and paste your **Soloist API key**.
4. **Pairing**, needed only once:
   1. Click **Start Pairing**.
   2. On your phone (or another computer) **on the same Wi-Fi**, open Spotify and play anything.
   3. Tap the device/speaker icon and choose **LullDeck**.

   LullDeck notices and finishes by itself. You can then stop the music on your phone.

That's it. Search for something and double-click to play.

**First visualizer:** the first time a visualizer appears, macOS asks for permission to record **system audio**. Allow it. LullDeck listens only to the music it plays, only while a visualizer is on screen, and nothing is recorded or sent anywhere.

## Using LullDeck

| Shortcut | Action |
| --- | --- |
| Space | Play / pause (when you're not typing) |
| ⌘→ / ⌘← | Next / previous track |
| ⌘↑ / ⌘↓ | Volume up / down |
| ⌘F | Search |
| ⌘L | Now Playing and visualizer |
| ⌥⌘M | Mini player |
| ⌘] / ⌘[ | Next / previous visualizer |
| ⌘, | Settings |

- **Skins:** View menu › Skin, or Settings › Appearance. In **Classic**, LIBRARY switches the playlist panel between your queue, Liked Songs and your playlists, and FIND searches tracks.
- **Mini player:** floats above other windows. In Modern, double-click it to shrink it to a one-line strip.
- **Menu bar control:** turn it on or off in Settings › Player.
- **Open in Spotify:** every track, album, artist and playlist links back to Spotify.

## Troubleshooting

- **"LullDeck is damaged" or "can't be opened":** make sure you downloaded the latest release, which is notarized. If you're on beta 2 or older, run the `xattr` command from step 1 again.
- **macOS won't let Soloist run:** run `xattr -d com.apple.quarantine /path/to/soloist`, with the real path of the program you chose.
- **"Your Soloist build has expired":** download a new build (step 3) and choose it in Settings › Player.
- **"Soloist isn't paired":** go to Settings › Account, tick **Also forget the Soloist pairing**, click **Disconnect Spotify…**, then run setup again. Your phone must be on the same Wi-Fi network as the Mac.
- **Sign-in expired:** Spotify ends sign-ins after 6 months. Click **Sign In** in the banner at the top of the window.
- **Sign-in fails with "INVALID_CLIENT: Invalid redirect URI":** the Redirect URI in your developer app must be exactly `http://127.0.0.1:43821/callback`.
- **A friend can't sign in with your Client ID:** add their Spotify account's email under **User Management** in your developer app (5 users at most).
- **Visualizers don't move:** allow LullDeck in **System Settings › Privacy & Security › Screen & System Audio Recording** (the **System Audio Recording Only** list), then quit and reopen LullDeck.
- **Some playlists show no tracks:** Spotify doesn't share every playlist's tracks with apps like LullDeck. **Play** still works.
- **Something else:** Settings › Diagnostics shows Soloist's recent warnings and errors. Include them when you [open an issue](https://github.com/jeffp123/lulldeck/issues).

## Make it yours

### Skins

Settings › Appearance › **New from…** writes a copy of the current skin into `~/Library/Application Support/LullDeck/Skins/` and shows it in Finder. Edit the colors (`#RRGGBB`) in any text editor and switch back to LullDeck to see the change. Anything you leave out comes from the built-in skin of the same style (`modern` or `classic`).

### Visualizers

- **Shadertoy:** put a `.glsl` file with a `mainImage` function in `~/Library/Application Support/LullDeck/Visualizers/Shadertoy/`. Audio arrives the way Shadertoy provides it: a 512 × 2 texture on `iChannel0` (row 0 is the spectrum, row 1 the waveform). Most audio-reactive shaders from shadertoy.com work unchanged; respect each shader's license.
- **MilkDrop:** put `.milk` presets in `~/Library/Application Support/LullDeck/Visualizers/MilkDrop/`. MilkDrop needs [libprojectM](https://github.com/projectM-visualizer/projectm) **4**, which you currently have to build from source (Homebrew only has version 3). LullDeck hides MilkDrop when the library is missing.

Files reload as you edit them. Details: [docs/REFERENCE.md](docs/REFERENCE.md#4-shadertoy-compatibility-contract).

## Privacy

LullDeck talks only to Spotify and to the Soloist player on your Mac. Your sign-in and Soloist key stay in your Keychain, and your Client ID in LullDeck's preferences. There are no analytics. Settings › Account › **Disconnect Spotify…** removes your sign-in, Soloist key and cached data.

## Building from source

Open `LullDeck/LullDeck.xcodeproj` in Xcode and run the **LullDeck** scheme. No third-party packages are needed. `docs/PLAN.md` and `docs/REFERENCE.md` describe the design and the Spotify and Core Audio details.

## Not affiliated with Spotify

LullDeck is an independent project, not affiliated with, endorsed or sponsored by Spotify. Music, artwork and metadata are provided by Spotify; playback runs through Spotify's own Soloist player. For personal, non-commercial use.

## License

LullDeck is free software under the [GPL-3.0](LICENSE). The bundled built-in shaders are MIT. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for bundled presets and libraries.
