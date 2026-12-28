import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../utils/hive/hive_provider.dart';
import 'dart:convert';
import '../utils/platform_helper.dart'; // compile-time conditional
import '../utils/custom_font_loader.dart';
import '../utils/safe_secret_store.dart';

import '../l10n/app_strings.dart';
import '../models/models.dart';
import '../models/addon_models.dart';
import '../theme/app_theme.dart';
import 'stream_cache/cache_models.dart';
import 'hrir_service.dart';
import 'local_folder_service.dart';

/// Settings service - matches original Python Settings class
/// Handles theme, download location, play history, user credentials
class SettingsService extends ChangeNotifier {
  static const String _boxName = 'beatboss_settings';
  late Box _box;

  bool _initialized = false;
  bool get isInitialized => _initialized;

  // Settings keys
  static const String _keyTheme = 'theme';
  static const String _keyDownloadLocation = 'download_location';
  static const String _keyPlayHistory = 'play_history';
  static const String _keyUser = 'user';

  static const String _keyDownloadedTracks = 'downloaded_tracks';
  // New: Store Track metadata (ID -> JSON)
  static const String _keyDownloadedTracksMeta = 'downloaded_tracks_meta';
  // Addon system
  static const String _keyAddonsList = 'addons_list';
  static const String _keyActiveAddonId = 'active_addon_id';
  static const String _keyRemovedBuiltins = 'removed_builtins';
  static const String _keyAccentColor = 'accent_color';
  static const String _keySeekbarStyle = 'seekbar_style';
  static const String _keyVisualizerStyle = 'visualizer_style';
  static const String _keyUseDynamicPlayerColors = 'dynamic_player_colors';
  static const String _keyCompactTrackList = 'compact_track_list';
  static const String _keyPlayerArtRadius = 'player_art_radius';
  static const String _keyPlayerBgBlur = 'player_bg_blur';
  static const String _keyPlayerGradientOpacity = 'player_gradient_opacity';
  static const String _keyCardRadius = 'card_radius';
  static const String _keyShowTrackArtInLists = 'show_track_art_in_lists';
  static const String _keyShowQualityBadges = 'show_quality_badges';
  static const String _keyLyricsFontSize = 'lyrics_font_size';
  static const String _keySeekbarHeight = 'seekbar_height';
  static const String _keyWavyAmplitude = 'wavy_amplitude';
  static const String _keyPlayerArtShadow = 'player_art_shadow';
  static const String _keyPlayerShowBgArt = 'player_show_bg_art';
  static const String _keyAnimatedCoverArt = 'animated_cover_art';
  static const String _keyLyricsCentered = 'lyrics_centered';
  static const String _keyLyricsDimOpacity = 'lyrics_dim_opacity';
  static const String _keyWordSyncedLyrics = 'word_synced_lyrics';
  static const String _keyLyricsScriptMode = 'lyrics_script_mode';
  static const String _keyLyricsDualScript = 'lyrics_dual_script';
  static const String _keyEnableMarquee = 'enable_marquee';
  static const String _keyHighFpsMode = 'high_fps_mode';

  // Local stream cache
  static const String _keyLocalCacheEnabled = 'local_cache_enabled';
  static const String _keyLocalCacheMaxMb = 'local_cache_max_mb';
  static const String _keyStreamCacheIndex = 'stream_cache_index';

  // New settings
  static const String _keyUseLastFmRecommendations = 'use_lastfm_recs';
  static const String _keyRecProvider = 'rec_provider';
  static const String _keyAutoplayProvider = 'autoplay_provider';
  static const String _keySearchSuggestionsEnabled = 'search_suggestions_enabled';
  static const String _keyResolveMethod = 'primary_resolve_method';
  static const String _keyUseAddonCatalogRecs = 'use_addon_catalog_recs';
  static const String _keyAutoplaySimilar = 'autoplay_similar';
  static const String _keyEnablePrefetch = 'enable_prefetch';
  static const String _keyPrefetchDuration = 'prefetch_duration';
  static const String _keyCrossfadeDuration = 'crossfade_duration';
  static const String _keyGaplessPlayback = 'gapless_playback';
  static const String _keySmartCrossfade = 'smart_crossfade';
  static const String _keyFullscreenLeftPaneProportion =
      'fullscreen_left_pane_proportion';
  static const String _keyFontFamily = 'app_font_family';
  static const String _keyFontScale = 'app_font_scale';
  static const String _keyCustomFonts = 'custom_fonts';

  // Audio Engine (mpv_audio_kit): Bit-Perfect, Loudness Normalization & Equalizer
  static const String _keyBitPerfectMode = 'bit_perfect_mode';
  static const String _keyLoudnessNormalization = 'loudness_normalization';
  static const String _keyAudioDriver = 'audio_driver';
  static const String _keyEqualizerEnabled = 'equalizer_enabled';
  static const String _keyEqualizerPreset = 'equalizer_preset';
  static const String _keyEqualizerBands = 'equalizer_bands';
  static const String _keyHrirEnabled = 'hrir_enabled';
  static const String _keyHrirSpatialOnly = 'hrir_spatial_only';
  static const String _keyHrirPath = 'hrir_path';
  static const String _keyHrirName = 'hrir_name';
  static const String _keyHrirChannels = 'hrir_channels';
  static const String _keyHrirSampleRate = 'hrir_sample_rate';
  static const String _keyHrirGainDb = 'hrir_gain_db';
  static const String _keyHrirSpatialAutoLoudnorm = 'hrir_spatial_auto_loudnorm';
  static const String _keyHrirSpatialBoostDb = 'hrir_spatial_boost_db';
  static const String _keyHrirWidth = 'hrir_width';
  static const String _keyHrirCrossfeed = 'hrir_crossfeed';

  // Podcast skip intervals
  static const String _keyPodcastForwardSeconds = 'podcast_forward_seconds';
  static const String _keyPodcastBackwardSeconds = 'podcast_backward_seconds';

  // Auto-updater
  static const String _keySkippedUpdateVersion = 'skipped_update_version';

  // On-demand crash & diagnostic logging
  static const String _keyDiagnosticLogging = 'enable_diagnostic_logging';

  // Discord Rich Presence
  static const String _keyDiscordRpcEnabled = 'discord_rpc_enabled';
  static const String _keyDiscordShowAddonName = 'discord_show_addon_name';
  static const String _keyDiscordTimerMode = 'discord_timer_mode';
  static const String _keyDiscordShowAlbum = 'discord_show_album';
  static const String _keyPlayerVolume = 'player_volume';
  static const String _keyDiscordShowCoverArt = 'discord_show_cover_art';
  static const String _keyDiscordShowPauseState = 'discord_show_pause_state';
  static const String _keyDiscordClearOnPause = 'discord_clear_on_pause';
  static const String _keyDiscordShowButtons = 'discord_show_buttons';

  // Desktop Window / System Tray
  static const String _keyCloseToTray = 'close_to_tray';

  // App Language
  static const String _keyLocaleCode = 'app_locale_code';

  // UI Style Preset (beatboss, aurora, mornye)
  static const String _keyUiStyle = 'ui_style';
  static const String _keyOnboardingCompleted = 'onboarding_completed';
  static const String _keyDiscoveryPageEnabled = 'discovery_page_enabled';
  static const String _keyDiscoveryProvider = 'discovery_provider';
  static const String _keySimpleSettingsMode = 'simple_settings_mode';
  static const String _keyUiScale = 'desktop_ui_scale';
  static const String _keyHideDockOnScroll = 'hide_dock_on_scroll';
  static const String _keyUndockSearchButton = 'undock_search_button';

  Future<void> init() async {
    _box = await Hive.openBox(_boxName);
    _initialized = true;
    AppTheme.accentColor = Color(accentColorValue);
    AppTheme.uiStyle = uiStyle;
    await _loadSavedCustomFonts();
    await _loadAndMigrateAddonSecrets();
    await _ensureValidHrirSelection();
    notifyListeners();
  }

  Future<void> reloadFromStorage() async {
    _downloadedTracksCache = null;
    _downloadFileExistsCache.clear();
    AppTheme.accentColor = Color(accentColorValue);
    AppTheme.uiStyle = uiStyle;
    await _loadSavedCustomFonts();
    await _loadAndMigrateAddonSecrets();
    await _ensureValidHrirSelection();
    notifyListeners();
  }

  Future<void> _ensureValidHrirSelection() async {
    if (kIsWeb) return;
    final installed = await HrirService.instance.listInstalledHrirs();
    if (installed.isEmpty) return;
    final currentPath = hrirPath;
    if (currentPath != null &&
        currentPath.isNotEmpty &&
        installed.any((h) => h.path == currentPath)) {
      return;
    }
    final wantedName = hrirName;
    final matched = (wantedName != null && wantedName.isNotEmpty)
        ? installed.where((h) => h.name == wantedName).firstOrNull
        : null;
    final chosen = matched ?? installed.first;
    await _box.put(_keyHrirPath, chosen.path);
    await _box.put(_keyHrirName, chosen.name);
    await _box.put(_keyHrirChannels, chosen.channels);
    await _box.put(_keyHrirSampleRate, chosen.sampleRate);
  }

  int get accentColorValue =>
      _box.get(_keyAccentColor, defaultValue: 0xFF1DB954) as int;

  Future<void> setAccentColor(int argb) async {
    await _box.put(_keyAccentColor, argb);
    AppTheme.accentColor = Color(argb);
    notifyListeners();
  }

  /// Fullscreen player seekbar style: 'normal', 'wavy', 'sleek', 'waveform', 'heartbeat', 'bars'.
  String get seekbarStyle =>
      (_box.get(_keySeekbarStyle, defaultValue: 'normal') as String?) ??
      'normal';

  Future<void> setSeekbarStyle(String style) async {
    await _box.put(_keySeekbarStyle, style);
    notifyListeners();
  }

  /// Audio visualiser style ('off' or a VoiceVisualizerKind name).
  String get visualizerStyle =>
      (_box.get(_keyVisualizerStyle, defaultValue: 'bars') as String?) ??
      'bars';

  Future<void> setVisualizerStyle(String style) async {
    await _box.put(_keyVisualizerStyle, style);
    notifyListeners();
  }

  bool get useDynamicPlayerColors =>
      (_box.get(_keyUseDynamicPlayerColors, defaultValue: true) as bool?) ??
      true;

  Future<void> setUseDynamicPlayerColors(bool value) async {
    await _box.put(_keyUseDynamicPlayerColors, value);
    notifyListeners();
  }

  bool get compactTrackList =>
      (_box.get(_keyCompactTrackList, defaultValue: false) as bool?) ?? false;

  Future<void> setCompactTrackList(bool value) async {
    await _box.put(_keyCompactTrackList, value);
    notifyListeners();
  }

  double get playerBgBlur =>
      ((_box.get(_keyPlayerBgBlur, defaultValue: 50.0) as num?)?.toDouble() ??
              50.0)
          .clamp(0.0, 90.0);

  Future<void> setPlayerBgBlur(double sigma) async {
    await _box.put(_keyPlayerBgBlur, sigma.clamp(0.0, 90.0));
    notifyListeners();
  }

  double get playerGradientOpacity =>
      ((_box.get(_keyPlayerGradientOpacity, defaultValue: 0.75) as num?)
                  ?.toDouble() ??
              0.75)
          .clamp(0.35, 0.95);

  Future<void> setPlayerGradientOpacity(double value) async {
    await _box.put(_keyPlayerGradientOpacity, value.clamp(0.35, 0.95));
    notifyListeners();
  }

  double get cardRadius =>
      ((_box.get(_keyCardRadius, defaultValue: 12.0) as num?)?.toDouble() ??
              12.0)
          .clamp(0.0, 24.0);

  Future<void> setCardRadius(double radius) async {
    await _box.put(_keyCardRadius, radius.clamp(0.0, 24.0));
    notifyListeners();
  }

  bool get showTrackArtInLists =>
      (_box.get(_keyShowTrackArtInLists, defaultValue: true) as bool?) ?? true;

  Future<void> setShowTrackArtInLists(bool value) async {
    await _box.put(_keyShowTrackArtInLists, value);
    notifyListeners();
  }

  bool get showQualityBadges =>
      (_box.get(_keyShowQualityBadges, defaultValue: true) as bool?) ?? true;

  Future<void> setShowQualityBadges(bool value) async {
    await _box.put(_keyShowQualityBadges, value);
    notifyListeners();
  }

  double get lyricsFontSize =>
      ((_box.get(_keyLyricsFontSize, defaultValue: 20.0) as num?)?.toDouble() ??
              20.0)
          .clamp(14.0, 30.0);

  Future<void> setLyricsFontSize(double size) async {
    await _box.put(_keyLyricsFontSize, size.clamp(14.0, 30.0));
    notifyListeners();
  }

  double get seekbarHeight =>
      ((_box.get(_keySeekbarHeight, defaultValue: 3.5) as num?)?.toDouble() ??
              3.5)
          .clamp(2.0, 6.0);

  Future<void> setSeekbarHeight(double h) async {
    await _box.put(_keySeekbarHeight, h.clamp(2.0, 6.0));
    notifyListeners();
  }

  double get wavyAmplitude =>
      ((_box.get(_keyWavyAmplitude, defaultValue: 3.5) as num?)?.toDouble() ??
              3.5)
          .clamp(1.5, 6.0);

  Future<void> setWavyAmplitude(double amp) async {
    await _box.put(_keyWavyAmplitude, amp.clamp(1.5, 6.0));
    notifyListeners();
  }

  bool get playerArtShadow =>
      (_box.get(_keyPlayerArtShadow, defaultValue: true) as bool?) ?? true;

  Future<void> setPlayerArtShadow(bool value) async {
    await _box.put(_keyPlayerArtShadow, value);
    notifyListeners();
  }

  bool get playerShowBgArt =>
      (_box.get(_keyPlayerShowBgArt, defaultValue: true) as bool?) ?? true;

  Future<void> setPlayerShowBgArt(bool value) async {
    await _box.put(_keyPlayerShowBgArt, value);
    notifyListeners();
  }

  bool get animatedCoverArt =>
      (_box.get(_keyAnimatedCoverArt, defaultValue: true) as bool?) ?? true;

  Future<void> setAnimatedCoverArt(bool value) async {
    await _box.put(_keyAnimatedCoverArt, value);
    notifyListeners();
  }

  bool get lyricsCentered =>
      (_box.get(_keyLyricsCentered, defaultValue: true) as bool?) ?? true;

  Future<void> setLyricsCentered(bool value) async {
    await _box.put(_keyLyricsCentered, value);
    notifyListeners();
  }

  double get lyricsDimOpacity =>
      ((_box.get(_keyLyricsDimOpacity, defaultValue: 0.22) as num?)
                  ?.toDouble() ??
              0.22)
          .clamp(0.10, 0.55);

  Future<void> setLyricsDimOpacity(double opacity) async {
    await _box.put(_keyLyricsDimOpacity, opacity.clamp(0.10, 0.55));
    notifyListeners();
  }

  bool get wordSyncedLyrics =>
      (_box.get(_keyWordSyncedLyrics, defaultValue: true) as bool?) ?? true;

  Future<void> setWordSyncedLyrics(bool value) async {
    await _box.put(_keyWordSyncedLyrics, value);
    notifyListeners();
  }

  /// Lyrics transliteration mode: 'original', 'romanised', 'devanagari'.
  String get lyricsScriptMode =>
      (_box.get(_keyLyricsScriptMode, defaultValue: 'original') as String?) ??
      'original';

  Future<void> setLyricsScriptMode(String mode) async {
    await _box.put(_keyLyricsScriptMode, mode);
    notifyListeners();
  }

  bool get enableMarquee =>
      (_box.get(_keyEnableMarquee, defaultValue: true) as bool?) ?? true;

  Future<void> setEnableMarquee(bool value) async {
    await _box.put(_keyEnableMarquee, value);
    notifyListeners();
  }

  /// Unlock device display refresh rate (90/120Hz+ on Android) and higher
  /// lyric/seekbar frame pacing.
  bool get highFpsMode =>
      (_box.get(_keyHighFpsMode, defaultValue: false) as bool?) ?? false;

  Future<void> setHighFpsMode(bool value) async {
    await _box.put(_keyHighFpsMode, value);
    await applyDisplayRefreshRate();
    notifyListeners();
  }

  bool get loudnessNormalization =>
      (_box.get(_keyLoudnessNormalization, defaultValue: false) as bool?) ??
      false;

  Future<void> setLoudnessNormalization(bool value) async {
    await _box.put(_keyLoudnessNormalization, value);
    notifyListeners();
  }

  Future<void> applyDisplayRefreshRate() async {
    if (kIsWeb || !PlatformHelper.isAndroid) return;
    try {
      const channel = MethodChannel('com.beatboss.app/display');
      await channel.invokeMethod<bool>('setHighFps', {'enabled': highFpsMode});
    } catch (_) {}
  }

  double get playerArtRadius =>
      ((_box.get(_keyPlayerArtRadius, defaultValue: 16.0) as num?)
          ?.toDouble()) ??
      16.0;

  Future<void> setPlayerArtRadius(double value) async {
    await _box.put(_keyPlayerArtRadius, value);
    notifyListeners();
  }

  // ========== Theme ==========
  bool get isDarkMode => (_box.get(_keyTheme, defaultValue: 'dark')) == 'dark';

  String get theme => _box.get(_keyTheme, defaultValue: 'dark');

  Future<void> setTheme(String theme) async {
    await _box.put(_keyTheme, theme);
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    await setTheme(isDarkMode ? 'light' : 'dark');
  }

  AppUiStyle get uiStyle => uiStyleFromString(
      _box.get(_keyUiStyle, defaultValue: 'beatboss') as String?);

  Future<void> setUiStyle(AppUiStyle style) async {
    await _box.put(_keyUiStyle, style.name);
    AppTheme.uiStyle = style;
    notifyListeners();
  }

  // ========== UI Settings ==========
  double get fullscreenLeftPaneProportion =>
      _box.get(_keyFullscreenLeftPaneProportion, defaultValue: 0.5);

  Future<void> setFullscreenLeftPaneProportion(double value) async {
    await _box.put(_keyFullscreenLeftPaneProportion, value.clamp(0.2, 0.8));
    notifyListeners();
  }

  // ========== Local Stream Cache ==========
  bool get localCacheEnabled =>
      _box.get(_keyLocalCacheEnabled, defaultValue: false) == true;

  Future<void> setLocalCacheEnabled(bool enabled) async {
    await _box.put(_keyLocalCacheEnabled, enabled);
    notifyListeners();
  }

  /// Maximum size of the stream cache in MB.
  int get localCacheMaxMb {
    final value =
        _box.get(_keyLocalCacheMaxMb, defaultValue: kDefaultCacheSizeMb);
    return value is int && value > 0 ? value : kDefaultCacheSizeMb;
  }

  Future<void> setLocalCacheMaxMb(int mb) async {
    await _box.put(_keyLocalCacheMaxMb, mb);
    notifyListeners();
  }

  /// Cache index: key -> [StreamCacheEntry] JSON.
  Map<String, dynamic> getStreamCacheIndex() {
    final data = _box.get(_keyStreamCacheIndex, defaultValue: '{}');
    try {
      return Map<String, dynamic>.from(jsonDecode(data));
    } catch (e) {
      return {};
    }
  }

  /// Persists the cache index without notifying settings listeners (it
  /// changes on every cache hit).
  Future<void> saveStreamCacheIndex(Map<String, dynamic> index) async {
    await _box.put(_keyStreamCacheIndex, jsonEncode(index));
  }

  // ========== Download Location ==========
  Future<String> getDownloadLocation() async {
    // On web, downloads go directly via browser download dialog
    if (kIsWeb) return 'browser';

    String? saved = _box.get(_keyDownloadLocation);
    if (saved != null && saved.isNotEmpty) {
      return saved;
    }

    // Default: platform-specific Music folder
    if (PlatformHelper.isAndroid) {
      return '/storage/emulated/0/Music/BeatBoss';
    } else if (PlatformHelper.isIOS) {
      final docs = await getApplicationDocumentsDirectory();
      return '${docs.path}/BeatBoss';
    } else if (PlatformHelper.isWindows) {
      return _getWindowsMusicPath();
    } else if (PlatformHelper.isLinux || PlatformHelper.isMacOS) {
      return _getUnixMusicPath();
    }
    return 'downloads';
  }

  String _getWindowsMusicPath() =>
      PlatformHelper.getEnv('USERPROFILE', fallback: '') + r'\Music\BeatBoss';

  String _getUnixMusicPath() =>
      PlatformHelper.getEnv('HOME', fallback: '') + '/Music/BeatBoss';

  bool get hasCustomDownloadLocation {
    final saved = _box.get(_keyDownloadLocation) as String?;
    return saved != null && saved.trim().isNotEmpty;
  }

  Future<void> setDownloadLocation(String path) async {
    await _box.put(_keyDownloadLocation, path);
    notifyListeners();
  }

  Future<void> resetDownloadLocation() async {
    await _box.delete(_keyDownloadLocation);
    notifyListeners();
  }

  // ========== Play History ==========
  List<Track> getPlayHistory() {
    final historyJson = _box.get(_keyPlayHistory, defaultValue: '[]');
    try {
      final List<dynamic> list = jsonDecode(historyJson);
      return list.map((t) => Track.fromJson(t)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<void> setPlayHistory(List<Track> history) async {
    final jsonList = history.map((t) => t.toJson()).toList();
    await _box.put(_keyPlayHistory, jsonEncode(jsonList));
    notifyListeners();
  }

  Future<void> addToPlayHistory(Track track) async {
    final history = getPlayHistory();
    // Remove if already exists
    history.removeWhere((t) => t.id == track.id);
    // Add to front
    history.insert(0, track);
    // Keep last 5
    final trimmed = history.take(5).toList();
    await setPlayHistory(trimmed);
  }

  // ========== User / Auth ==========
  User? getUser() {
    final userJson = _box.get(_keyUser);
    if (userJson != null && userJson.isNotEmpty) {
      try {
        return User.fromJson(jsonDecode(userJson));
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  Future<void> saveUser(User user) async {
    await _box.put(_keyUser, jsonEncode(user.toJson()));
    notifyListeners();
  }

  Future<void> clearUser() async {
    await _box.delete(_keyUser);
    notifyListeners();
  }

  bool get isLoggedIn => getUser() != null;
  String? get authToken => getUser()?.token;

  // ========== Downloaded Tracks Registry ==========
  Map<String, String>? _downloadedTracksCache;
  final Map<String, bool> _downloadFileExistsCache = {};

  Map<String, String> getDownloadedTracks() {
    final cached = _downloadedTracksCache;
    if (cached != null) return Map<String, String>.from(cached);
    final data = _box.get(_keyDownloadedTracks, defaultValue: '{}');
    try {
      final parsed = Map<String, String>.from(jsonDecode(data));
      _downloadedTracksCache = parsed;
      return Map<String, String>.from(parsed);
    } catch (e) {
      return {};
    }
  }

  Future<void> registerDownload(String trackId, String filePath,
      {Track? track}) async {
    final downloads = getDownloadedTracks();
    downloads[trackId] = filePath;
    _downloadedTracksCache = Map<String, String>.from(downloads);
    _downloadFileExistsCache[trackId] = true;
    await _box.put(_keyDownloadedTracks, jsonEncode(downloads));

    if (track != null) {
      final meta = getDownloadedTracksMeta();
      meta[trackId] = track.toJson();
      await _box.put(_keyDownloadedTracksMeta, jsonEncode(meta));
    }
    notifyListeners();
  }

  // Get metadata map
  Map<String, dynamic> getDownloadedTracksMeta() {
    final data = _box.get(_keyDownloadedTracksMeta, defaultValue: '{}');
    try {
      return Map<String, dynamic>.from(jsonDecode(data));
    } catch (e) {
      return {};
    }
  }

  // Get list of downloaded tracks
  List<Track> getDownloadedTracksList() {
    final meta = getDownloadedTracksMeta();
    final fileMap = getDownloadedTracks();

    // Filter out tracks that definitely don't have files (orphaned meta),
    // or keep them if you trust sync. Best to intersect.

    List<Track> tracks = [];
    meta.forEach((key, value) {
      if (fileMap.containsKey(key)) {
        try {
          tracks.add(Track.fromJson(value));
        } catch (e) {
          print("Error parsing track meta for $key: $e");
        }
      }
    });

    // Sort by name or date? Unordered for now.
    return tracks;
  }

  Future<void> unregisterDownload(String trackId) async {
    final downloads = getDownloadedTracks();
    downloads.remove(trackId);
    _downloadedTracksCache = Map<String, String>.from(downloads);
    _downloadFileExistsCache.remove(trackId);
    await _box.put(_keyDownloadedTracks, jsonEncode(downloads));

    // Remove meta
    final meta = getDownloadedTracksMeta();
    meta.remove(trackId);
    await _box.put(_keyDownloadedTracksMeta, jsonEncode(meta));

    notifyListeners();
  }

  String? getLocalPath(String trackId) {
    final folderPath = LocalFolderService.instance.getLocalPath(trackId);
    if (folderPath != null) return folderPath;
    final cache = _downloadedTracksCache;
    if (cache != null) return cache[trackId];
    return getDownloadedTracks()[trackId];
  }

  bool isDownloaded(String trackId) {
    if (kIsWeb) return false; // No local files on web
    final path = getLocalPath(trackId);
    if (path == null) return false;
    return _downloadFileExistsCache.putIfAbsent(
      trackId,
      () => PlatformHelper.fileExists(path),
    );
  }

  int get downloadedCount => getDownloadedTracks().length;

  Future<int> getStorageSize() async {
    if (kIsWeb) return 0; // No local filesystem on web
    final downloads = getDownloadedTracks();
    int total = 0;
    for (final path in downloads.values) {
      total += PlatformHelper.fileSize(path);
    }
    return total;
  }

  Future<void> clearCache() async {
    final downloads = getDownloadedTracks();
    if (!kIsWeb) {
      for (final path in downloads.values) {
        try {
          PlatformHelper.deleteFile(path);
        } catch (e) {
          print('Error deleting $path: $e');
        }
      }
    }
    await _box.put(_keyDownloadedTracks, '{}');
    notifyListeners();
  }

  // ========== Addon System ==========

  List<AddonManifest> loadAddons() {
    final dataString = _box.get(_keyAddonsList);
    if (dataString == null || dataString.isEmpty) return [];

    try {
      final List<dynamic> jsonList = jsonDecode(dataString);
      return jsonList.map((item) => AddonManifest.fromJson(item)).toList();
    } catch (e) {
      print('[SettingsService] Failed to load addons: $e');
      return [];
    }
  }

  Future<void> saveAddons(List<AddonManifest> addons) async {
    final jsonList = addons.map((a) => a.toJson()).toList();
    await _box.put(_keyAddonsList, jsonEncode(jsonList));
  }

  String? getActiveAddonId() {
    return _box.get(_keyActiveAddonId);
  }

  Future<void> setActiveAddonId(String id) async {
    await _box.put(_keyActiveAddonId, id);
  }

  Map<String, dynamic> getAddonSettings(String addonId) {
    final raw = _box.get('addon_settings_$addonId');
    if (raw is! String || raw.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> setAddonSetting(
      String addonId, String key, dynamic value) async {
    final map = getAddonSettings(addonId);
    map[key] = value;
    await _box.put('addon_settings_$addonId', jsonEncode(map));
    notifyListeners();
  }

  static const List<({String addonId, String key})> _trackedAddonSecrets = [
    (addonId: 'com.beatboss.subsonic', key: 'password'),
    (addonId: 'com.beatboss.jellyfin', key: 'accessToken'),
  ];
  final Map<String, String> _addonSecrets = {};

  static String _secretStorageKey(String addonId, String key) =>
      'addon_secret_${addonId}_$key';

  String? getAddonSecret(String addonId, String key) =>
      _addonSecrets['$addonId::$key'];

  Future<void> setAddonSecret(
      String addonId, String key, String? value) async {
    final memKey = '$addonId::$key';
    final storeKey = _secretStorageKey(addonId, key);
    final trimmed = value ?? '';
    if (trimmed.isEmpty) {
      _addonSecrets.remove(memKey);
      try {
        await SafeSecretStore.delete(key: storeKey);
      } catch (_) {}
    } else {
      _addonSecrets[memKey] = trimmed;
      try {
        await SafeSecretStore.write(key: storeKey, value: trimmed);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> _loadAndMigrateAddonSecrets() async {
    for (final item in _trackedAddonSecrets) {
      final memKey = '${item.addonId}::${item.key}';
      final storeKey = _secretStorageKey(item.addonId, item.key);
      final map = getAddonSettings(item.addonId);
      final legacy = map[item.key]?.toString() ?? '';
      if (legacy.isNotEmpty) {
        _addonSecrets[memKey] = legacy;
        try {
          await SafeSecretStore.write(key: storeKey, value: legacy);
          map.remove(item.key);
          await _box.put('addon_settings_${item.addonId}', jsonEncode(map));
        } catch (_) {}
      } else {
        try {
          final stored = await SafeSecretStore.read(key: storeKey);
          if (stored != null && stored.isNotEmpty) {
            _addonSecrets[memKey] = stored;
          } else {
            _addonSecrets.remove(memKey);
          }
        } catch (_) {}
      }
    }
  }

  static Future<Map<String, String>> readExportableAddonSecrets() async {
    final out = <String, String>{};
    for (final item in _trackedAddonSecrets) {
      try {
        final v = await SafeSecretStore.read(
            key: _secretStorageKey(item.addonId, item.key));
        if (v != null && v.isNotEmpty) {
          out['${item.addonId}::${item.key}'] = v;
        }
      } catch (_) {}
    }
    return out;
  }

  Future<void> restoreAddonSecrets(Map<String, dynamic> raw) async {
    for (final item in _trackedAddonSecrets) {
      final k = '${item.addonId}::${item.key}';
      final v = raw[k]?.toString();
      if (v != null && v.isNotEmpty) {
        await setAddonSecret(item.addonId, item.key, v);
      }
    }
  }

  String? getAddonDisplayName(String addonId) {
    final v = _box.get('addon_name_$addonId');
    return (v is String && v.trim().isNotEmpty) ? v.trim() : null;
  }

  Future<void> setAddonDisplayName(String addonId, String? name) async {
    if (name == null || name.trim().isEmpty) {
      await _box.delete('addon_name_$addonId');
    } else {
      await _box.put('addon_name_$addonId', name.trim());
    }
    notifyListeners();
  }

  bool getAddonNotificationsEnabled(String addonId) =>
      _box.get('addon_notices_$addonId', defaultValue: true) == true;

  Future<void> setAddonNotificationsEnabled(
      String addonId, bool enabled) async {
    await _box.put('addon_notices_$addonId', enabled);
    notifyListeners();
  }

  bool isAddonEnabled(String addonId) =>
      _box.get('addon_enabled_$addonId', defaultValue: true) == true;

  Future<void> setAddonEnabled(String addonId, bool enabled) async {
    await _box.put('addon_enabled_$addonId', enabled);
    notifyListeners();
  }

  bool hasSeenAddonNoticeId(String addonId, String noticeId) {
    final list = _box.get('addon_seen_notices_$addonId');
    return list is List && list.contains(noticeId);
  }

  Future<void> markAddonNoticeIdSeen(String addonId, String noticeId) async {
    final list = List<String>.from(
        (_box.get('addon_seen_notices_$addonId') as List?) ?? const []);
    if (!list.contains(noticeId)) {
      list.add(noticeId);
      await _box.put('addon_seen_notices_$addonId', list);
    }
  }

  // ========== Removed Built-ins ==========

  List<String> getRemovedBuiltins() {
    final data = _box.get(_keyRemovedBuiltins, defaultValue: []);
    return List<String>.from(data);
  }

  bool isBuiltinRemoved(String id) {
    return getRemovedBuiltins().contains(id);
  }

  Future<void> markBuiltinRemoved(String id) async {
    final removed = getRemovedBuiltins();
    if (!removed.contains(id)) {
      removed.add(id);
      await _box.put(_keyRemovedBuiltins, removed);
      notifyListeners();
    }
  }

  Future<void> markBuiltinRestored(String id) async {
    final removed = getRemovedBuiltins();
    if (removed.contains(id)) {
      removed.remove(id);
      await _box.put(_keyRemovedBuiltins, removed);
      notifyListeners();
    }
  }

  // ========== New Playback & Last.fm Settings ==========

  bool get useLastFmRecommendations =>
      _box.get(_keyUseLastFmRecommendations, defaultValue: false);
  Future<void> setUseLastFmRecommendations(bool value) async {
    await _box.put(_keyUseLastFmRecommendations, value);
    notifyListeners();
  }

  /// Value of [recProviderId] that switches every recommendation source off:
  /// no personal recommendations, no autoplay, no radio.
  static const String recSourceOff = 'off';

  /// Which recommendation source is active (see `RecommendationProvider.id`),
  /// or [recSourceOff].
  String get recProviderId =>
      _box.get(_keyRecProvider, defaultValue: 'ytmusic');

  /// A recommendation source is switched on (not [recSourceOff]).
  bool get recSourceEnabled => recProviderId != recSourceOff;

  /// Autoplay is effectively on: its own switch, and a source to ask.
  bool get autoplayActive => autoplaySimilar && recSourceEnabled;
  Future<void> setRecProviderId(String value) async {
    await _box.put(_keyRecProvider, value);
    notifyListeners();
  }

  /// Whether YouTube Music autocomplete suggestions appear while typing in Search.
  bool get searchSuggestionsEnabled =>
      _box.get(_keySearchSuggestionsEnabled, defaultValue: true);
  Future<void> setSearchSuggestionsEnabled(bool value) async {
    await _box.put(_keySearchSuggestionsEnabled, value);
    notifyListeners();
  }

  /// Whether the one-time TV first-boot device import prompt has been shown.
  bool get tvFirstBootPrompted =>
      _box.get('tv_first_boot_prompted', defaultValue: false) == true;
  Future<void> setTvFirstBootPrompted(bool value) async {
    await _box.put('tv_first_boot_prompted', value);
  }

  /// Autoplay / radio source: `'auto'` (follow home source / fallback) or a
  /// specific `RecommendationProvider.id`.
  static const String autoplayAuto = 'auto';

  String get autoplayProviderId =>
      (_box.get(_keyAutoplayProvider, defaultValue: autoplayAuto) as String?) ??
      autoplayAuto;

  Future<void> setAutoplayProviderId(String value) async {
    await _box.put(_keyAutoplayProvider, value);
    notifyListeners();
  }

  /// Primary method used when resolving tracks on an addon:
  /// `'isrc'` (prioritize `/resolve-isrc` when supported) or `'title_artist'`.
  static const String resolveMethodIsrc = 'isrc';
  static const String resolveMethodTitleArtist = 'title_artist';

  String get primaryResolveMethod =>
      (_box.get(_keyResolveMethod, defaultValue: resolveMethodIsrc)
          as String?) ??
      resolveMethodIsrc;

  bool get preferIsrcResolving => primaryResolveMethod == resolveMethodIsrc;

  Future<void> setPrimaryResolveMethod(String value) async {
    await _box.put(_keyResolveMethod, value);
    notifyListeners();
  }

  /// Show the active addon's own catalog (tracks, albums, playlists) on the
  /// home screen. Off means the addon isn't asked for a catalog at all.
  bool get useAddonCatalogRecommendations =>
      _box.get(_keyUseAddonCatalogRecs, defaultValue: true);
  Future<void> setUseAddonCatalogRecommendations(bool value) async {
    await _box.put(_keyUseAddonCatalogRecs, value);
    notifyListeners();
  }

  /// When the queue runs out, fill it with songs similar to the one playing.
  /// This sends the song's title and artist to Last.fm, so it has a toggle.
  bool get autoplaySimilar => _box.get(_keyAutoplaySimilar, defaultValue: true);
  Future<void> setAutoplaySimilar(bool value) async {
    await _box.put(_keyAutoplaySimilar, value);
    notifyListeners();
  }

  bool get enablePrefetch => _box.get(_keyEnablePrefetch, defaultValue: true);
  Future<void> setEnablePrefetch(bool value) async {
    await _box.put(_keyEnablePrefetch, value);
    notifyListeners();
  }

  int get prefetchDuration => _box.get(_keyPrefetchDuration, defaultValue: 30);
  Future<void> setPrefetchDuration(int seconds) async {
    await _box.put(_keyPrefetchDuration, seconds);
    notifyListeners();
  }

  int get crossfadeDuration => _box.get(_keyCrossfadeDuration, defaultValue: 0);
  Future<void> setCrossfadeDuration(int seconds) async {
    await _box.put(_keyCrossfadeDuration, seconds);
    notifyListeners();
  }

  bool get gaplessPlayback =>
      (_box.get(_keyGaplessPlayback, defaultValue: true) as bool?) ?? true;
  Future<void> setGaplessPlayback(bool value) async {
    await _box.put(_keyGaplessPlayback, value);
    notifyListeners();
  }

  bool get smartCrossfade =>
      (_box.get(_keySmartCrossfade, defaultValue: false) as bool?) ?? false;
  Future<void> setSmartCrossfade(bool value) async {
    await _box.put(_keySmartCrossfade, value);
    notifyListeners();
  }

  bool get lyricsDualScript =>
      (_box.get(_keyLyricsDualScript, defaultValue: false) as bool?) ?? false;
  Future<void> setLyricsDualScript(bool value) async {
    await _box.put(_keyLyricsDualScript, value);
    notifyListeners();
  }

  // --- Font Family, Custom Fonts & Relative Size ---

  static List<({String label, String? family})> get builtInFonts => [
        (label: 'System Default', family: null),
        (
          label: 'Sans Serif',
          family: PlatformHelper.isWindows ? 'Segoe UI' : 'sans-serif'
        ),
        (
          label: 'Serif',
          family: PlatformHelper.isWindows ? 'Georgia' : 'serif'
        ),
        (
          label: 'Monospace',
          family: PlatformHelper.isWindows ? 'Consolas' : 'monospace'
        ),
      ];

  String? get fontFamily {
    final raw = _box.get(_keyFontFamily) as String?;
    if (raw == null || raw.trim().isEmpty) return null;
    return raw;
  }

  Future<void> setFontFamily(String? family) async {
    if (family == null || family.trim().isEmpty) {
      await _box.delete(_keyFontFamily);
    } else {
      await _box.put(_keyFontFamily, family.trim());
    }
    notifyListeners();
  }

  double get fontScale =>
      ((_box.get(_keyFontScale, defaultValue: 1.0) as num?)?.toDouble() ?? 1.0)
          .clamp(0.80, 1.40);

  Future<void> setFontScale(double scale) async {
    await _box.put(_keyFontScale, scale.clamp(0.80, 1.40));
    notifyListeners();
  }

  List<CustomFontEntry> get customFonts {
    final raw = _box.get(_keyCustomFonts);
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => CustomFontEntry.fromJson(Map<String, dynamic>.from(m)))
        .where((e) => e.family.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> _loadSavedCustomFonts() async {
    for (final font in customFonts) {
      if (font.path.isNotEmpty) {
        await loadCustomFontFromPath(font.family, font.path);
      }
    }
  }

  /// Persists and registers a custom `.ttf`/`.otf` font and activates it.
  /// Returns the created entry, or null if loading/persisting failed.
  Future<CustomFontEntry?> importCustomFont({
    required String fileName,
    String? sourcePath,
    Uint8List? bytes,
  }) async {
    final displayName = _prettyFontName(fileName);
    final family = 'CustomFont_${DateTime.now().millisecondsSinceEpoch}';
    final persistedPath = await persistAndLoadCustomFont(
      family: family,
      fileName: fileName,
      sourcePath: sourcePath,
      bytes: bytes,
    );
    if (persistedPath == null) return null;

    final entry = CustomFontEntry(
      name: displayName,
      family: family,
      path: persistedPath,
    );
    final updated = [...customFonts, entry];
    await _box.put(
      _keyCustomFonts,
      updated.map((e) => e.toJson()).toList(growable: false),
    );
    await _box.put(_keyFontFamily, family);
    notifyListeners();
    return entry;
  }

  Future<void> removeCustomFont(String family) async {
    final existing = customFonts;
    final target = existing.where((e) => e.family == family).toList();
    for (final entry in target) {
      await deleteCustomFontFile(entry.path);
    }
    final remaining = existing.where((e) => e.family != family).toList();
    await _box.put(
      _keyCustomFonts,
      remaining.map((e) => e.toJson()).toList(growable: false),
    );
    if (fontFamily == family) {
      await _box.delete(_keyFontFamily);
    }
    notifyListeners();
  }

  static String _prettyFontName(String fileName) {
    final stripped =
        fileName.replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
    final spaced = stripped.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return spaced.isEmpty ? 'Custom Font' : spaced;
  }

  // ========== AUDIO ENGINE: BIT-PERFECT & EQUALIZER ==========

  static const List<double> equalizerFrequencies = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const Map<String, List<double>> equalizerPresets = {
    'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'Bass Boost': [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
    'Treble Boost': [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
    'Vocal': [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1],
    'Rock': [4, 3, 1, -1, -2, 0, 2, 3, 4, 4],
    'Pop': [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2],
    'Electronic': [5, 4, 2, 0, -2, 1, 0, 2, 4, 5],
    'Jazz': [3, 2, 1, 2, -1, -1, 0, 1, 2, 3],
    'Classical': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
  };

  bool get bitPerfectMode =>
      (_box.get(_keyBitPerfectMode, defaultValue: false) as bool?) ?? false;

  Future<void> setBitPerfectMode(bool value) async {
    await _box.put(_keyBitPerfectMode, value);
    notifyListeners();
  }

  bool get hrirEnabled =>
      (_box.get(_keyHrirEnabled, defaultValue: false) as bool?) ?? false;

  Future<void> setHrirEnabled(bool value) async {
    await _box.put(_keyHrirEnabled, value);
    notifyListeners();
  }

  bool get hrirSpatialOnly =>
      (_box.get(_keyHrirSpatialOnly, defaultValue: false) as bool?) ?? false;

  Future<void> setHrirSpatialOnly(bool value) async {
    await _box.put(_keyHrirSpatialOnly, value);
    notifyListeners();
  }

  String? get hrirPath => _box.get(_keyHrirPath) as String?;
  String? get hrirName => _box.get(_keyHrirName) as String?;
  int get hrirChannels =>
      (_box.get(_keyHrirChannels, defaultValue: 14) as int?) ?? 14;
  int get hrirSampleRate =>
      (_box.get(_keyHrirSampleRate, defaultValue: 48000) as int?) ?? 48000;
  double get hrirGainDb =>
      (_box.get(_keyHrirGainDb, defaultValue: 5.0) as num?)?.toDouble() ?? 5.0;

  Future<void> setHrirGainDb(double value) async {
    await _box.put(_keyHrirGainDb, value.clamp(-12.0, 15.0));
    notifyListeners();
  }

  bool get hrirSpatialAutoLoudnorm =>
      (_box.get(_keyHrirSpatialAutoLoudnorm, defaultValue: true) as bool?) ??
      true;

  Future<void> setHrirSpatialAutoLoudnorm(bool value) async {
    await _box.put(_keyHrirSpatialAutoLoudnorm, value);
    notifyListeners();
  }

  double get hrirSpatialBoostDb =>
      (_box.get(_keyHrirSpatialBoostDb, defaultValue: 4.0) as num?)
          ?.toDouble() ??
      4.0;

  Future<void> setHrirSpatialBoostDb(double value) async {
    await _box.put(_keyHrirSpatialBoostDb, value.clamp(0.0, 12.0));
    notifyListeners();
  }

  double get hrirWidth =>
      (_box.get(_keyHrirWidth, defaultValue: 1.25) as num?)?.toDouble() ?? 1.25;

  Future<void> setHrirWidth(double value) async {
    await _box.put(_keyHrirWidth, value.clamp(1.0, 2.0));
    notifyListeners();
  }

  double get hrirCrossfeed =>
      (_box.get(_keyHrirCrossfeed, defaultValue: 0.0) as num?)?.toDouble() ??
      0.0;

  Future<void> setHrirCrossfeed(double value) async {
    await _box.put(_keyHrirCrossfeed, value.clamp(0.0, 0.7));
    notifyListeners();
  }

  Future<void> setHrirProfile({
    required String path,
    required String name,
    required int channels,
    required int sampleRate,
  }) async {
    await _box.put(_keyHrirPath, path);
    await _box.put(_keyHrirName, name);
    await _box.put(_keyHrirChannels, channels);
    await _box.put(_keyHrirSampleRate, sampleRate);
    notifyListeners();
  }

  Future<void> clearHrirProfile() async {
    await _box.put(_keyHrirEnabled, false);
    await _box.delete(_keyHrirPath);
    await _box.delete(_keyHrirName);
    await _box.delete(_keyHrirChannels);
    await _box.delete(_keyHrirSampleRate);
    notifyListeners();
  }

  String get audioDriver =>
      (_box.get(_keyAudioDriver, defaultValue: 'auto') as String?) ?? 'auto';

  Future<void> setAudioDriver(String driver) async {
    await _box.put(_keyAudioDriver, driver);
    notifyListeners();
  }

  bool get equalizerEnabled =>
      (_box.get(_keyEqualizerEnabled, defaultValue: false) as bool?) ?? false;

  Future<void> setEqualizerEnabled(bool value) async {
    await _box.put(_keyEqualizerEnabled, value);
    notifyListeners();
  }

  String get equalizerPreset =>
      (_box.get(_keyEqualizerPreset, defaultValue: 'Flat') as String?) ??
      'Flat';

  List<double> get equalizerBands {
    final raw = _box.get(_keyEqualizerBands);
    if (raw is List && raw.length == equalizerFrequencies.length) {
      return raw.map((e) => (e as num).toDouble().clamp(-12.0, 12.0)).toList();
    }
    return List<double>.filled(equalizerFrequencies.length, 0.0);
  }

  Future<void> setEqualizerBands(List<double> bands,
      {String preset = 'Custom'}) async {
    final clamped = bands
        .take(equalizerFrequencies.length)
        .map((e) => e.clamp(-12.0, 12.0))
        .toList();
    while (clamped.length < equalizerFrequencies.length) {
      clamped.add(0.0);
    }
    await _box.put(_keyEqualizerBands, clamped);
    await _box.put(_keyEqualizerPreset, preset);
    notifyListeners();
  }

  Future<void> applyEqualizerPreset(String presetName) async {
    final values = equalizerPresets[presetName];
    if (values == null) return;
    await setEqualizerBands(values, preset: presetName);
  }

  // ========== PODCAST SKIP INTERVALS ==========

  int get podcastForwardSeconds =>
      (_box.get(_keyPodcastForwardSeconds, defaultValue: 30) as num?)
          ?.toInt()
          .clamp(5, 120) ??
      30;

  Future<void> setPodcastForwardSeconds(int seconds) async {
    await _box.put(_keyPodcastForwardSeconds, seconds.clamp(5, 120));
    notifyListeners();
  }

  int get podcastBackwardSeconds =>
      (_box.get(_keyPodcastBackwardSeconds, defaultValue: 10) as num?)
          ?.toInt()
          .clamp(5, 120) ??
      10;

  Future<void> setPodcastBackwardSeconds(int seconds) async {
    await _box.put(_keyPodcastBackwardSeconds, seconds.clamp(5, 120));
    notifyListeners();
  }

  String? get skippedUpdateVersion =>
      _box.get(_keySkippedUpdateVersion) as String?;

  Future<void> setSkippedUpdateVersion(String? version) async {
    if (version == null || version.isEmpty) {
      await _box.delete(_keySkippedUpdateVersion);
    } else {
      await _box.put(_keySkippedUpdateVersion, version);
    }
    notifyListeners();
  }

  bool get enableDiagnosticLogging =>
      (_box.get(_keyDiagnosticLogging, defaultValue: false) as bool?) ?? false;

  Future<void> setEnableDiagnosticLogging(bool value) async {
    await _box.put(_keyDiagnosticLogging, value);
    notifyListeners();
  }

  bool get discordRpcEnabled =>
      (_box.get(_keyDiscordRpcEnabled, defaultValue: true) as bool?) ?? true;

  Future<void> setDiscordRpcEnabled(bool value) async {
    await _box.put(_keyDiscordRpcEnabled, value);
    notifyListeners();
  }

  bool get discordShowAddonName =>
      (_box.get(_keyDiscordShowAddonName, defaultValue: true) as bool?) ?? true;

  Future<void> setDiscordShowAddonName(bool value) async {
    await _box.put(_keyDiscordShowAddonName, value);
    notifyListeners();
  }

  /// 'bar' (start + end), 'elapsed' (basic start timer), or 'off'.
  String get discordTimerMode =>
      (_box.get(_keyDiscordTimerMode, defaultValue: 'bar') as String?) ?? 'bar';

  Future<void> setDiscordTimerMode(String value) async {
    await _box.put(_keyDiscordTimerMode, value);
    notifyListeners();
  }

  bool get discordShowAlbum =>
      (_box.get(_keyDiscordShowAlbum, defaultValue: true) as bool?) ?? true;

  Future<void> setDiscordShowAlbum(bool value) async {
    await _box.put(_keyDiscordShowAlbum, value);
    notifyListeners();
  }

  bool get discordShowCoverArt =>
      (_box.get(_keyDiscordShowCoverArt, defaultValue: true) as bool?) ?? true;

  Future<void> setDiscordShowCoverArt(bool value) async {
    await _box.put(_keyDiscordShowCoverArt, value);
    notifyListeners();
  }

  bool get discordShowPauseState =>
      (_box.get(_keyDiscordShowPauseState, defaultValue: true) as bool?) ??
      true;

  Future<void> setDiscordShowPauseState(bool value) async {
    await _box.put(_keyDiscordShowPauseState, value);
    notifyListeners();
  }

  bool get discordClearOnPause =>
      (_box.get(_keyDiscordClearOnPause, defaultValue: false) as bool?) ??
      false;

  Future<void> setDiscordClearOnPause(bool value) async {
    await _box.put(_keyDiscordClearOnPause, value);
    notifyListeners();
  }

  bool get discordShowButtons =>
      (_box.get(_keyDiscordShowButtons, defaultValue: true) as bool?) ?? true;

  Future<void> setDiscordShowButtons(bool value) async {
    await _box.put(_keyDiscordShowButtons, value);
    notifyListeners();
  }

  bool get discordTitleArtistOnly =>
      !discordShowAlbum &&
      !discordShowCoverArt &&
      discordTimerMode == 'off' &&
      !discordShowPauseState &&
      !discordShowButtons;

  // ========== Addon Catalog Shelves (Order & Visibility) ==========

  static const List<String> defaultAddonCatalogShelfOrder = [
    'tracks',
    'albums',
    'playlists',
  ];

  List<String> get addonCatalogShelfOrder {
    final raw = _box.get('addon_catalog_shelf_order');
    if (raw is List) {
      final list = raw
          .map((e) => e.toString())
          .where((e) => defaultAddonCatalogShelfOrder.contains(e))
          .toList();
      for (final d in defaultAddonCatalogShelfOrder) {
        if (!list.contains(d)) list.add(d);
      }
      if (list.isNotEmpty) return list;
    }
    return List<String>.from(defaultAddonCatalogShelfOrder);
  }

  Future<void> setAddonCatalogShelfOrder(List<String> order) async {
    await _box.put('addon_catalog_shelf_order', order);
    notifyListeners();
  }

  List<String> get disabledAddonCatalogShelves {
    final raw = _box.get('disabled_addon_catalog_shelves');
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return const [];
  }

  bool isAddonCatalogShelfEnabled(String key) =>
      !disabledAddonCatalogShelves.contains(key);

  Future<void> setAddonCatalogShelfEnabled(String key, bool enabled) async {
    final list = List<String>.from(disabledAddonCatalogShelves);
    if (enabled) {
      list.remove(key);
    } else if (!list.contains(key)) {
      list.add(key);
    }
    await _box.put('disabled_addon_catalog_shelves', list);
    notifyListeners();
  }

  Future<void> setDiscordTitleArtistOnly(bool onlyTitleArtist) async {
    await _box.put(_keyDiscordShowAlbum, !onlyTitleArtist);
    await _box.put(_keyDiscordShowCoverArt, !onlyTitleArtist);
    await _box.put(_keyDiscordTimerMode, onlyTitleArtist ? 'off' : 'bar');
    await _box.put(_keyDiscordShowPauseState, !onlyTitleArtist);
    await _box.put(_keyDiscordShowButtons, !onlyTitleArtist);
    notifyListeners();
  }

  bool get closeToTray =>
      (_box.get(_keyCloseToTray, defaultValue: false) as bool?) ?? false;

  Future<void> setCloseToTray(bool value) async {
    await _box.put(_keyCloseToTray, value);
    notifyListeners();
  }

  String get localeCode {
    final saved = _box.get(_keyLocaleCode) as String?;
    if (saved != null &&
        AppStrings.supportedLanguages.any((l) => l.code == saved)) {
      return saved;
    }
    return AppStrings.resolveDeviceLocaleCode();
  }

  Future<void> setLocaleCode(String code) async {
    await _box.put(_keyLocaleCode, code);
    notifyListeners();
  }

  static const String _keyLibrarySectionOrder = 'librarySectionOrder';
  static const List<String> defaultLibrarySectionOrder = [
    'favourites',
    'playlists',
    'albums',
    'downloads',
    'local_folders',
    'cloud',
    'cache',
  ];

  List<String> get librarySectionOrder {
    final raw = _box.get(_keyLibrarySectionOrder);
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return List<String>.from(defaultLibrarySectionOrder);
  }

  Future<void> setLibrarySectionOrder(List<String> order) async {
    await _box.put(_keyLibrarySectionOrder, order);
    notifyListeners();
  }

  double get playerVolume {
    final raw = _box.get(_keyPlayerVolume);
    if (raw is num) return raw.toDouble().clamp(0.0, 1.0);
    return (PlatformHelper.isAndroid || PlatformHelper.isIOS) ? 1.0 : 0.8;
  }

  Future<void> setPlayerVolume(double volume) async {
    await _box.put(_keyPlayerVolume, volume.clamp(0.0, 1.0));
  }

  bool get onboardingCompleted =>
      (_box.get(_keyOnboardingCompleted, defaultValue: false) as bool?) ??
      false;

  Future<void> setOnboardingCompleted(bool value) async {
    await _box.put(_keyOnboardingCompleted, value);
    notifyListeners();
  }

  bool get discoveryPageEnabled =>
      (_box.get(_keyDiscoveryPageEnabled, defaultValue: false) as bool?) ??
      false;

  Future<void> setDiscoveryPageEnabled(bool value) async {
    await _box.put(_keyDiscoveryPageEnabled, value);
    notifyListeners();
  }

  String get discoveryProvider {
    const fallback = kIsWeb ? 'apple' : 'ytmusic';
    final raw =
        (_box.get(_keyDiscoveryProvider, defaultValue: fallback) as String?) ??
            fallback;
    if (kIsWeb && (raw == 'ytmusic' || raw == 'deezer')) {
      return 'apple';
    }
    return raw;
  }

  Future<void> setDiscoveryProvider(String value) async {
    await _box.put(_keyDiscoveryProvider, value);
    notifyListeners();
  }

  bool get simpleSettingsMode =>
      (_box.get(_keySimpleSettingsMode, defaultValue: false) as bool?) ??
      false;

  Future<void> setSimpleSettingsMode(bool value) async {
    await _box.put(_keySimpleSettingsMode, value);
    notifyListeners();
  }

  /// 0.0 = Auto (scales 2K/4K desktop monitors); >0 = manual scale factor.
  double get uiScale {
    final raw = _box.get(_keyUiScale);
    if (raw is num) return raw.toDouble().clamp(0.0, 2.25);
    return 0.0;
  }

  Future<void> setUiScale(double value) async {
    await _box.put(_keyUiScale, value.clamp(0.0, 2.25));
    notifyListeners();
  }

  /// Whether scrolling down hides the mobile bottom navigation dock, keeping
  /// only the miniplayer visible. Enabled by default.
  bool get hideDockOnScroll =>
      (_box.get(_keyHideDockOnScroll, defaultValue: true) as bool?) ?? true;

  Future<void> setHideDockOnScroll(bool value) async {
    await _box.put(_keyHideDockOnScroll, value);
    notifyListeners();
  }

  /// Whether to detach the Search button from the mobile bottom dock when
  /// Discovery is enabled, floating it above the dock & miniplayer.
  bool get undockSearchButton =>
      (_box.get(_keyUndockSearchButton, defaultValue: false) as bool?) ?? false;

  bool get searchDetachedFromDock => discoveryPageEnabled && undockSearchButton;

  Future<void> setUndockSearchButton(bool value) async {
    await _box.put(_keyUndockSearchButton, value);
    notifyListeners();
  }
}

class CustomFontEntry {
  final String name;
  final String family;
  final String path;

  const CustomFontEntry({
    required this.name,
    required this.family,
    required this.path,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'family': family,
        'path': path,
      };

  factory CustomFontEntry.fromJson(Map<String, dynamic> json) =>
      CustomFontEntry(
        name: (json['name'] as String?) ?? 'Custom Font',
        family: (json['family'] as String?) ?? '',
        path: (json['path'] as String?) ?? '',
      );
}
