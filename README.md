# Melodyx

An Android music player inspired by [ytm-rs](https://github.com/grapedjuice/ytm-rs). Browse and search the public YouTube Music catalog, play audio, and control playback from the lock screen. Now Playing offers shuffle, repeat, and panels for Up Next, synced lyrics, and related songs. The queue can be reordered within a session. Saved songs and recent listening history are stored locally.

Explore can find songs, artists, albums, and community playlists. Artist and collection pages can play tracks in order, add them to the queue, and start radio. Toggle Autoplay in Up Next or Queue to continue with YouTube Music radio when the queue ends. Repeat takes precedence over autoplay. Automatic playback can try up to three more queued songs after an unavailable stream.

Home shows available YouTube Music shelves. Mixed for you can also seed a mix from a recent or saved song. Albums for you uses local listening and album recommendations. Forgotten favorites and From your library use local saves and history. If the provider omits its trending community shelf, Melodyx looks up public community playlists for artists on YouTube Music’s Trending shelf.

Listen together supports host-led rooms and song requests using the [ytm-rs Jam protocol](https://github.com/grapedjuice/ytm-rs/tree/main/server#protocol-v1). When you start or join a room, the ytm-rs community relay receives your display name, queue, and playback state. Each listener streams their own audio. To use a self-hosted relay, build with `--dart-define=MELODYX_JAM_RELAY=wss://your-relay.example`.

Flutter renders the interface. YouTube Music search and stream resolution run in Dart. Playback uses Android's native Media3 backend through just_audio, with an Android media session from audio_service. The app reads audio in bounded chunks and can use the artist's matching official video as an audio source when the catalog upload only serves a preview. Search and playback use unofficial YouTube interfaces, whose availability varies by track, region, and upstream changes.

## Build

Install Flutter and the Android SDK, then run:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

The release APK uses the Android debug signing key for local installs. Use your own release key for distribution.

Opening Lyrics looks up the current song title, artist, and available duration through [LRCLIB](https://lrclib.net/).

## Android parity

The [ytm-rs feature list](https://github.com/grapedjuice/ytm-rs#features) is the baseline for the 90% parity goal. Compare desktop features that have an Android equivalent and verify each one in the app before counting it.

| Area | Available in Melodyx | Remaining parity work |
| --- | --- | --- |
| Browse and library | Song, artist, album and community playlist search, artist and collection pages, Home recommendations, local saves and history | Google account, account-based shelves, synced library and playlists, full charts |
| Player and queue | Audio, seek, radio, autoplay, shuffle, repeat, queue reordering, mini-player, Android media controls | Crossfade, normalization, equalizer, playback speed and pitch |
| Lyrics | Line sync and tap-to-seek | Word sync, translations, romanization, timing offsets |
| Video and devices | Local Android audio output | Music videos, casting, offline downloads, uploads |
| Social and extras | Listen Together rooms, host-driven playback, guest song requests | Guest transport controls, reconnect and advanced Jam controls, playlist import, scrobbling, themes, updates |

## Check the budgets

Install the ARM64 APK from the build above on an Android phone. In Android Settings, open Melodyx's storage page after a fresh install and record **App size**. Check **Total** again after playback to include app data and cache. The storage target is under **50 MB**.

Connect the phone with USB debugging enabled, start a track, and run the PowerShell sampler from the repo root. It reports the peak **total PSS** and fails if a sample reaches 150 MB.

```powershell
./scripts/Measure-AndroidPlayback.ps1 -Samples 30 -IntervalSeconds 2
```

Run it with the player visible while scrolling through results and changing tracks, then repeat with the screen locked. Use `-Serial <device-serial>` when more than one ADB device is connected.

On an Infinix X6531B running Android 14, the v0.1.0 release used 21.11 MB after a fresh install and peaked at 192.38 MB total PSS during foreground playback. A subsequent ARM64 build using Skia, a software-composited Android activity window, and artwork confined to Now Playing peaked at 148.62 MB across 15 foreground samples while scrolling and 81.44 MB across 10 screen-off samples. Android reported 21.12 MB for the app and 21.40 MB total after playback. These measurements cover one phone and two tested songs.

## License

Melodyx is licensed under [GPL-3.0-only](LICENSE).
