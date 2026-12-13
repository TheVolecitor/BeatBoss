<div align="center">

<img src="assets/beatboss_readme.png" alt="BeatBoss" width="360" />

### A fast, cross-platform modular music player


<p>
  <a href="https://github.com/TheVolecitor/BeatBoss/releases"><img src="https://img.shields.io/github/v/release/TheVolecitor/BeatBoss?style=for-the-badge&color=1DB954&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/TheVolecitor/BeatBoss/stargazers"><img src="https://img.shields.io/github/stars/TheVolecitor/BeatBoss?style=for-the-badge&color=2b2d30&label=Stars" alt="GitHub Stars" /></a>
  <a href="#license"><img src="https://img.shields.io/badge/License-CC%20BY--NC%204.0-2b2d30?style=for-the-badge" alt="License: CC BY-NC 4.0" /></a>
</p>
<p>
  <img src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white" alt="Dart" />
</p>
<p>
  <img src="https://img.shields.io/badge/Windows-0078D6?style=flat-square&logo=windows&logoColor=white" alt="Windows" />
  <img src="https://img.shields.io/badge/Android-3DDC84?style=flat-square&logo=android&logoColor=black" alt="Android" />
  <img src="https://img.shields.io/badge/Linux-FCC624?style=flat-square&logo=linux&logoColor=black" alt="Linux" />
  <img src="https://img.shields.io/badge/macOS-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS" />
  <img src="https://img.shields.io/badge/iOS-000000?style=flat-square&logo=apple&logoColor=white" alt="iOS" />
</p>


[Features](#features) · [Getting Started](#getting-started) · [Building](#building-from-source) · [Addons](ADDONS.md)

</div>

---

## Showcase

<div align="center">

### UI Themes & Phase Transition
<video src=".github/assets/theme-demo.mp4" controls width="100%"></video>
<sub><a href=".github/assets/theme-demo.mp4">Watch / Download Theme Showcase (.mp4)</a></sub>

<br /><br />

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <h4>Mobile Player (Classic)</h4>
      <img src=".github/assets/mobile-player-classic.png" alt="BeatBoss Mobile Player - Classic Theme" width="240" />
    </td>
    <td width="33%" align="center" valign="top">
      <h4>Home Screen (Liquid Glass)</h4>
      <img src=".github/assets/home-liquid-glass.png" alt="BeatBoss Home Screen - Liquid Glass Theme" width="240" />
    </td>
    <td width="33%" align="center" valign="top">
      <h4>Liquid Glass and Monolith Video</h4>
      <video src=".github/assets/liquid-glass-player.mp4" controls width="240"></video>
      <br />
      <sub><a href=".github/assets/liquid-glass-player.mp4">Watch / Download Liquid Glass Video (.mp4)</a></sub>
    </td>
  </tr>
</table>

<br />

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <h4>Lyrics Card Video Export</h4>
      <video src=".github/assets/lyrics-card-demo.mp4" controls width="300"></video>
      <br />
      <sub><a href=".github/assets/lyrics-card-demo.mp4">Watch / Download Lyrics Card (.mp4)</a></sub>
    </td>
    <td width="50%" align="center" valign="top">
      <h4>Lyrics Card (Nullbeat Monolith)</h4>
      <video src=".github/assets/lyrics-card-monolith.mp4" controls width="300"></video>
      <br />
      <sub><a href=".github/assets/lyrics-card-monolith.mp4">Watch / Download Monolith Lyrics Card (.mp4)</a></sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="33%" align="center" valign="top">
      <h4>Mobile Player (Classic Theme)</h4>
      <img src=".github/assets/mobile-player-classic.png" alt="BeatBoss Mobile Player - Classic Theme" width="240" />
    </td>
    <td width="33%" align="center" valign="top">
      <h4>Home Screen (Liquid Glass)</h4>
      <img src=".github/assets/home-liquid-glass.png" alt="BeatBoss Home Screen - Liquid Glass Theme" width="240" />
    </td>
    <td width="33%" align="center" valign="top">
      <h4>Liquid Glass Video</h4>
      <video src=".github/assets/liquid-glass-player.mp4" controls width="240"></video>
      <br />
      <sub><a href=".github/assets/liquid-glass-player.mp4">Watch / Download Liquid Glass Video (.mp4)</a></sub>
    </td>
  </tr>
</table>

<br />

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <h4>Lyrics Card Video Export</h4>
      <video src=".github/assets/lyrics-card-demo.mp4" controls width="300"></video>
      <br />
      <sub><a href=".github/assets/lyrics-card-demo.mp4">Watch / Download Lyrics Card (.mp4)</a></sub>
    </td>
    <td width="50%" align="center" valign="top">
      <h4>Lyrics Card (Nullbeat Monolith)</h4>
      <video src=".github/assets/lyrics-card-monolith.mp4" controls width="300"></video>
      <br />
      <sub><a href=".github/assets/lyrics-card-monolith.mp4">Watch / Download Monolith Lyrics Card (.mp4)</a></sub>
    </td>
  </tr>
</table>

</div>

> **Music & Media Credit:** All songs, audio recordings, and album artwork featured in the showcase videos and screenshots belong to their respective artists, labels, and copyright owners. Used strictly for non-commercial software demonstration; no copyright infringement is intended.

---

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Audio Engine & Playback</h3>
      <ul>
        <li>Powered by <a href="https://github.com/ales-drnz/mpv_audio_kit"><code>mpv_audio_kit</code></a> (libmpv + FFmpeg DSP)</li>
        <li>Bit-perfect output mode and audio driver selection</li>
        <li>10-band equalizer with presets and custom bands</li>
        <li>Crossfade, gapless prefetch, and local stream caching</li>
        <li>Offline downloads with embedded metadata</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>Discovery & Recommendations</h3>
      <ul>
        <li>Multiple recommendation sources: Last.fm, ListenBrainz, ReccoBeats, YouTube Music, Deezer, and Apple Music</li>
        <li>Song radio, artist radio, and smart autoplay</li>
        <li>ISRC-first or Title + Artist track resolving</li>
        <li>Podcast playback with custom skip intervals</li>
        <li>Word-synced and line-synced lyrics</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Android & Desktop Extras</h3>
      <ul>
        <li>Android Auto media source (Queue, Favourites, Playlists, Downloads)</li>
        <li>4 Android home screen widgets (4x1, 2x2, 4x2, 4x3)</li>
        <li>Windows SMTC, macOS Now Playing, Linux MPRIS, and Discord RPC</li>
        <li>Dynamic album art colors, animated covers, and custom seekbar styles</li>
        <li>Compact track lists, custom fonts, and adaptive desktop/mobile layouts</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>Library & Addons</h3>
      <ul>
        <li>Import playlists from Spotify, Apple Music, Tidal, YouTube, or CSV</li>
        <li>On-demand track resolving on playback</li>
        <li>Drag-and-drop queue reordering and listening history</li>
        <li>Extensible addon system for search, streams, lyrics, and cloud sync</li>
        <li>Full guide in <a href="ADDONS.md">ADDONS.md</a></li>
      </ul>
    </td>
  </tr>
</table>

BeatBoss supports any manifest-based addon from [Eclipse](https://eclipsemusic.app/), BitChord, etc.

---

## Getting Started

### Prerequisites

- **Flutter SDK** (3.38+ stable) and **Git**
- **Windows:** Visual Studio 2022 with the Desktop development with C++ workload
- **Android:** Android Studio with Android SDK Command-line Tools
- **Linux:** `libmpv-dev` and standard GTK/Clang build dependencies
- **macOS / iOS:** Xcode and CocoaPods

### Run Locally

```bash
git clone https://github.com/TheVolecitor/BeatBoss.git
cd BeatBoss
flutter pub get
```

Pick your target platform:

```bash
flutter run -d windows
flutter run -d android
flutter run -d linux
```

---

## Building from Source

| Platform | Command | Output Location |
| :--- | :--- | :--- |
| **Windows (.exe)** | `flutter build windows --release` | `build/windows/x64/runner/Release/` |
| **Android (.apk)** | `flutter build apk --release` | `build/app/outputs/flutter-apk/` |
| **Linux (AppImage)** | `./build_appimage.sh` | `BeatBoss-x86_64.AppImage` (bundles `libmpv`) |
| **macOS** | `flutter build macos --release` | `build/macos/Build/Products/Release/` |
| **iOS (Unsigned IPA)** | See [ios-build.yml](.github/workflows/ios-build.yml) | GitHub Actions artifact |

---

## Addon Development

BeatBoss uses a lightweight HTTP addon system so you can plug in your own search backends, stream resolvers, lyrics providers, or library sync servers without touching the app code.

Read [ADDONS.md](ADDONS.md) for the full manifest and endpoint reference.

---

## Configuration & Privacy

- BeatBoss is open source and ships with no private API keys baked in.
- Public metadata and recommendations (YouTube Music, ReccoBeats, Deezer, MusicBrainz) work out of the box with no account needed.
- Scrobbling accounts (Last.fm, ListenBrainz) are optional and can be connected in Settings.

---

## License

Licensed under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). You are free to use, edit, and share the code for non-commercial purposes as long as proper credit is given.

## Disclaimer

BeatBoss is a client-side audio player that plays local files or streams audio from user-configured addons. All media and trademarks belong to their respective owners.
