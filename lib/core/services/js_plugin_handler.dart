import 'package:dio/dio.dart';

import '../models/addon_models.dart';
import '../models/models.dart';
import 'js_plugin_engine.dart';
import 'settings_service.dart';
import 'user_addon_handler.dart';

/// Device-side [UserAddonHandler] backed by a sandboxed JS plugin runtime.
///
/// Plugins implement standard async/sync methods on `module.exports` (or global):
/// - `search(query, settings)` -> `{ tracks, albums, artists, playlists }`
/// - `getStream(trackId, settings)` -> `{ url, format, quality, headers, decryptionKey, ... }`
/// - `getAlbum(albumId, settings)` -> `{ id, title, artist, coverUrl, tracks }`
/// - `getArtist(artistId, settings)` -> `{ id, name, imageUrl, topTracks, albums }`
/// - `getPlaylist(playlistId, settings)` -> `{ id, title, coverUrl, tracks }`
/// - `getLyrics({ artist, title, album, duration, trackId }, settings)` -> `string | { lrc }`
/// - `getTrackArtwork(trackId, settings)` -> `string | { url }`
class JsPluginHandler extends UserAddonHandler {
  @override
  final AddonManifest manifest;
  final String code;
  final SettingsService _settings;
  final Dio _dio;
  final Future<String?> Function(String key) _storageGet;
  final Future<void> Function(String key, String value) _storageSet;
  final Future<void> Function(String key) _storageRemove;
  final Future<void> Function() _storageClear;

  JsPluginEngine? _engine;
  Future<void>? _loadingFuture;

  JsPluginHandler({
    required this.manifest,
    required this.code,
    required SettingsService settingsService,
    required Dio dio,
    required Future<String?> Function(String key) storageGet,
    required Future<void> Function(String key, String value) storageSet,
    required Future<void> Function(String key) storageRemove,
    required Future<void> Function() storageClear,
  })  : _settings = settingsService,
        _dio = dio,
        _storageGet = storageGet,
        _storageSet = storageSet,
        _storageRemove = storageRemove,
        _storageClear = storageClear;

  Map<String, dynamic> _currentSettingsMap() {
    final stored = _settings.getAddonSettings(manifest.id);
    final out = <String, dynamic>{};
    for (final field in manifest.settings) {
      out[field.key] = stored[field.key] ?? field.defaultValue;
    }
    for (final e in stored.entries) {
      out.putIfAbsent(e.key, () => e.value);
    }
    return out;
  }

  Future<JsPluginEngine?> _ensureReady() async {
    if (!JsPluginEngine.isSupported) return null;
    if (_engine != null) {
      if (_loadingFuture != null) await _loadingFuture;
      return _engine;
    }
    final engine = JsPluginEngine(
      pluginId: manifest.id,
      dio: _dio,
      settingsProvider: _currentSettingsMap,
      storageGet: _storageGet,
      storageSet: _storageSet,
      storageRemove: _storageRemove,
      storageClear: _storageClear,
    );
    _engine = engine;
    _loadingFuture = engine.load(code);
    try {
      await _loadingFuture;
    } catch (e) {
      _engine?.dispose();
      _engine = null;
      _loadingFuture = null;
      rethrow;
    }
    return _engine;
  }

  Future<dynamic> _call(String fnName, [List<dynamic> args = const []]) async {
    try {
      final engine = await _ensureReady();
      if (engine == null) return null;
      return await engine.callFunction(fnName, [
        ...args,
        _currentSettingsMap(),
      ]);
    } catch (e) {
      print('[JsPlugin:${manifest.id}] $fnName failed: $e');
      return null;
    }
  }

  @override
  Future<AddonSearchResult?> search(String query) async {
    if (!manifest.supportsSearch) return null;
    final res = await _call('search', [query]);
    if (res is! Map) return null;
    return AddonSearchResult.fromJson(
      Map<String, dynamic>.from(res),
      addonId: manifest.id,
    );
  }

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async {
    if (!manifest.supportsStream) return null;
    final res = await _call('getStream', [trackId]);
    if (res is String && res.isNotEmpty) {
      return AddonStreamResult(url: res);
    }
    if (res is! Map) return null;
    final map = Map<String, dynamic>.from(res);
    if ((map['url']?.toString() ?? '').isEmpty) return null;
    return AddonStreamResult.fromJson(map);
  }

  @override
  Future<AddonAlbum?> getAlbumDetail(String albumId) async {
    if (!manifest.supportsCatalog) return null;
    final res = await _call('getAlbum', [albumId]);
    if (res is! Map) return null;
    return AddonAlbum.fromJson(
      Map<String, dynamic>.from(res),
      addonId: manifest.id,
    );
  }

  @override
  Future<AddonArtist?> getArtistDetail(String artistId) async {
    if (!manifest.supportsCatalog) return null;
    final res = await _call('getArtist', [artistId]);
    if (res is! Map) return null;
    return AddonArtist.fromJson(
      Map<String, dynamic>.from(res),
      addonId: manifest.id,
    );
  }

  @override
  Future<AddonPlaylist?> getPlaylistDetail(String playlistId) async {
    if (!manifest.supportsCatalog) return null;
    final res = await _call('getPlaylist', [playlistId]);
    if (res is! Map) return null;
    return AddonPlaylist.fromJson(
      Map<String, dynamic>.from(res),
      addonId: manifest.id,
    );
  }

  @override
  Future<String?> getLyrics(
    String artist,
    String title, {
    String? album,
    int? duration,
    String? trackId,
  }) async {
    if (!manifest.supportsLyrics) return null;
    final res = await _call('getLyrics', [
      {
        'artist': artist,
        'title': title,
        if (album != null) 'album': album,
        if (duration != null) 'duration': duration,
        if (trackId != null) 'trackId': trackId,
      }
    ]);
    if (res is String && res.trim().isNotEmpty) return res;
    if (res is Map) {
      final lrc = res['lrc'] ?? res['syncedLyrics'] ?? res['lyrics'] ?? res['plainLyrics'];
      if (lrc is String && lrc.trim().isNotEmpty) return lrc;
    }
    return null;
  }

  @override
  Future<String?> getTrackArtwork(String trackId) async {
    final res = await _call('getTrackArtwork', [trackId]);
    if (res is String && res.trim().isNotEmpty) return res.trim();
    if (res is Map) {
      return extractArtworkUrl(res);
    }
    return null;
  }

  @override
  Future<List<MusicLibrary>> getLibraries() async {
    if (!manifest.supportsLibrary) return [];
    final res = await _call('getLibraries');
    if (res is! List) return [];
    return res
        .whereType<Map>()
        .map((m) => MusicLibrary.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  @override
  Future<List<Track>> getLibraryTracks(String libraryId, {int? limit}) async {
    if (!manifest.supportsLibrary) return [];
    final res = await _call('getLibraryTracks', [libraryId, limit]);
    if (res is! List) return [];
    return res
        .whereType<Map>()
        .map((m) => AddonTrack.fromJson(
              Map<String, dynamic>.from(m),
              addonId: manifest.id,
            ).toTrack())
        .toList();
  }

  bool _truthy(dynamic res) {
    if (res is bool) return res;
    if (res is Map) return res['ok'] == true || res['success'] == true;
    return false;
  }

  @override
  Future<bool> createLibrary(String name) async {
    if (!manifest.supportsLibrary) return false;
    return _truthy(await _call('createLibrary', [name]));
  }

  @override
  Future<bool> updateLibrary(String libraryId, {required String name}) async {
    if (!manifest.supportsLibrary) return false;
    return _truthy(await _call('updateLibrary', [libraryId, name]));
  }

  @override
  Future<bool> deleteLibrary(String libraryId) async {
    if (!manifest.supportsLibrary) return false;
    return _truthy(await _call('deleteLibrary', [libraryId]));
  }

  @override
  Future<bool> addTracksToLibrary(String libraryId, List<Track> tracks) async {
    if (!manifest.supportsLibrary) return false;
    final payload = tracks.map((t) => t.toJson()).toList();
    return _truthy(await _call('addTracksToLibrary', [libraryId, payload]));
  }

  @override
  Future<bool> addTrackToLibrary(String libraryId, Track track) async {
    if (!manifest.supportsLibrary) return false;
    return _truthy(await _call('addTrackToLibrary', [libraryId, track.toJson()]));
  }

  @override
  Future<bool> removeTrackFromLibrary(String libraryId, String trackId) async {
    if (!manifest.supportsLibrary) return false;
    return _truthy(await _call('removeTrackFromLibrary', [libraryId, trackId]));
  }

  Future<String?> getSettingsHtml(String fieldKey) async {
    final res = await _call('getSettingsHtml', [fieldKey]);
    if (res is String && res.trim().isNotEmpty) return res;
    if (res is Map && res['html'] is String) {
      final h = (res['html'] as String).trim();
      return h.isEmpty ? null : h;
    }
    return null;
  }

  void dispose() {
    _engine?.dispose();
    _engine = null;
    _loadingFuture = null;
  }
}

