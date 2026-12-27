import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';

import '../models/addon_models.dart';
import '../models/models.dart';
import '../recommendations/rec_models.dart';
import '../recommendations/track_matching.dart';
import '../utils/platform_helper.dart';
import 'addon_logo_cache.dart';
import 'settings_service.dart';

import 'js_plugin_service.dart';
import 'user_addon_handler.dart';

/// AddonService - the central addon router for BeatBoss.
///
/// Manages two types of addons:
///   1. Server-based - remote HTTP servers following the Eclipse Music spec.
///      The app fetches /manifest.json then calls /search, /stream/{id}, etc.
///   2. User-based - device-side Dart handlers (UserAddonHandler).
///
/// UI reads from this service via Provider. Audio playback routes through
/// getStreamUrl(). Search routes through search().
class AddonService extends ChangeNotifier {
  final SettingsService _settings;

  // Registered device-side handlers (keyed by addon ID)
  final Map<String, UserAddonHandler> _userHandlers = {};

  // Installed addon manifests (from Hive via SettingsService)
  List<AddonManifest> _installedAddons = [];

  // Currently active addon ID for search
  String? _activeAddonId;

  // Broadcast stream of addon notices (manifest, stream 503/429, etc.)
  final StreamController<({AddonManifest addon, AddonNotice notice})>
      _noticeController = StreamController.broadcast();
  Stream<({AddonManifest addon, AddonNotice notice})> get onNotice =>
      _noticeController.stream;

  final Map<String, DateTime> _recentNotices = {};

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(minutes: 1),
    headers: {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    },
  ));

  static const MethodChannel _networkChannel =
      MethodChannel('com.beatboss.app/network');
  bool _isCellular = false;

  AddonService({required SettingsService settingsService})
      : _settings = settingsService {
    _initNetworkMonitor();
  }

  void _initNetworkMonitor() {
    if (kIsWeb || !PlatformHelper.isAndroid) return;
    try {
      _networkChannel.setMethodCallHandler((call) async {
        if (call.method == 'onNetworkChanged' && call.arguments is bool) {
          _isCellular = call.arguments as bool;
        }
      });
      _networkChannel.invokeMethod<bool>('isCellular').then((val) {
        if (val != null) _isCellular = val;
      }).catchError((_) {});
    } catch (_) {}
  }

  /// Query parameters for declared addon settings (sent verbatim on every request).
  @visibleForTesting
  Map<String, dynamic> settingsQueryFor(AddonManifest manifest,
          {bool? isCellularOverride}) =>
      _settingsQuery(manifest, isCellularOverride: isCellularOverride);

  // ========== Getters ==========

  List<AddonManifest> get installedAddons =>
      List.unmodifiable(_installedAddons);

  bool isAddonEnabled(String addonId) => _settings.isAddonEnabled(addonId);

  Future<void> setAddonEnabled(String addonId, bool enabled) async {
    await _settings.setAddonEnabled(addonId, enabled);
    if (!enabled && _activeAddonId == addonId) {
      final fallback = _installedAddons
          .where((a) =>
              a.id != addonId && isAddonEnabled(a.id) && a.supportsSearch)
          .firstOrNull;
      _activeAddonId = fallback?.id;
      if (_activeAddonId != null) {
        await _settings.setActiveAddonId(_activeAddonId!);
      }
    } else if (enabled && _activeAddonId == null) {
      final target = _getManifest(addonId);
      if (target != null && target.supportsSearch) {
        _activeAddonId = addonId;
        await _settings.setActiveAddonId(addonId);
      }
    }
    notifyListeners();
  }

  String? get activeAddonId => _activeAddonId;

  AddonManifest? get activeAddon {
    if (_activeAddonId != null) {
      final match = _installedAddons
          .where((a) => a.id == _activeAddonId && isAddonEnabled(a.id))
          .firstOrNull;
      if (match != null) return match;
    }
    return _installedAddons.where((a) => isAddonEnabled(a.id)).firstOrNull;
  }

  bool get hasSearchCapableAddon =>
      _installedAddons.any((a) => isAddonEnabled(a.id) && a.supportsSearch);

  String displayNameFor(AddonManifest manifest) =>
      _settings.getAddonDisplayName(manifest.id) ?? manifest.name;

  List<AddonManifest> getAddonsForResource(String resource) {
    return _installedAddons
        .where((a) => a.resources.contains(resource))
        .toList();
  }

  /// Query parameters for declared addon settings (sent verbatim on every request).
  Map<String, dynamic> _settingsQuery(AddonManifest manifest,
      {bool? isCellularOverride}) {
    if (manifest.settings.isEmpty) return const {};
    final stored = _settings.getAddonSettings(manifest.id);
    final useCellular = isCellularOverride ?? _isCellular;
    final onAndroid =
        isCellularOverride != null || (!kIsWeb && PlatformHelper.isAndroid);
    final params = <String, dynamic>{};
    for (final field in manifest.settings) {
      final networkKey = onAndroid
          ? (useCellular ? '${field.key}_cellular' : '${field.key}_wifi')
          : '${field.key}_wifi';
      final val = field.perNetwork
          ? (stored[networkKey] ?? stored[field.key] ?? field.defaultValue)
          : (stored[field.key] ?? field.defaultValue);
      if (val != null) params[field.key] = val.toString();
    }
    return params;
  }

  void _emitNoticeFromData(AddonManifest manifest, dynamic rawData,
      {bool isManifest = false}) {
    if (!manifest.supportsNotifications ||
        !_settings.getAddonNotificationsEnabled(manifest.id)) {
      return;
    }
    final map = _toMap(rawData);
    if (map['notice'] is! Map) return;
    final notice =
        AddonNotice.fromJson(Map<String, dynamic>.from(map['notice'] as Map));
    if (notice.message.isEmpty) return;

    if (isManifest && notice.id != null) {
      if (_settings.hasSeenAddonNoticeId(manifest.id, notice.id!)) return;
      _settings.markAddonNoticeIdSeen(manifest.id, notice.id!);
    } else {
      final dedupeKey = '${manifest.id}:${notice.message}';
      final last = _recentNotices[dedupeKey];
      final now = DateTime.now();
      if (last != null && now.difference(last) < const Duration(seconds: 60)) {
        return;
      }
      _recentNotices[dedupeKey] = now;
    }
    _noticeController.add((addon: manifest, notice: notice));
  }

  // ========== Init ==========

  /// Called at app startup. Loads saved addons and pre-installs built-ins.
  Future<void> initAddons() async {
    _installedAddons = _settings.loadAddons();
    if (kIsWeb) {
      _installedAddons
          .removeWhere((a) => a.isBuiltIn && !_userHandlers.containsKey(a.id));
    }
    _activeAddonId = _settings.getActiveAddonId();

    // Pre-install any registered user handler whose manifest isn't stored yet
    for (final handler in _userHandlers.values) {
      final m = handler.manifest;
      if (!_installedAddons.any((a) => a.id == m.id)) {
        // Only re-install if it hasn't been explicitly removed by the user
        if (!_settings.isBuiltinRemoved(m.id)) {
          _installedAddons.add(m);
        }
      }
    }

    // Auto-select the first enabled search-capable addon if none is active
    // (or if the saved active addon is missing/disabled).
    if (_activeAddonId != null &&
        (!_installedAddons.any((a) => a.id == _activeAddonId) ||
            !isAddonEnabled(_activeAddonId!))) {
      _activeAddonId = null;
    }
    if (_activeAddonId == null) {
      final firstSearch = _installedAddons
          .where((a) => isAddonEnabled(a.id) && a.supportsSearch)
          .firstOrNull;
      if (firstSearch != null) {
        _activeAddonId = firstSearch.id;
        await _settings.setActiveAddonId(firstSearch.id);
      }
    }

    await _settings.saveAddons(_installedAddons);
    unawaited(
      AddonLogoCache.instance.prewarm(
        _installedAddons.map((a) => (id: a.id, icon: a.icon)),
      ),
    );
    notifyListeners();
  }

  // ========== Handler Registration ==========

  /// Built-in addon IDs that cannot be claimed by third-party addons/plugins.
  static const Set<String> reservedBuiltinIds = {
    'com.beatboss.ytmusic',
    'com.beatboss.subsonic',
    'com.beatboss.jellyfin',
    'com.beatboss.lrclib',
    'com.beatboss.megalobiz',
    'local_file',
  };

  /// Register a device-side addon handler. Call this at startup before initAddons().
  void registerUserHandler(String addonId, UserAddonHandler handler) {
    _userHandlers[addonId] = handler;
  }

  UserAddonHandler? getUserAddonHandler(String addonId) =>
      _userHandlers[addonId];

  // ========== Active Addon ==========

  Future<void> setActiveAddon(String addonId) async {
    if (!_installedAddons.any((a) => a.id == addonId)) return;
    _activeAddonId = addonId;
    await _settings.setActiveAddonId(addonId);
    notifyListeners();
  }

  Future<void> reorderAddons(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _installedAddons.length) return;
    if (newIndex < 0 || newIndex > _installedAddons.length) return;

    final item = _installedAddons.removeAt(oldIndex);
    _installedAddons.insert(newIndex, item);

    await _settings.saveAddons(_installedAddons);
    unawaited(
      AddonLogoCache.instance.prewarm(
        _installedAddons.map((a) => (id: a.id, icon: a.icon)),
      ),
    );
    notifyListeners();
  }

  // ========== Install / Uninstall ==========

  /// Install an addon by URL. Fetches the manifest, validates it, and stores.
  /// Returns the installed manifest on success or throws on error.
  Future<AddonManifest> installAddon(String url) async {
    // Normalize URL
    final baseUrl = _normalizeBaseUrl(url);
    final manifestUrl = _endpointUrl(baseUrl, '/manifest.json');

    // Fetch manifest
    final response = await _dio.get(manifestUrl);
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('Failed to fetch manifest from $manifestUrl');
    }

    Map<String, dynamic> data = _toMap(response.data);
    if (data.isEmpty) {
      throw Exception(
          'Failed to parse manifest: Invalid format or empty response');
    }

    // Validate required fields
    final id = data['id']?.toString();
    final name = data['name']?.toString();
    final version = data['version']?.toString();
    final resources = data['resources'];

    if (id == null || id.isEmpty)
      throw Exception('Manifest missing required field: id');
    if (reservedBuiltinIds.contains(id)) {
      throw Exception('Addon ID "$id" is reserved for a built-in service');
    }
    if (name == null || name.isEmpty)
      throw Exception('Manifest missing required field: name');
    if (version == null)
      throw Exception('Manifest missing required field: version');
    if (resources == null)
      throw Exception('Manifest missing required field: resources');

    // Check for duplicate
    if (_installedAddons.any((a) => a.id == id)) {
      throw Exception('Addon "$name" is already installed');
    }

    final manifest = AddonManifest.fromEclipseJson(data, baseUrl: baseUrl);

    await AddonLogoCache.instance.invalidate(manifest.id);
    _installedAddons.add(manifest);
    await _settings.saveAddons(_installedAddons);
    _emitNoticeFromData(manifest, data, isManifest: true);

    // Auto-activate if first search-capable addon
    if (_activeAddonId == null && manifest.supportsSearch) {
      _activeAddonId = manifest.id;
      await _settings.setActiveAddonId(manifest.id);
    }

    notifyListeners();
    return manifest;
  }

  /// Re-fetch and reinstall an existing addon's manifest in place (preserving
  /// its priority order and user settings).
  Future<AddonManifest> reloadAddon(String addonId) async {
    final index = _installedAddons.indexWhere((a) => a.id == addonId);
    if (index < 0) throw Exception('Addon not found');
    final existing = _installedAddons[index];
    await AddonLogoCache.instance.invalidate(addonId);

    if (existing.addonType == AddonType.user) {
      final handler = _userHandlers[addonId];
      if (handler == null) return existing;
      final fresh = handler.manifest;
      _installedAddons[index] = fresh;
      await _settings.saveAddons(_installedAddons);
      notifyListeners();
      return fresh;
    }

    final baseUrl = existing.baseUrl;
    if (baseUrl == null || baseUrl.isEmpty) {
      throw Exception('Addon has no URL to reload');
    }

    final manifestUrl = _endpointUrl(baseUrl, '/manifest.json');
    final response = await _dio.get(manifestUrl);
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('Failed to fetch manifest from $manifestUrl');
    }

    final data = _toMap(response.data);
    if (data.isEmpty) {
      throw Exception(
          'Failed to parse manifest: Invalid format or empty response');
    }

    final fresh = AddonManifest.fromEclipseJson(data, baseUrl: baseUrl);
    _installedAddons[index] = fresh;
    await _settings.saveAddons(_installedAddons);
    _emitNoticeFromData(fresh, data, isManifest: true);
    notifyListeners();
    return fresh;
  }

  /// Preview a manifest from a URL without installing it.
  Future<AddonManifest> previewManifest(String url) async {
    final baseUrl = _normalizeBaseUrl(url);
    final manifestUrl = _endpointUrl(baseUrl, '/manifest.json');

    final response = await _dio.get(manifestUrl);
    if (response.statusCode != 200 || response.data == null) {
      throw Exception('Could not reach $manifestUrl');
    }

    Map<String, dynamic> data = _toMap(response.data);
    if (data.isEmpty) {
      throw Exception('Could not parse manifest data');
    }

    return AddonManifest.fromEclipseJson(data, baseUrl: baseUrl);
  }

  Future<AddonManifest> installUserAddon(UserAddonHandler handler) async {
    final manifest = handler.manifest;
    _userHandlers[manifest.id] = handler;
    _installedAddons.removeWhere((a) => a.id == manifest.id);
    _installedAddons.add(manifest);
    await _settings.saveAddons(_installedAddons);
    if (_activeAddonId == null && manifest.supportsSearch) {
      _activeAddonId = manifest.id;
      await _settings.setActiveAddonId(manifest.id);
    }
    notifyListeners();
    return manifest;
  }

  Future<void> uninstallAddon(String addonId) async {
    final addon = _installedAddons.firstWhere(
      (a) => a.id == addonId,
      orElse: () => throw Exception('Addon not found'),
    );

    if (addon.isBuiltIn) {
      await _settings.markBuiltinRemoved(addonId);
    }

    _installedAddons.removeWhere((a) => a.id == addonId);
    _userHandlers.remove(addonId);
    await AddonLogoCache.instance.invalidate(addonId);
    await JsPluginService.instance.onAddonUninstalled(addonId);
    if (addonId == 'com.beatboss.subsonic' ||
        addonId == 'com.beatboss.jellyfin') {
      await _settings.setAddonSetting(addonId, 'serverUrl', '');
      await _settings.setAddonSetting(addonId, 'password', '');
      await _settings.setAddonSetting(addonId, 'accessToken', '');
    }
    await _settings.saveAddons(_installedAddons);

    if (_activeAddonId == addonId) {
      _activeAddonId =
          _installedAddons.isNotEmpty ? _installedAddons.first.id : null;
      if (_activeAddonId != null) {
        await _settings.setActiveAddonId(_activeAddonId!);
      }
    }

    notifyListeners();
  }

  // ========== Search ==========

  /// Search using the specified addon (defaults to active addon).
  Future<AddonSearchResult?> search(String query,
      {String? addonId, int? limit}) async {
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;

    final manifest = _installedAddons.firstWhere(
      (a) => a.id == id,
      orElse: () => throw Exception('Addon $id not found'),
    );
    if (!isAddonEnabled(manifest.id)) return null;

    if (manifest.addonType == AddonType.user) {
      return _userHandlers[id]
          ?.search(query); // User handlers handle limit internally if they want
    } else {
      return _serverSearch(manifest, query, limit: limit);
    }
  }

  Future<AddonSearchResult?> _serverSearch(AddonManifest manifest, String query,
      {int? limit}) async {
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/search'),
        queryParameters: {
          ..._settingsQuery(manifest),
          'q': query,
          if (limit != null) 'limit': limit,
        },
      );
      if (response.statusCode == 200 && response.data != null) {
        _emitNoticeFromData(manifest, response.data);
        final data = _toMap(response.data);
        if (data.isNotEmpty) {
          return AddonSearchResult.fromJson(data, addonId: manifest.id);
        }
      }
    } on DioException catch (e) {
      if (e.response?.data != null) {
        _emitNoticeFromData(manifest, e.response!.data);
      }
      print('[AddonService] Server search error for ${manifest.id}: $e');
    } catch (e) {
      print('[AddonService] Server search error for ${manifest.id}: $e');
    }
    return null;
  }

  // ========== ISRC & Exact Resolve ==========

  bool supportsIsrcFor([String? addonId]) {
    final id = addonId ?? _activeAddonId;
    if (id == null) return false;
    final manifest = _getManifest(id);
    return manifest != null &&
        isAddonEnabled(manifest.id) &&
        manifest.addonType == AddonType.server &&
        manifest.supportsIsrc;
  }

  bool supportsResolveFor([String? addonId]) {
    final id = addonId ?? _activeAddonId;
    if (id == null) return false;
    final manifest = _getManifest(id);
    return manifest != null &&
        isAddonEnabled(manifest.id) &&
        manifest.addonType == AddonType.server &&
        manifest.supportsResolve;
  }

  /// Calls GET /resolve-isrc?isrc={isrc} on [addonId] (or active addon).
  /// Returns the addon trackId if found, or null if unsupported / not found.
  /// Resolves an ISRC on [addonId] (or active addon) via `GET /resolve-isrc?isrc=...`.
  /// Returns full [AddonTrack] metadata when the addon provides it, or an
  /// [AddonTrack] with only [id] populated when the addon returns just `trackId`.
  Future<AddonTrack?> resolveIsrcTrack(String isrc, {String? addonId}) async {
    final clean = isrc.trim();
    if (clean.isEmpty) return null;
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;
    final manifest = _getManifest(id);
    if (manifest == null ||
        !isAddonEnabled(manifest.id) ||
        manifest.addonType != AddonType.server ||
        !manifest.supportsIsrc) {
      return null;
    }
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/resolve-isrc'),
        queryParameters: {
          ..._settingsQuery(manifest),
          'isrc': clean,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (response.data != null) _emitNoticeFromData(manifest, response.data);
      if (response.statusCode == 200 && response.data != null) {
        final data = _toMap(response.data);
        final rawTrack = data['track'] is Map
            ? Map<String, dynamic>.from(data['track'] as Map)
            : (data['tracks'] is List &&
                    (data['tracks'] as List).isNotEmpty &&
                    (data['tracks'] as List).first is Map)
                ? Map<String, dynamic>.from(
                    (data['tracks'] as List).first as Map)
                : data;
        final trackId =
            (rawTrack['id'] ?? rawTrack['trackId'])?.toString().trim();
        if (trackId == null || trackId.isEmpty) return null;
        if (rawTrack['title'] != null) {
          return AddonTrack.fromJson(
            {...rawTrack, 'id': trackId, 'isrc': rawTrack['isrc'] ?? clean},
            addonId: manifest.id,
          );
        }
        return AddonTrack(
          id: trackId,
          title: '',
          artist: '',
          album: (rawTrack['album'] ?? rawTrack['albumTitle'])?.toString(),
          artworkURL: extractArtworkUrl(rawTrack),
          isrc: clean,
          addonId: manifest.id,
        );
      }
    } catch (e) {
      print('[AddonService] resolve-isrc error for ${manifest.id}: $e');
    }
    return null;
  }

  /// Resolves an ISRC to a track ID on [addonId] (or active addon).
  Future<String?> resolveIsrc(String isrc, {String? addonId}) async {
    final track = await resolveIsrcTrack(isrc, addonId: addonId);
    return track?.id;
  }

  /// Calls GET /resolve on [addonId] (or active addon) if it declares "resolve".
  /// Returns `(handled: true, track: ...)` when the addon implements /resolve
  /// (even when track is null because the addon confirmed it doesn't have it).
  Future<({bool handled, AddonTrack? track})> resolveTrack(
    RecTrack rec, {
    String? addonId,
  }) async {
    final id = addonId ?? _activeAddonId;
    if (id == null) return (handled: false, track: null);
    final manifest = _getManifest(id);
    if (manifest == null ||
        !isAddonEnabled(manifest.id) ||
        manifest.addonType != AddonType.server ||
        !manifest.supportsResolve) {
      return (handled: false, track: null);
    }
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/resolve'),
        queryParameters: {
          ..._settingsQuery(manifest),
          if (rec.isrc != null && rec.isrc!.isNotEmpty) 'isrc': rec.isrc,
          'title': rec.title,
          'artist': rec.artist,
          if (rec.durationMs != null) 'durationMs': rec.durationMs,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (response.data != null) _emitNoticeFromData(manifest, response.data);
      if (response.statusCode == 200 && response.data != null) {
        final data = _toMap(response.data);
        final item = data['item'] ?? data['track'];
        if (item is Map) {
          return (
            handled: true,
            track: AddonTrack.fromJson(
              Map<String, dynamic>.from(item),
              addonId: manifest.id,
            ),
          );
        }
        if ((data['id'] ?? data['trackId']) != null) {
          final trackId = (data['id'] ?? data['trackId']).toString();
          return (
            handled: true,
            track: AddonTrack.fromJson(
              {...data, 'id': trackId},
              addonId: manifest.id,
            ),
          );
        }
        return (handled: true, track: null);
      }
    } catch (e) {
      print('[AddonService] resolve error for ${manifest.id}: $e');
    }
    return (handled: false, track: null);
  }

  // ========== Stream Resolution ==========

  /// Resolve a playable URL for a track. Checks pre-resolved streamURL first.
  Future<String?> getStreamUrl(
    String trackId, {
    String? addonId,
    String? preResolvedUrl,
    String? isrc,
    String? title,
    String? artist,
  }) async {
    // If the track already has a direct URL (Eclipse spec optional field), use it
    if (preResolvedUrl != null && preResolvedUrl.isNotEmpty) {
      return preResolvedUrl;
    }

    final result = await getStreamResult(
      trackId,
      addonId: addonId,
      isrc: isrc,
      title: title,
      artist: artist,
    );
    return result?.url;
  }

  /// Resolve a full stream result (url + metadata) for a track.
  /// When [isrc] is provided, fallback addons that support ISRC lookup resolve
  /// by ISRC before attempting to stream.
  Future<AddonStreamResult?> getStreamResult(
    String trackId, {
    String? addonId,
    String? isrc,
    String? title,
    String? artist,
    Set<String>? excludeAddonIds,
  }) async {
    final isImported = addonId == 'imported' || trackId.startsWith('imp_');
    final isMetadataOnly = trackId.startsWith('rec:');
    final isDiscovery = addonId != null && addonId.startsWith('discovery:');
    final needsResolve = isImported || isMetadataOnly || isDiscovery;
    final excluded = excludeAddonIds ?? const <String>{};

    // 1. If explicit addon provided (and not unresolved), try it first
    if (addonId != null && !needsResolve && !excluded.contains(addonId)) {
      final manifest = _getManifest(addonId);
      if (manifest != null &&
          isAddonEnabled(manifest.id) &&
          manifest.supportsStream) {
        final res = await _tryStreamResult(manifest, trackId);
        if (res != null) return res;
      }
    }

    // 2. Otherwise try active addon first, then iterate top-to-bottom by hierarchy
    final activeId = _activeAddonId;
    final orderedAddons = [
      if (activeId != null)
        ..._installedAddons.where((m) => m.id == activeId),
      ..._installedAddons.where((m) => m.id != activeId),
    ];
    for (final manifest in orderedAddons) {
      if (excluded.contains(manifest.id)) continue;
      if (addonId != null && !needsResolve && manifest.id == addonId) continue;
      if (isAddonEnabled(manifest.id) && manifest.supportsStream) {
        var targetId = trackId;
        AddonTrack? resolvedTrack;
        final directYtmDiscovery = isDiscovery &&
            addonId == 'discovery:ytmusic' &&
            manifest.id == 'com.beatboss.ytmusic' &&
            trackId.isNotEmpty;
        if ((addonId != null || isImported || isMetadataOnly) &&
            !directYtmDiscovery) {
          resolvedTrack = await _resolveFallbackTrack(
            manifest,
            isrc: isrc,
            title: title,
            artist: artist,
          );
          if (resolvedTrack == null || resolvedTrack.id.isEmpty) continue;
          targetId = resolvedTrack.id;
        }
        final res = await _tryStreamResult(manifest, targetId);
        if (res != null) {
          return resolvedTrack != null
              ? res.withResolvedTrack(resolvedTrack)
              : res;
        }
      }
    }

    return null;
  }

  /// Fetch cover artwork URL for [trackId] on a user addon when supported.
  Future<String?> getTrackArtwork(String trackId, {String? addonId}) async {
    final cleanId = trackId.trim();
    if (cleanId.isEmpty) return null;
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;
    final manifest = _getManifest(id);
    if (manifest == null || !isAddonEnabled(manifest.id)) return null;
    return _userHandlers[manifest.id]?.getTrackArtwork(cleanId);
  }

  /// Resolves track metadata (including cover art and addon track ID) from
  /// enabled addons without requesting an audio stream URL.
  Future<AddonTrack?> resolveTrackMetadata({
    String? isrc,
    String? title,
    String? artist,
    String? preferredAddonId,
  }) async {
    final ordered = <AddonManifest>[
      if (preferredAddonId != null)
        ..._installedAddons.where((a) => a.id == preferredAddonId),
      ..._installedAddons.where((a) => a.id != preferredAddonId),
    ];
    AddonTrack? firstResolved;
    for (final manifest in ordered) {
      if (!isAddonEnabled(manifest.id)) continue;
      final resolved = await _resolveFallbackTrack(
        manifest,
        isrc: isrc,
        title: title,
        artist: artist,
      );
      if (resolved == null || resolved.id.isEmpty) continue;
      final rawArt = resolved.artworkURL?.trim() ?? '';
      if (rawArt.isEmpty || rawArt.contains('i.ytimg.com')) {
        final art =
            await _userHandlers[manifest.id]?.getTrackArtwork(resolved.id);
        if (art != null && art.isNotEmpty) {
          return AddonTrack(
            id: resolved.id,
            title: resolved.title,
            artist: resolved.artist,
            album: resolved.album,
            duration: resolved.duration,
            artworkURL: art,
            isrc: resolved.isrc,
            format: resolved.format,
            streamURL: resolved.streamURL,
            artistId: resolved.artistId,
            addonId: resolved.addonId,
            infoText: resolved.infoText,
            explicit: resolved.explicit,
            hiRes: resolved.hiRes,
            isPodcast: resolved.isPodcast,
          );
        }
      }
      if (rawArt.isNotEmpty) return resolved;
      firstResolved ??= resolved;
    }
    return firstResolved;
  }

  /// Resolves a foreign track onto [manifest] using ISRC -> /resolve -> search,
  /// never reusing another addon's trackId.
  Future<AddonTrack?> _resolveFallbackTrack(
    AddonManifest manifest, {
    String? isrc,
    String? title,
    String? artist,
  }) async {
    if (isrc != null && isrc.trim().isNotEmpty && manifest.supportsIsrc) {
      final byIsrc = await resolveIsrcTrack(isrc, addonId: manifest.id);
      if (byIsrc != null && byIsrc.id.isNotEmpty) return byIsrc;
    }

    final cleanTitle = title?.trim() ?? '';
    if (cleanTitle.isEmpty) return null;

    if (manifest.supportsResolve) {
      final hit = await resolveTrack(
        RecTrack(title: cleanTitle, artist: artist?.trim() ?? '', isrc: isrc),
        addonId: manifest.id,
      );
      if (hit.handled) return hit.track;
    }

    if (manifest.supportsSearch) {
      final cleanArtist = artist?.trim() ?? '';
      final strippedTitle = cleanTitleForLookup(cleanTitle, [cleanArtist]);
      final mainArtist = primaryArtist(cleanArtist);
      final targetRec = RecTrack(
        title: cleanTitle,
        artist: cleanArtist,
        isrc: isrc,
      );

      final queries = <String>[
        if (strippedTitle.isNotEmpty)
          '${mainArtist.isNotEmpty ? '$mainArtist ' : ''}$strippedTitle'.trim(),
        '${cleanArtist.isNotEmpty ? '$cleanArtist ' : ''}$cleanTitle'.trim(),
      ];
      final tried = <String>{};

      AddonTrack? bestOverall;
      var bestScore = 0.0;

      for (final q in queries) {
        if (q.isEmpty || !tried.add(q.toLowerCase())) continue;
        final res = await search(q, addonId: manifest.id, limit: 8);
        if (res == null || res.tracks.isEmpty) continue;

        for (final candidate in res.tracks) {
          final score = scoreMatch(
            targetRec,
            candidate.title,
            candidate.artist,
            candidateIsrc: candidate.isrc,
          );
          if (score > bestScore) {
            bestScore = score;
            bestOverall = candidate;
          }
        }
        if (bestOverall != null && bestScore >= kMatchThreshold) {
          return bestOverall;
        }
      }

      if (bestOverall != null &&
          (cleanArtist.isEmpty || bestScore >= kMatchThreshold)) {
        return bestOverall;
      }
      if (cleanArtist.isEmpty && queries.isNotEmpty) {
        final res = await search(queries.first, addonId: manifest.id, limit: 1);
        if (res != null && res.tracks.isNotEmpty) return res.tracks.first;
      }
    }

    return null;
  }

  Future<AddonStreamResult?> _tryStreamResult(
      AddonManifest manifest, String trackId) async {
    final res = manifest.addonType == AddonType.user
        ? await _userHandlers[manifest.id]?.getStreamResult(trackId)
        : await _serverGetStreamResult(manifest, trackId);
    return res?.withProviderAddon(manifest.id);
  }

  Future<AddonStreamResult?> _serverGetStreamResult(
      AddonManifest manifest, String trackId) async {
    const maxAttempts = 4;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final response = await _dio.get(
          _endpointUrl(manifest.baseUrl!, '/stream/$trackId'),
          queryParameters: _settingsQuery(manifest),
          options: Options(
            validateStatus: (s) =>
                s != null && (s == 200 || s == 503 || (s >= 400 && s < 500)),
          ),
        );
        if (response.data != null) _emitNoticeFromData(manifest, response.data);

        if (response.statusCode == 200 && response.data != null) {
          final data = _toMap(response.data);
          return AddonStreamResult.fromJson(data);
        }
        if (response.statusCode == 503 && attempt < maxAttempts - 1) {
          final retryRaw = response.headers.value('retry-after');
          final retrySecs = (int.tryParse(retryRaw ?? '') ?? 5).clamp(1, 30);
          await Future.delayed(Duration(seconds: retrySecs));
          continue;
        }
        return null;
      } catch (e) {
        print(
            '[AddonService] Server stream error for ${manifest.id}/$trackId: $e');
        return null;
      }
    }
    return null;
  }

  // ========== Catalog Endpoints ==========

  /// Fetch catalog (tracks/albums/artists/playlists) to populate the home screen
  Future<AddonSearchResult?> getCatalog({String? addonId}) async {
    for (final manifest in _installedAddons) {
      if (addonId != null && manifest.id != addonId) continue;
      if (!isAddonEnabled(manifest.id)) continue;

      if (manifest.supportsCatalog &&
          manifest.addonType == AddonType.server &&
          manifest.catalogs.isNotEmpty) {
        // Eclipse spec: manifest declares `catalogs` rows -> GET /catalog/{id}?skip=0
        final tracks = <AddonTrack>[];
        final albums = <AddonAlbum>[];
        final artists = <AddonArtist>[];
        final playlists = <AddonPlaylist>[];
        for (final cat in manifest.catalogs) {
          try {
            final response = await _dio.get(
              _endpointUrl(manifest.baseUrl!, '/catalog/${cat.id}'),
              queryParameters: {
                ..._settingsQuery(manifest),
                'skip': 0,
              },
            );
            if (response.statusCode == 200 && response.data != null) {
              _emitNoticeFromData(manifest, response.data);
              final data = _toMap(response.data);
              final items = (data['items'] as List<dynamic>?) ?? const [];
              for (final raw in items.whereType<Map>()) {
                final map = Map<String, dynamic>.from(raw);
                final itemType = map['type']?.toString() ?? cat.type;
                switch (itemType) {
                  case 'album':
                    albums.add(AddonAlbum.fromJson(map, addonId: manifest.id));
                  case 'artist':
                    artists
                        .add(AddonArtist.fromJson(map, addonId: manifest.id));
                  case 'playlist':
                    playlists
                        .add(AddonPlaylist.fromJson(map, addonId: manifest.id));
                  default:
                    tracks.add(AddonTrack.fromJson(map, addonId: manifest.id));
                }
              }
            }
          } catch (e) {
            print(
                '[AddonService] Catalog ${cat.id} error for ${manifest.id}: $e');
          }
        }
        final result = AddonSearchResult(
          tracks: tracks,
          albums: albums,
          artists: artists,
          playlists: playlists,
        );
        if (!result.isEmpty) return result;
      }
    }
    return null;
  }

  Future<AddonAlbum?> getAlbumDetail(String albumId, {String? addonId}) async {
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;
    final manifest = _getManifest(id);
    if (manifest == null) return null;

    if (manifest.addonType == AddonType.user) {
      return _userHandlers[id]?.getAlbumDetail(albumId);
    }
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/album/$albumId'),
        queryParameters: _settingsQuery(manifest),
      );
      if (response.statusCode == 200 && response.data != null) {
        _emitNoticeFromData(manifest, response.data);
        final data = _toMap(response.data);
        final albumData = data['album'] ?? data;
        return AddonAlbum.fromJson(albumData, addonId: id);
      }
    } catch (e) {
      print('[AddonService] Album detail error: $e');
    }
    return null;
  }

  Future<AddonArtist?> getArtistDetail(String artistId,
      {String? addonId}) async {
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;
    final manifest = _getManifest(id);
    if (manifest == null) return null;

    if (manifest.addonType == AddonType.user) {
      return _userHandlers[id]?.getArtistDetail(artistId);
    }
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/artist/$artistId'),
        queryParameters: _settingsQuery(manifest),
      );
      if (response.statusCode == 200 && response.data != null) {
        _emitNoticeFromData(manifest, response.data);
        final data = _toMap(response.data);
        final artistData = data['artist'] ?? data;
        return AddonArtist.fromJson(artistData, addonId: id);
      }
    } catch (e) {
      print('[AddonService] Artist detail error: $e');
    }
    return null;
  }

  Future<AddonPlaylist?> getPlaylistDetail(String playlistId,
      {String? addonId}) async {
    final id = addonId ?? _activeAddonId;
    if (id == null) return null;
    final manifest = _getManifest(id);
    if (manifest == null) return null;

    if (manifest.addonType == AddonType.user) {
      return _userHandlers[id]?.getPlaylistDetail(playlistId);
    }
    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/playlist/$playlistId'),
        queryParameters: _settingsQuery(manifest),
      );
      if (response.statusCode == 200 && response.data != null) {
        _emitNoticeFromData(manifest, response.data);
        final data = _toMap(response.data);
        final playlistData = data['playlist'] ?? data;
        return AddonPlaylist.fromJson(playlistData, addonId: id);
      }
    } catch (e) {
      print('[AddonService] Playlist detail error: $e');
    }
    return null;
  }

  // ========== Lyrics ==========

  /// Fetch lyrics prioritizing the top-to-bottom order of installed addons.
  Future<String?> getLyrics(String artist, String title,
      {String? addonId,
      String? album,
      int? duration,
      String? trackId,
      bool allowFallback = true}) async {
    final syncedRe = RegExp(r'\[\d+:\d+\.?\d*\]');
    String? plainFallback;

    // 1. If explicit addon provided, only try it if enabled AND it supports lyrics.
    if (addonId != null) {
      final explicitManifest = _getManifest(addonId);
      if (explicitManifest != null &&
          isAddonEnabled(addonId) &&
          explicitManifest.supportsLyrics) {
        final lyrics = await _fetchLyricsFromAddon(addonId, artist, title,
            album: album, duration: duration, trackId: trackId);
        if (lyrics != null && lyrics.isNotEmpty) {
          if (syncedRe.hasMatch(lyrics)) return lyrics;
          plainFallback ??= lyrics;
        }
      }
      if (!allowFallback) return plainFallback;
    }

    // 2. Iterate top-to-bottom over installed addons supporting lyrics
    for (final addon in _installedAddons) {
      if (addonId != null && addon.id == addonId) continue;
      if (isAddonEnabled(addon.id) && addon.supportsLyrics) {
        final lyrics = await _fetchLyricsFromAddon(addon.id, artist, title,
            album: album, duration: duration, trackId: trackId);
        if (lyrics != null && lyrics.isNotEmpty) {
          if (syncedRe.hasMatch(lyrics)) return lyrics;
          plainFallback ??= lyrics;
        }
      }
    }

    return plainFallback;
  }

  Future<String?> _fetchLyricsFromAddon(
      String addonId, String artist, String title,
      {String? album, int? duration, String? trackId}) async {
    final manifest = _getManifest(addonId);
    if (manifest == null || !manifest.supportsLyrics) return null;

    final handler = _userHandlers[addonId];
    if (handler != null) {
      return handler.getLyrics(artist, title,
          album: album, duration: duration, trackId: trackId);
    }

    if (manifest.baseUrl == null) return null;

    try {
      final response = await _dio.get(
        _endpointUrl(manifest.baseUrl!, '/lyrics'),
        queryParameters: {'artist': artist, 'title': title},
      );
      if (response.data != null) {
        final data = _toMap(response.data);
        if (data.containsKey('lyrics')) {
          return data['lyrics'].toString();
        }
      }
    } catch (_) {}
    return null;
  }

  // ========== Library (BeatBoss Specific Sync) ==========

  /// Returns true if ANY installed addon supports library sync.
  bool get supportsLibrary => _installedAddons.any((a) => a.supportsLibrary);

  /// Alias for supportsLibrary to match AddonManifest property name
  bool get supportsSync => supportsLibrary;

  /// Find the best addon manifest to use for library operations.
  /// Prioritizes dedicated sync addons (tagged with 'library') over general
  /// streaming addons (using 'catalog').
  AddonManifest? _getLibraryManifest() {
    // 1. Highest priority: Any addon with the dedicated 'library' resource
    try {
      return _installedAddons.firstWhere((a) => a.supportsSync);
    } catch (_) {}

    // 2. Fallback: The active addon if it supports Catalog (clips/albums)
    final active = activeAddon;
    if (active != null && active.supportsCatalog) {
      return active;
    }

    // 3. Final fallback: First available addon with Catalog support
    try {
      return _installedAddons.firstWhere((a) => a.supportsCatalog);
    } catch (_) {
      return null;
    }
  }

  String? get libraryAddonName => _getLibraryManifest()?.name;

  Future<List<MusicLibrary>> getLibraries() async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return [];

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]?.getLibraries() ?? [];
    } else {
      return _serverGetLibraries(manifest);
    }
  }

  Future<List<MusicLibrary>> _serverGetLibraries(AddonManifest manifest) async {
    try {
      final response =
          await _dio.get(_endpointUrl(manifest.baseUrl!, '/libraries'));
      if (response.statusCode == 200 && response.data != null) {
        if (response.data is List) {
          final List<dynamic> list = response.data;
          return list.map((l) => MusicLibrary.fromJson(l)).toList();
        } else if (response.data is String &&
            response.data.trim().startsWith('[')) {
          try {
            final List<dynamic> list = jsonDecode(response.data);
            return list.map((l) => MusicLibrary.fromJson(l)).toList();
          } catch (_) {}
        }
      }
    } catch (e) {
      print('[AddonService] Server getLibraries error for ${manifest.id}: $e');
    }
    return [];
  }

  Future<List<Track>> getLibraryTracks(String libraryId, {int? limit}) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return [];

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]
              ?.getLibraryTracks(libraryId, limit: limit) ??
          [];
    } else {
      return _serverGetLibraryTracks(manifest, libraryId, limit: limit);
    }
  }

  Future<List<Track>> _serverGetLibraryTracks(
      AddonManifest manifest, String libraryId,
      {int? limit}) async {
    try {
      final response = await _dio
          .get(_endpointUrl(manifest.baseUrl!, '/libraries/$libraryId'));
      if (response.statusCode == 200 && response.data != null) {
        if (response.data is List) {
          final List<dynamic> list = response.data;
          return list.map((t) => Track.fromJson(t)).toList();
        } else if (response.data is String &&
            response.data.trim().startsWith('[')) {
          try {
            final List<dynamic> list = jsonDecode(response.data);
            return list.map((t) => Track.fromJson(t)).toList();
          } catch (_) {}
        }
      }
    } catch (e) {
      print(
          '[AddonService] Server getLibraryTracks error for ${manifest.id}: $e');
    }
    return [];
  }

  Future<bool> createLibrary(String name) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return false;

    if (manifest.addonType == AddonType.user) {
      final created =
          await _userHandlers[manifest.id]?.createLibrary(name) ?? false;
      if (created) notifyListeners();
      return created;
    } else {
      try {
        final response = await _dio.post(
          _endpointUrl(manifest.baseUrl!, '/libraries'),
          data: {'name': name},
        );
        final created =
            response.statusCode == 200 || response.statusCode == 201;
        if (created) notifyListeners();
        return created;
      } catch (e) {
        print(
            '[AddonService] Server createLibrary error for ${manifest.id}: $e');
        return false;
      }
    }
  }

  Future<bool> updateLibrary(String libraryId, {required String name}) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return false;

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]
              ?.updateLibrary(libraryId, name: name) ??
          false;
    } else {
      try {
        final response = await _dio.post(
          _endpointUrl(manifest.baseUrl!, '/libraries/$libraryId/update'),
          data: {'name': name},
        );
        return response.statusCode == 200;
      } catch (e) {
        print(
            '[AddonService] Server updateLibrary error for ${manifest.id}: $e');
        return false;
      }
    }
  }

  Future<bool> deleteLibrary(String libraryId) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return false;

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]?.deleteLibrary(libraryId) ??
          false;
    } else {
      try {
        final response = await _dio
            .delete(_endpointUrl(manifest.baseUrl!, '/libraries/$libraryId'));
        return response.statusCode == 200;
      } catch (e) {
        print(
            '[AddonService] Server deleteLibrary error for ${manifest.id}: $e');
        return false;
      }
    }
  }

  Future<bool> addTracksToLibrary(String libraryId, List<Track> tracks) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return false;

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]
              ?.addTracksToLibrary(libraryId, tracks) ??
          false;
    } else {
      try {
        final response = await _dio.post(
          _endpointUrl(manifest.baseUrl!, '/libraries/$libraryId/sync'),
          data: {'tracks': tracks.map((t) => t.toJson()).toList()},
        );
        return response.statusCode == 200;
      } catch (e) {
        print('[AddonService] Server sync error for ${manifest.id}: $e');
        return false;
      }
    }
  }

  Future<bool> removeTrackFromLibrary(String libraryId, String trackId) async {
    final manifest = _getLibraryManifest();
    if (manifest == null) return false;

    if (manifest.addonType == AddonType.user) {
      return await _userHandlers[manifest.id]
              ?.removeTrackFromLibrary(libraryId, trackId) ??
          false;
    } else {
      try {
        final response = await _dio.post(
          _endpointUrl(manifest.baseUrl!, '/libraries/$libraryId/remove'),
          data: {'trackId': trackId},
        );
        return response.statusCode == 200;
      } catch (e) {
        if (e is DioException && e.response?.statusCode == 404) {
          // If 404, the track might not be on the server anyway, consider it "removed" success
          return true;
        }
        print('[AddonService] Server removeTrack error for ${manifest.id}: $e');
        return false;
      }
    }
  }

  void syncFavouritesCloud(Track track, bool isAdding) async {
    try {
      if (isAdding) {
        await addTracksToLibrary('1', [track]);
      } else {
        await removeTrackFromLibrary('1', track.id);
      }
      print(
          '[AddonService] Auto-sync favourite successful: ${track.title} (${isAdding ? 'Added' : 'Removed'})');
    } catch (e) {
      print('[AddonService] Auto-sync favourite failed: $e');
    }
  }

  /// System-protected libraries that cannot be renamed or deleted
  bool isSystemLibrary(String name) {
    final n = name.toLowerCase().trim();
    return n == 'favourites' ||
        n == 'favorites' ||
        n == 'liked songs' ||
        n == 'liked';
  }

  // ========== Helpers ==========

  AddonManifest? _getManifest(String addonId) {
    try {
      return _installedAddons.firstWhere((a) => a.id == addonId);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _toMap(dynamic data) {
    try {
      if (data is Map) return Map<String, dynamic>.from(data);
      if (data is String && data.trim().startsWith('{')) {
        return jsonDecode(data);
      }
    } catch (e) {
      print('[AddonService] JSON decode error: $e');
    }
    return {};
  }

  /// Normalize a URL to a clean base (strips /manifest.json and trailing slash,
  /// preserving any query parameters such as ?sources=tidal).
  String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) {
      var path = uri.path;
      if (path.endsWith('/manifest.json')) {
        path = path.substring(0, path.length - '/manifest.json'.length);
      }
      if (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      return uri
          .replace(
            path: path,
            query: uri.hasQuery ? uri.query : null,
          )
          .toString();
    }
    var u = trimmed;
    if (u.endsWith('/manifest.json')) {
      u = u.substring(0, u.length - '/manifest.json'.length);
    }
    if (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  /// Appends [endpointPath] to [baseUrl] while keeping any base query parameters
  /// intact (e.g. `?sources=tidal`).
  String _endpointUrl(String baseUrl, String endpointPath) {
    final suffix =
        endpointPath.startsWith('/') ? endpointPath : '/$endpointPath';
    final base = Uri.tryParse(baseUrl);
    if (base == null || !base.hasScheme) return '$baseUrl$suffix';
    final cleanBasePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base
        .replace(
          path: '$cleanBasePath$suffix',
          query: base.hasQuery ? base.query : null,
        )
        .toString();
  }
}
