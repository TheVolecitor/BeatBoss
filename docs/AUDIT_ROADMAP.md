# BeatBoss Engineering, UI & Architecture Audit Roadmap

Consolidated from the **Claude**, **Neon**, and **GPT** audits.
Status legend: `[ ]` Pending · `[~]` In Progress · `[x]` Done · `[!]` Requires approval before major/breaking change

---

## 1. Fix First (High-Priority Bugs & Security)

- [x] **Auto-select first search-capable addon on startup** (`AddonService.initAddons`)
  - Problem: New users hit *"install an addon"* in Search even though YouTube Music is built in, because `_activeAddonId` can remain `null`.
- [x] **Cancel crossfade on `pause()`** (`AppAudioHandler.pause`)
  - Problem: Pausing during a crossfade pauses only the incoming player while the outgoing `_crossfadePlayer` keeps playing.
- [x] **Guard lyrics fetch against fast track skips** (`AudioPlayerService._fetchLyrics`)
  - Problem: Skipping quickly can show the previous song's lyrics when an older async fetch resolves late.
  - Fix: Capture expected `track.id` before each `await` and discard stale results if the active track changed.
- [x] **Reserve built-in addon IDs** (`AddonService` / `JsPluginService`)
  - Problem: A third-party plugin could claim the Subsonic or Jellyfin ID and read that server's credentials.
  - Fix: Reserve built-in IDs (`com.beatboss.ytmusic`, `com.beatboss.subsonic`, `com.beatboss.jellyfin`, etc.) and reject collisions during plugin/addon registration or installation.
- [x] **Move server passwords/tokens to `SafeSecretStore`** (`SettingsService`, `SubsonicAddonHandler`, `JellyfinAddonHandler`, `BackupService`)
  - Migrated Subsonic `password` and Jellyfin `accessToken` from plaintext Hive into `SafeSecretStore` with automatic startup migration and `.bbdat` backup/restore support.

---

## 2. Engine, Playback & 120fps Performance

- [x] **Prefetch URL expiry & single re-resolve** (`AppAudioHandler`)
  - Prefetched URLs can expire before playback; add TTL expiry and re-resolve once on failure instead of skipping a playable track.
- [x] **Bad cache file recovery (`reportDuration`)** (`StreamCacheService` / `AppAudioHandler`)
  - Wire `reportDuration` so truncated/corrupt cached files are invalidated instead of replaying indefinitely.
- [ ] **Parallelize tap-to-sound & add timeouts**
  - Start stream resolution immediately, update OS media session in parallel, and add timeouts to DASH and YouTube calls (target `< 1s` prefetched, `< 2.5s` new).
- [x] **Offload heavy work to Dart Isolates (`Isolate.run` / `compute`)**
  - Offloaded large `ytmusic_innertube.dart` JSON decoding (>16 KB) to `compute()` with 15s timeouts, and moved `download_manager_native.dart` DASH remuxing + disk streaming to `Isolate.run`.
  - `ytmusic_innertube.dart` JSON parsing, `audio_file_probe_service.dart` tag scanning, `artwork_palette_service.dart` palette extraction, `track_matching.dart` fuzzy matching, and DASH remuxing/streaming to disk.
- [x] **Fluidity & GPU isolation (Quick Wins)**
  - Added `FluidMotion` spring physics (`SpringCurve`, `FluidPressScale`, `FluidIconSwitcher`, `FluidMotion.fullscreenRoute`).
  - Enabled `PredictiveBackPageTransitionsBuilder` on Android and spring-curved transitions on desktop.
  - Wrapped `PlayerBar` seekbar, `MediaCard`, `TrackListTile`, and `SlideIndexedStack` tabs in `RepaintBoundary`.
- [x] **Blur & Graphics Tier optimization**
  - Disabled live `BackdropFilter` on TV (`MornyeTheme.glassBlur`) and added `DeviceSpec.graphicsTier` (`GraphicsTier.balanced` on TV).
- [ ] **Native gapless via `mpv_audio_kit` playlist prefetch** (if exposed by `mpv_audio_kit`).
- [x] **Verify `caching_stream_server.dart` `206 Partial Content` byte ranges** for instant seeking in cached FLAC/fMP4 (verified `parseByteRange`, `HttpStatus.partialContent`, `Accept-Ranges`, `Content-Range`).
- [ ] **Bundle & asset cleanup**
  - Enforce `memCacheWidth` across remaining thumbnail call sites (`universal_image.dart`).
  - Replace 9 static `LexendDeca-*.ttf` files with a variable font; audit `pubspec.yaml` for overlapping packages (`hive` vs `hive_ce`); commit `pubspec.lock`.

---

## 3. UI/UX & Accessibility

- [x] **15-second First-Run Onboarding**
  - 3-step setup (`onboarding_dialog.dart`): Pick your look -> Immersive 3D Audio (`bbspatial.wav`) toggle -> Pick your music (built-in discovery, local folder, or playlist import).
- [x] **Progressive disclosure in Settings**
  - Split `_GeneralSettingsPage` into Basic Playback (Sleep Timer, Instant Track Switching, Gapless, Crossfade, Podcast Skip, Equalizer) and a dedicated **Advanced Audio & Engine** sub-page (`_AdvancedAudioSettingsPage`: Immersive 3D Audio / HRIR, Bit-Perfect Mode, Loudness Normalization, Audio Output Driver).
- [x] **Accessibility & Contrast (Quick Wins)**
  - Added `Semantics` labels/roles to `TrackListTile`, `MediaCard`, and `PlayerBar` Play/Pause, and bumped `8–9px` badges/progress text to `10–10.5px`.
- [ ] **Loading & Error states**
  - Replace raw exceptions and bare spinners with skeleton shimmers, plain messages, and a **Retry** action.
- [ ] **Gesture-first Mini-player & Offline Mode**
  - Swipe left/right to skip, drag up with shared-element hero, and one-tap Offline Mode filter.

---

## 4. Modularity & Repo Hygiene (Major Structural Changes — Confirm Before Executing)

- [x] **Repo hygiene & PR CI**
  - Deleted `main.obj` and duplicate `linux/linux/` folder tree.
  - Added `.github/workflows/ci.yml` to run `flutter analyze` and `flutter test` on PRs and pushes to `main`.
- [ ] **[!] Android package ID**
  - Keep `com.example.beatboss` (user opted out to preserve in-place APK updates).
- [ ] **[!] Split `audio_handler.dart` (~2,600 lines)** into `PlaybackEngine`, `QueueCoordinator`, `OsMediaBridge`, and `PresenceScrobbler`.
- [ ] **[!] Unify the 4 player style files (`mornye`, `monolith`, `aurora`, `liquid` ~400 KB)** into a headless `PlayerViewModel` + shared primitives + thin `ThemeExtension` skins.
- [ ] **[!] Break up mega-files**: `settings_screen.dart`, `library_screen.dart`, `search_screen.dart`, `lyrics_card_sheet.dart`, `player_bar.dart`, `app_shell.dart`, `SettingsService`, and `AddonService` by domain.
- [ ] **[!] Migrate `app_strings.dart` (213 KB) to Flutter `gen-l10n` (`.arb`)**.
- [ ] **[!] Multi-package workspace (`packages/`)**: `beatboss_audio`, `beatboss_addons`, `beatboss_recs`, `beatboss_ui`.
