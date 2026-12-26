import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/addon_models.dart';
import '../models/models.dart';
import 'settings_service.dart';
import 'user_addon_handler.dart';

/// Built-in Navidrome / Subsonic API addon handler.
///
/// Supports Subsonic REST v1.16.1 + OpenSubsonic extensions (search3, albums,
/// artists, playlists, direct/transcoded audio streaming, cover art, and lyrics).
class SubsonicAddonHandler extends UserAddonHandler {
  static const String addonId = 'com.beatboss.subsonic';
  static const String _apiVersion = '1.16.1';
  static const String _clientName = 'BeatBoss';

  final SettingsService _settings;
  final Dio _dio;
  final math.Random _rng = math.Random.secure();

  SubsonicAddonHandler({
    required SettingsService settingsService,
    Dio? dio,
  })  : _settings = settingsService,
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ));

  String get _serverUrl =>
      (_settings.getAddonSettings(addonId)['serverUrl'] as String? ?? '')
          .trim()
          .replaceAll(RegExp(r'/+$'), '');

  String get _username =>
      (_settings.getAddonSettings(addonId)['username'] as String? ?? '').trim();

  String get _password =>
      _settings.getAddonSecret(addonId, 'password') ??
      (_settings.getAddonSettings(addonId)['password'] as String? ?? '');

  bool get isConfigured =>
      _serverUrl.isNotEmpty && _username.isNotEmpty && _password.isNotEmpty;

  @override
  AddonManifest get manifest => AddonManifest(
        id: addonId,
        name: 'Navidrome (Subsonic)',
        version: '1.0.0',
        description:
            'Connect your Navidrome or Subsonic-compatible music server for search, streaming, albums, artists, playlists, and lyrics.',
        baseUrl: _serverUrl.isNotEmpty ? _serverUrl : null,
        resources: const [
          AddonResource.search,
          AddonResource.stream,
          AddonResource.catalog,
          AddonResource.library,
          AddonResource.lyrics,
          AddonResource.settings,
        ],
        types: const ['track', 'album', 'artist', 'playlist'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        installedAt: DateTime.now(),
        isBuiltIn: false,
        settings: const [
          AddonSettingField(
            key: 'maxBitRate',
            type: 'select',
            label: 'Streaming Bitrate',
            help: 'Raw streams original FLAC/lossless files without transcoding.',
            defaultValue: '0',
            perNetwork: true,
            options: [
              AddonSettingOption(value: '0', label: 'Original (Raw / Lossless)'),
              AddonSettingOption(value: '320', label: '320 kbps'),
              AddonSettingOption(value: '192', label: '192 kbps'),
              AddonSettingOption(value: '128', label: '128 kbps'),
            ],
          ),
        ],
      );

  /// Generates Subsonic salted-MD5 auth query parameters.
  Map<String, String> buildAuthParams({
    String? username,
    String? password,
    String? saltOverride,
  }) {
    final u = (username ?? _username).trim();
    final p = password ?? _password;
    final salt = saltOverride ?? _generateSalt();
    final token = md5.convert(utf8.encode('$p$salt')).toString();
    return {
      'u': u,
      't': token,
      's': salt,
      'v': _apiVersion,
      'c': _clientName,
      'f': 'json',
    };
  }

  String _generateSalt() {
    const chars = 'abcdef0123456789';
    return List.generate(12, (_) => chars[_rng.nextInt(chars.length)]).join();
  }

  static String normalizeServerUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    return s.replaceAll(RegExp(r'/+$'), '');
  }

  /// Tests credentials against `ping.view` and saves them on success.
  Future<void> configureAndTest({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final normalized = normalizeServerUrl(serverUrl);
    if (normalized.isEmpty) {
      throw Exception('Server URL cannot be empty');
    }
    if (username.trim().isEmpty || password.isEmpty) {
      throw Exception('Username and password are required');
    }

    final params = buildAuthParams(username: username, password: password);
    final resp = await _dio.get(
      '$normalized/rest/ping.view',
      queryParameters: params,
    );
    _unwrapResponse(resp.data);

    await _settings.setAddonSetting(addonId, 'serverUrl', normalized);
    await _settings.setAddonSetting(addonId, 'username', username.trim());
    await _settings.setAddonSecret(addonId, 'password', password);
  }

  Future<void> clearConfiguration() async {
    await _settings.setAddonSetting(addonId, 'serverUrl', '');
    await _settings.setAddonSetting(addonId, 'username', '');
    await _settings.setAddonSecret(addonId, 'password', null);
  }

  Map<String, dynamic> _unwrapResponse(dynamic raw) {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) {
      throw Exception('Invalid Subsonic response');
    }
    final root = Map<String, dynamic>.from(decoded);
    final sub = root['subsonic-response'];
    if (sub is! Map) {
      throw Exception('Missing subsonic-response payload');
    }
    final map = Map<String, dynamic>.from(sub);
    if (map['status'] != 'ok') {
      final err = map['error'];
      final msg = (err is Map ? err['message']?.toString() : null) ??
          'Subsonic authentication or server error';
      throw Exception(msg);
    }
    return map;
  }

  Future<Map<String, dynamic>> _get(
    String endpoint, {
    Map<String, dynamic>? query,
  }) async {
    if (!isConfigured) {
      throw Exception('Navidrome/Subsonic server is not configured');
    }
    final params = <String, dynamic>{
      ...buildAuthParams(),
      if (query != null) ...query,
    };
    final resp = await _dio.get(
      '$_serverUrl/rest/$endpoint',
      queryParameters: params,
    );
    return _unwrapResponse(resp.data);
  }

  String? _coverArtUrl(String? coverArtId, {int size = 600}) {
    if (coverArtId == null || coverArtId.isEmpty || !isConfigured) return null;
    final uri = Uri.parse('$_serverUrl/rest/getCoverArt.view').replace(
      queryParameters: {
        ...buildAuthParams(),
        'id': coverArtId,
        'size': size.toString(),
      },
    );
    return uri.toString();
  }

  AddonTrack _mapSong(Map<String, dynamic> s) {
    final id = s['id']?.toString() ?? '';
    final bitDepth = (s['bitDepth'] as num?)?.toInt();
    final sampleRate = (s['samplingRate'] as num?)?.toInt();
    final isHiRes = (bitDepth != null && bitDepth > 16) ||
        (sampleRate != null && sampleRate > 48000);
    return AddonTrack(
      id: id,
      title: s['title']?.toString() ?? 'Unknown Title',
      artist: s['artist']?.toString() ?? 'Unknown Artist',
      album: s['album']?.toString(),
      duration: (s['duration'] as num?)?.toInt(),
      artworkURL: _coverArtUrl(s['coverArt']?.toString() ?? id),
      artistId: s['artistId']?.toString(),
      addonId: addonId,
      hiRes: isHiRes,
      infoText: s['suffix']?.toString().toUpperCase(),
    );
  }

  AddonAlbum _mapAlbum(Map<String, dynamic> a, {List<AddonTrack>? tracks}) {
    final id = a['id']?.toString() ?? '';
    return AddonAlbum(
      id: id,
      title: a['name']?.toString() ?? a['title']?.toString() ?? 'Unknown Album',
      artist: a['artist']?.toString() ?? 'Unknown Artist',
      artworkURL: _coverArtUrl(a['coverArt']?.toString() ?? id),
      trackCount: (a['songCount'] as num?)?.toInt(),
      year: a['year']?.toString(),
      tracks: tracks,
      addonId: addonId,
    );
  }

  AddonArtist _mapArtist(
    Map<String, dynamic> a, {
    List<AddonTrack>? topTracks,
    List<AddonAlbum>? albums,
    String? bio,
    String? imageUrl,
  }) {
    final id = a['id']?.toString() ?? '';
    return AddonArtist(
      id: id,
      name: a['name']?.toString() ?? 'Unknown Artist',
      artworkURL: imageUrl ?? _coverArtUrl(a['coverArt']?.toString() ?? id),
      bio: bio,
      topTracks: topTracks,
      albums: albums,
      addonId: addonId,
    );
  }

  @override
  Future<AddonSearchResult?> search(String query) async {
    if (!isConfigured || query.trim().isEmpty) return null;
    try {
      final res = await _get('search3.view', query: {
        'query': query.trim(),
        'songCount': 25,
        'albumCount': 12,
        'artistCount': 10,
      });
      final s3 = res['searchResult3'];
      if (s3 is! Map) return null;
      final songsRaw = (s3['song'] as List?) ?? const [];
      final albumsRaw = (s3['album'] as List?) ?? const [];
      final artistsRaw = (s3['artist'] as List?) ?? const [];
      return AddonSearchResult(
        tracks: songsRaw
            .whereType<Map>()
            .map((m) => _mapSong(Map<String, dynamic>.from(m)))
            .toList(),
        albums: albumsRaw
            .whereType<Map>()
            .map((m) => _mapAlbum(Map<String, dynamic>.from(m)))
            .toList(),
        artists: artistsRaw
            .whereType<Map>()
            .map((m) => _mapArtist(Map<String, dynamic>.from(m)))
            .toList(),
      );
    } catch (e) {
      print('[Subsonic] search failed: $e');
      return null;
    }
  }

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async {
    if (!isConfigured || trackId.isEmpty) return null;
    try {
      final stored = _settings.getAddonSettings(addonId);
      final maxBitRate = (stored['maxBitRate']?.toString() ?? '0').trim();
      final queryParams = <String, String>{
        ...buildAuthParams(),
        'id': trackId,
        if (maxBitRate != '0' && maxBitRate.isNotEmpty) 'maxBitRate': maxBitRate,
      };
      final streamUri =
          Uri.parse('$_serverUrl/rest/stream.view').replace(queryParameters: queryParams);

      String? format;
      int? bitrate;
      int? bitDepth;
      int? sampleRate;
      String? title;
      String? artist;
      String? album;
      int? duration;
      String? artworkUrl;

      try {
        final meta = await _get('getSong.view', query: {'id': trackId});
        final song = meta['song'];
        if (song is Map) {
          format = song['suffix']?.toString();
          bitrate = (song['bitRate'] as num?)?.toInt();
          bitDepth = (song['bitDepth'] as num?)?.toInt();
          sampleRate = (song['samplingRate'] as num?)?.toInt();
          title = song['title']?.toString();
          artist = song['artist']?.toString();
          album = song['album']?.toString();
          duration = (song['duration'] as num?)?.toInt();
          artworkUrl = _coverArtUrl(song['coverArt']?.toString() ?? trackId);
        }
      } catch (_) {}

      final effectiveBr = maxBitRate != '0' ? int.tryParse(maxBitRate) : bitrate;
      return AddonStreamResult(
        url: streamUri.toString(),
        format: format,
        codec: format,
        quality: effectiveBr != null ? '$effectiveBr kbps' : null,
        bitDepth: bitDepth,
        sampleRate: sampleRate,
        artworkUrl: artworkUrl,
        providerAddonId: addonId,
        resolvedTrack: title != null
            ? AddonTrack(
                id: trackId,
                title: title,
                artist: artist ?? 'Unknown Artist',
                album: album,
                duration: duration,
                artworkURL: artworkUrl,
                addonId: addonId,
              )
            : null,
      );
    } catch (e) {
      print('[Subsonic] getStreamResult failed: $e');
      return null;
    }
  }

  @override
  Future<AddonAlbum?> getAlbumDetail(String albumId) async {
    if (!isConfigured || albumId.isEmpty) return null;
    try {
      final res = await _get('getAlbum.view', query: {'id': albumId});
      final album = res['album'];
      if (album is! Map) return null;
      final albumMap = Map<String, dynamic>.from(album);
      final songs = ((albumMap['song'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapSong(Map<String, dynamic>.from(m)))
          .toList();
      return _mapAlbum(albumMap, tracks: songs);
    } catch (e) {
      print('[Subsonic] getAlbumDetail failed: $e');
      return null;
    }
  }

  @override
  Future<AddonArtist?> getArtistDetail(String artistId) async {
    if (!isConfigured || artistId.isEmpty) return null;
    try {
      final res = await _get('getArtist.view', query: {'id': artistId});
      final artist = res['artist'];
      if (artist is! Map) return null;
      final artistMap = Map<String, dynamic>.from(artist);
      final artistName = artistMap['name']?.toString() ?? '';
      final albums = ((artistMap['album'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapAlbum(Map<String, dynamic>.from(m)))
          .toList();

      String? bio;
      String? imageUrl;
      List<AddonTrack>? topTracks;

      try {
        final infoRes = await _get('getArtistInfo2.view', query: {'id': artistId});
        final info = infoRes['artistInfo2'];
        if (info is Map) {
          bio = info['biography']?.toString();
          imageUrl = info['largeImageUrl']?.toString() ??
              info['mediumImageUrl']?.toString();
        }
      } catch (_) {}

      if (artistName.isNotEmpty) {
        try {
          final topRes = await _get('getTopSongs.view',
              query: {'artist': artistName, 'count': 20});
          final top = topRes['topSongs'];
          if (top is Map && top['song'] is List) {
            topTracks = (top['song'] as List)
                .whereType<Map>()
                .map((m) => _mapSong(Map<String, dynamic>.from(m)))
                .toList();
          }
        } catch (_) {}
      }

      return _mapArtist(
        artistMap,
        topTracks: topTracks,
        albums: albums,
        bio: bio,
        imageUrl: imageUrl,
      );
    } catch (e) {
      print('[Subsonic] getArtistDetail failed: $e');
      return null;
    }
  }

  @override
  Future<AddonPlaylist?> getPlaylistDetail(String playlistId) async {
    if (!isConfigured || playlistId.isEmpty) return null;
    try {
      final res = await _get('getPlaylist.view', query: {'id': playlistId});
      final pl = res['playlist'];
      if (pl is! Map) return null;
      final plMap = Map<String, dynamic>.from(pl);
      final entries = ((plMap['entry'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapSong(Map<String, dynamic>.from(m)))
          .toList();
      return AddonPlaylist(
        id: plMap['id']?.toString() ?? playlistId,
        title: plMap['name']?.toString() ?? 'Playlist',
        creator: plMap['owner']?.toString(),
        artworkURL: _coverArtUrl(plMap['coverArt']?.toString() ?? playlistId),
        trackCount: (plMap['songCount'] as num?)?.toInt() ?? entries.length,
        tracks: entries,
        addonId: addonId,
      );
    } catch (e) {
      print('[Subsonic] getPlaylistDetail failed: $e');
      return null;
    }
  }

  @override
  Future<String?> getLyrics(
    String artist,
    String title, {
    String? album,
    int? duration,
    String? trackId,
  }) async {
    if (!isConfigured) return null;
    if (trackId != null && trackId.isNotEmpty) {
      try {
        final res =
            await _get('getLyricsBySongId.view', query: {'id': trackId});
        final list = res['lyricsList']?['structuredLyrics'];
        if (list is List && list.isNotEmpty && list.first is Map) {
          final first = Map<String, dynamic>.from(list.first as Map);
          final lines = first['line'];
          if (lines is List && lines.isNotEmpty) {
            final synced = first['synced'] == true;
            final buf = StringBuffer();
            for (final l in lines) {
              if (l is! Map) continue;
              final text = l['value']?.toString() ?? '';
              final startMs = (l['start'] as num?)?.toInt();
              if (synced && startMs != null) {
                final mm = (startMs ~/ 60000).toString().padLeft(2, '0');
                final ss = ((startMs % 60000) ~/ 1000).toString().padLeft(2, '0');
                final xx = ((startMs % 1000) ~/ 10).toString().padLeft(2, '0');
                buf.writeln('[$mm:$ss.$xx]$text');
              } else {
                buf.writeln(text);
              }
            }
            final out = buf.toString().trim();
            if (out.isNotEmpty) return out;
          }
        }
      } catch (_) {}
    }

    try {
      final res = await _get('getLyrics.view', query: {
        'artist': artist,
        'title': title,
      });
      final val = res['lyrics']?['value']?.toString().trim();
      if (val != null && val.isNotEmpty) return val;
    } catch (_) {}
    return null;
  }

  @override
  Future<List<MusicLibrary>> getLibraries() async {
    if (!isConfigured) return [];
    try {
      final res = await _get('getPlaylists.view');
      final list = res['playlists']?['playlist'];
      if (list is! List) return [];
      return list.whereType<Map>().map((p) {
        final id = p['id']?.toString() ?? '';
        return MusicLibrary(
          id: id,
          name: p['name']?.toString() ?? 'Playlist',
          trackCount: (p['songCount'] as num?)?.toInt() ?? 0,
        );
      }).toList();
    } catch (e) {
      print('[Subsonic] getLibraries failed: $e');
      return [];
    }
  }

  @override
  Future<List<Track>> getLibraryTracks(String libraryId, {int? limit}) async {
    final detail = await getPlaylistDetail(libraryId);
    final tracks = detail?.tracks ?? const [];
    final mapped = tracks.map((t) => t.toTrack()).toList();
    if (limit != null && mapped.length > limit) {
      return mapped.take(limit).toList();
    }
    return mapped;
  }

  @override
  Future<bool> createLibrary(String name) async {
    if (!isConfigured || name.trim().isEmpty) return false;
    try {
      await _get('createPlaylist.view', query: {'name': name.trim()});
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> deleteLibrary(String libraryId) async {
    if (!isConfigured || libraryId.isEmpty) return false;
    try {
      await _get('deletePlaylist.view', query: {'id': libraryId});
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> addTrackToLibrary(String libraryId, Track track) =>
      addTracksToLibrary(libraryId, [track]);

  @override
  Future<bool> addTracksToLibrary(String libraryId, List<Track> tracks) async {
    if (!isConfigured || tracks.isEmpty) return false;
    try {
      final ids = tracks
          .map((t) => t.addonTrackId ?? t.id)
          .where((id) => id.isNotEmpty)
          .toList();
      if (ids.isEmpty) return false;
      for (final songId in ids) {
        await _get('updatePlaylist.view', query: {
          'playlistId': libraryId,
          'songIdToAdd': songId,
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

