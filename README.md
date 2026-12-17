# YTM Flutter

An Android music player inspired by [ytm-rs](https://github.com/grapedjuice/ytm-rs). Search the public YouTube Music catalog, play audio, add tracks to the queue, and control playback from the lock screen. The queue is kept for the current app session.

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

## Check the budgets

Install the [ARM64 test APK](https://github.com/amabee/ytm-flutter/releases/tag/v0.1.0) on an Android phone. In Android Settings, open YTM Flutter's storage page after a fresh install and record **App size**. Check **Total** again after playback to include app data and cache. The storage target is under **50 MB**.

Connect the phone with USB debugging enabled, start a track, and run the PowerShell sampler from the repo root. It reports the peak **total PSS** and fails if a sample reaches 150 MB.

```powershell
./scripts/Measure-AndroidPlayback.ps1 -Samples 30 -IntervalSeconds 2
```

Run it with the player visible while scrolling through results and changing tracks, then repeat with the screen locked. Use `-Serial <device-serial>` when more than one ADB device is connected.

The initial x86-64 emulator smoke test reported 22.50 MB of app storage (22.84 MB total) and about 84 MB of total PSS while playing. Search, automatic advancement between two queued songs, and screen-off play and pause passed. The ARM64 APK is 19.3 MB. Installed size and playback memory on physical ARM64 phones still need measurement.

## License

YTM Flutter is licensed under [GPL-3.0-only](LICENSE).
