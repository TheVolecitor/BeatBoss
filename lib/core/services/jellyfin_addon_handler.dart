import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/addon_models.dart';
import '../models/models.dart';
import 'settings_service.dart';
import 'user_addon_handler.dart';

/// Built-in Jellyfin music server addon handler.
///
/// Supports authentication, search (Audio, MusicAlbum, MusicArtist, Playlist),
/// album/artist/playlist detail pages, raw/universal streaming, synced lyrics,
/// and cloud playlists.
class JellyfinAddonHandler extends UserAddonHandler {
  static const String addonId = 'com.beatboss.jellyfin';
  static const String _authHeader =
      'MediaBrowser Client="BeatBoss", Device="BeatBoss", DeviceId="beatboss-client", Version="2.0.5"';

  final SettingsService _settings;
  final Dio _dio;

  JellyfinAddonHandler({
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

  String get _accessToken =>
      (_settings.getAddonSecret(addonId, 'accessToken') ??
              (_settings.getAddonSettings(addonId)['accessToken'] as String? ??
                  ''))
          .trim();

  String get _userId =>
      (_settings.getAddonSettings(addonId)['userId'] as String? ?? '').trim();

  bool get isConfigured =>
      _serverUrl.isNotEmpty && _accessToken.isNotEmpty && _userId.isNotEmpty;

  @override
  AddonManifest get manifest => AddonManifest(
        id: addonId,
        name: 'Jellyfin',
        version: '1.0.0',
        description:
            'Connect your Jellyfin media server for music search, direct lossless streaming, albums, artists, playlists, and lyrics.',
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
            key: 'maxBitrateKbps',
            type: 'select',
            label: 'Streaming Bitrate',
            help: 'Original plays files directly without Jellyfin transcoding.',
            defaultValue: '0',
            perNetwork: true,
            options: [
              AddonSettingOption(value: '0', label: 'Original (Direct Play)'),
              AddonSettingOption(value: '320', label: '320 kbps'),
              AddonSettingOption(value: '192', label: '192 kbps'),
              AddonSettingOption(value: '128', label: '128 kbps'),
            ],
          ),
        ],
      );

  static String normalizeServerUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    return s.replaceAll(RegExp(r'/+$'), '');
  }

  Map<String, String> _headers({String? token}) {
    final t = token ?? _accessToken;
    return {
      'Accept': 'application/json',
      'X-Emby-Authorization': t.isNotEmpty ? '$_authHeader, Token="$t"' : _authHeader,
    };
  }

  /// Authenticates via `/Users/AuthenticateByName` and stores credentials.
  Future<void> authenticateAndSave({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final normalized = normalizeServerUrl(serverUrl);
    if (normalized.isEmpty) {
      throw Exception('Server URL cannot be empty');
    }
    if (username.trim().isEmpty) {
      throw Exception('Username is required');
    }

    final resp = await _dio.post(
      '$normalized/Users/AuthenticateByName',
      data: {'Username': username.trim(), 'Pw': password},
      options: Options(headers: _headers(token: '')),
    );
    final raw = resp.data is String ? jsonDecode(resp.data as String) : resp.data;
    if (raw is! Map) {
      throw Exception('Invalid Jellyfin authentication response');
    }
    final map = Map<String, dynamic>.from(raw);
    final token = map['AccessToken']?.toString() ?? '';
    final user = map['User'];
    final userId = user is Map ? (user['Id']?.toString() ?? '') : '';
    if (token.isEmpty || userId.isEmpty) {
      throw Exception('Jellyfin login succeeded but returned no token/userId');
    }

    await _settings.setAddonSetting(addonId, 'serverUrl', normalized);
    await _settings.setAddonSetting(addonId, 'username', username.trim());
    await _settings.setAddonSecret(addonId, 'accessToken', token);
    await _settings.setAddonSetting(addonId, 'userId', userId);
  }

  Future<void> clearConfiguration() async {
    await _settings.setAddonSetting(addonId, 'serverUrl', '');
    await _settings.setAddonSetting(addonId, 'username', '');
    await _settings.setAddonSecret(addonId, 'accessToken', null);
    await _settings.setAddonSetting(addonId, 'userId', '');
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (!isConfigured) {
      throw Exception('Jellyfin server is not configured');
    }
    final resp = await _dio.get(
      '$_serverUrl$path',
      queryParameters: query,
      options: Options(headers: _headers()),
    );
    final raw = resp.data is String ? jsonDecode(resp.data as String) : resp.data;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    throw Exception('Unexpected Jellyfin response');
  }

  String? _imageUrl(String? itemId, {int maxWidth = 600}) {
    if (itemId == null || itemId.isEmpty || !isConfigured) return null;
    return '$_serverUrl/Items/$itemId/Images/Primary?maxWidth=$maxWidth&quality=90';
  }

  int? _ticksToSeconds(dynamic ticks) {
    final n = (ticks as num?)?.toInt();
    if (n == null || n <= 0) return null;
    return (n / 10000000).round();
  }

  AddonTrack _mapAudioItem(Map<String, dynamic> item) {
    final id = item['Id']?.toString() ?? '';
    final artists = (item['Artists'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    final artistItems = (item['ArtistItems'] as List?) ?? const [];
    final firstArtistId =
        artistItems.isNotEmpty && artistItems.first is Map
            ? (artistItems.first as Map)['Id']?.toString()
            : null;
    final imgId = (item['ImageTags'] is Map &&
            (item['ImageTags'] as Map).containsKey('Primary'))
        ? id
        : (item['AlbumId']?.toString() ?? id);

    String? codec;
    bool isHiRes = false;
    final sources = item['MediaSources'];
    if (sources is List && sources.isNotEmpty && sources.first is Map) {
      final src = Map<String, dynamic>.from(sources.first as Map);
      codec = src['Container']?.toString().toUpperCase();
      final streams = src['MediaStreams'];
      if (streams is List) {
        for (final st in streams.whereType<Map>()) {
          if (st['Type'] == 'Audio') {
            final bd = (st['BitDepth'] as num?)?.toInt() ?? 0;
            final sr = (st['SampleRate'] as num?)?.toInt() ?? 0;
            if (bd > 16 || sr > 48000) isHiRes = true;
            codec ??= st['Codec']?.toString().toUpperCase();
            break;
          }
        }
      }
    }

    return AddonTrack(
      id: id,
      title: item['Name']?.toString() ?? 'Unknown Title',
      artist: artists.isNotEmpty
          ? artists.join(', ')
          : (item['AlbumArtist']?.toString() ?? 'Unknown Artist'),
      album: item['Album']?.toString(),
      duration: _ticksToSeconds(item['RunTimeTicks']),
      artworkURL: _imageUrl(imgId),
      artistId: firstArtistId,
      addonId: addonId,
      hiRes: isHiRes,
      infoText: codec,
    );
  }

  AddonAlbum _mapAlbumItem(Map<String, dynamic> item,
      {List<AddonTrack>? tracks}) {
    final id = item['Id']?.toString() ?? '';
    return AddonAlbum(
      id: id,
      title: item['Name']?.toString() ?? 'Unknown Album',
      artist: item['AlbumArtist']?.toString() ??
          ((item['Artists'] as List?)?.join(', ') ?? 'Unknown Artist'),
      artworkURL: _imageUrl(id),
      trackCount: (item['ChildCount'] as num?)?.toInt(),
      year: item['ProductionYear']?.toString(),
      tracks: tracks,
      addonId: addonId,
    );
  }

  AddonArtist _mapArtistItem(
    Map<String, dynamic> item, {
    List<AddonTrack>? topTracks,
    List<AddonAlbum>? albums,
  }) {
    final id = item['Id']?.toString() ?? '';
    return AddonArtist(
      id: id,
      name: item['Name']?.toString() ?? 'Unknown Artist',
      artworkURL: _imageUrl(id),
      bio: item['Overview']?.toString(),
      topTracks: topTracks,
      albums: albums,
      addonId: addonId,
    );
  }

  AddonPlaylist _mapPlaylistItem(Map<String, dynamic> item,
      {List<AddonTrack>? tracks}) {
    final id = item['Id']?.toString() ?? '';
    return AddonPlaylist(
      id: id,
      title: item['Name']?.toString() ?? 'Playlist',
      artworkURL: _imageUrl(id),
      trackCount: (item['ChildCount'] as num?)?.toInt(),
      tracks: tracks,
      addonId: addonId,
    );
  }

  @override
  Future<AddonSearchResult?> search(String query) async {
    if (!isConfigured || query.trim().isEmpty) return null;
    try {
      final res = await _getJson('/Users/$_userId/Items', query: {
        'searchTerm': query.trim(),
        'IncludeItemTypes': 'Audio,MusicAlbum,MusicArtist,Playlist',
        'Recursive': true,
        'Limit': 45,
        'Fields': 'PrimaryImageAspectRatio,MediaSources,ProductionYear,ChildCount',
      });
      final items = (res['Items'] as List?) ?? const [];
      final tracks = <AddonTrack>[];
      final albums = <AddonAlbum>[];
      final artists = <AddonArtist>[];
      final playlists = <AddonPlaylist>[];
      for (final raw in items.whereType<Map>()) {
        final item = Map<String, dynamic>.from(raw);
        switch (item['Type']?.toString()) {
          case 'Audio':
            tracks.add(_mapAudioItem(item));
          case 'MusicAlbum':
            albums.add(_mapAlbumItem(item));
          case 'MusicArtist':
            artists.add(_mapArtistItem(item));
          case 'Playlist':
            playlists.add(_mapPlaylistItem(item));
        }
      }
      return AddonSearchResult(
        tracks: tracks,
        albums: albums,
        artists: artists,
        playlists: playlists,
      );
    } catch (e) {
      print('[Jellyfin] search failed: $e');
      return null;
    }
  }

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async {
    if (!isConfigured || trackId.isEmpty) return null;
    try {
      final stored = _settings.getAddonSettings(addonId);
      final maxBitrateKbps =
          int.tryParse(stored['maxBitrateKbps']?.toString() ?? '0') ?? 0;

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
        final item = await _getJson('/Users/$_userId/Items/$trackId',
            query: {'Fields': 'MediaSources'});
        title = item['Name']?.toString();
        album = item['Album']?.toString();
        artist = (item['Artists'] as List?)?.join(', ');
        duration = _ticksToSeconds(item['RunTimeTicks']);
        artworkUrl = _imageUrl(item['AlbumId']?.toString() ?? trackId);
        final sources = item['MediaSources'];
        if (sources is List && sources.isNotEmpty && sources.first is Map) {
          final src = Map<String, dynamic>.from(sources.first as Map);
          format = src['Container']?.toString();
          final br = (src['Bitrate'] as num?)?.toInt();
          if (br != null && br > 0) bitrate = (br / 1000).round();
          final streams = src['MediaStreams'];
          if (streams is List) {
            for (final st in streams.whereType<Map>()) {
              if (st['Type'] == 'Audio') {
                bitDepth = (st['BitDepth'] as num?)?.toInt();
                sampleRate = (st['SampleRate'] as num?)?.toInt();
                format ??= st['Codec']?.toString();
                break;
              }
            }
          }
        }
      } catch (_) {}

      final String streamUrl;
      if (maxBitrateKbps > 0) {
        streamUrl = Uri.parse('$_serverUrl/Audio/$trackId/universal').replace(
          queryParameters: {
            'UserId': _userId,
            'DeviceId': 'beatboss-client',
            'MaxStreamingBitrate': '${maxBitrateKbps * 1000}',
            'Container': 'opus,mp3,aac,flac',
            'AudioCodec': 'aac',
            'api_key': _accessToken,
          },
        ).toString();
      } else {
        streamUrl = Uri.parse('$_serverUrl/Audio/$trackId/stream').replace(
          queryParameters: {
            'static': 'true',
            'api_key': _accessToken,
          },
        ).toString();
      }

      final effectiveBr = maxBitrateKbps > 0 ? maxBitrateKbps : bitrate;
      return AddonStreamResult(
        url: streamUrl,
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
      print('[Jellyfin] getStreamResult failed: $e');
      return null;
    }
  }

  @override
  Future<AddonAlbum?> getAlbumDetail(String albumId) async {
    if (!isConfigured || albumId.isEmpty) return null;
    try {
      final info = await _getJson('/Users/$_userId/Items/$albumId');
      final res = await _getJson('/Users/$_userId/Items', query: {
        'ParentId': albumId,
        'IncludeItemTypes': 'Audio',
        'SortBy': 'ParentIndexNumber,IndexNumber',
        'Fields': 'MediaSources',
      });
      final tracks = ((res['Items'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapAudioItem(Map<String, dynamic>.from(m)))
          .toList();
      return _mapAlbumItem(info, tracks: tracks);
    } catch (e) {
      print('[Jellyfin] getAlbumDetail failed: $e');
      return null;
    }
  }

  @override
  Future<AddonArtist?> getArtistDetail(String artistId) async {
    if (!isConfigured || artistId.isEmpty) return null;
    try {
      final info = await _getJson('/Users/$_userId/Items/$artistId',
          query: {'Fields': 'Overview'});
      final albumsRes = await _getJson('/Users/$_userId/Items', query: {
        'AlbumArtistIds': artistId,
        'IncludeItemTypes': 'MusicAlbum',
        'Recursive': true,
        'SortBy': 'ProductionYear,SortName',
        'SortOrder': 'Descending',
        'Fields': 'ProductionYear,ChildCount',
      });
      final albums = ((albumsRes['Items'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapAlbumItem(Map<String, dynamic>.from(m)))
          .toList();

      final tracksRes = await _getJson('/Users/$_userId/Items', query: {
        'ArtistIds': artistId,
        'IncludeItemTypes': 'Audio',
        'Recursive': true,
        'SortBy': 'PlayCount,SortName',
        'SortOrder': 'Descending',
        'Limit': 20,
        'Fields': 'MediaSources',
      });
      final topTracks = ((tracksRes['Items'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapAudioItem(Map<String, dynamic>.from(m)))
          .toList();

      return _mapArtistItem(info, topTracks: topTracks, albums: albums);
    } catch (e) {
      print('[Jellyfin] getArtistDetail failed: $e');
      return null;
    }
  }

  @override
  Future<AddonPlaylist?> getPlaylistDetail(String playlistId) async {
    if (!isConfigured || playlistId.isEmpty) return null;
    try {
      final info = await _getJson('/Users/$_userId/Items/$playlistId');
      final res = await _getJson('/Playlists/$playlistId/Items', query: {
        'UserId': _userId,
        'Fields': 'MediaSources',
      });
      final tracks = ((res['Items'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => _mapAudioItem(Map<String, dynamic>.from(m)))
          .toList();
      return _mapPlaylistItem(info, tracks: tracks);
    } catch (e) {
      print('[Jellyfin] getPlaylistDetail failed: $e');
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
    if (!isConfigured || trackId == null || trackId.isEmpty) return null;
    try {
      final res = await _getJson('/Audio/$trackId/Lyrics');
      final lyrics = res['Lyrics'];
      if (lyrics is! List || lyrics.isEmpty) return null;
      final buf = StringBuffer();
      for (final line in lyrics.whereType<Map>()) {
        final text = line['Text']?.toString() ?? '';
        final ticks = (line['Start'] as num?)?.toInt();
        if (ticks != null && ticks >= 0) {
          final ms = ticks ~/ 10000;
          final mm = (ms ~/ 60000).toString().padLeft(2, '0');
          final ss = ((ms % 60000) ~/ 1000).toString().padLeft(2, '0');
          final xx = ((ms % 1000) ~/ 10).toString().padLeft(2, '0');
          buf.writeln('[$mm:$ss.$xx]$text');
        } else {
          buf.writeln(text);
        }
      }
      final out = buf.toString().trim();
      return out.isNotEmpty ? out : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MusicLibrary>> getLibraries() async {
    if (!isConfigured) return [];
    try {
      final res = await _getJson('/Users/$_userId/Items', query: {
        'IncludeItemTypes': 'Playlist',
        'Recursive': true,
        'Fields': 'ChildCount',
      });
      final items = (res['Items'] as List?) ?? const [];
      return items.whereType<Map>().map((p) {
        return MusicLibrary(
          id: p['Id']?.toString() ?? '',
          name: p['Name']?.toString() ?? 'Playlist',
          trackCount: (p['ChildCount'] as num?)?.toInt() ?? 0,
        );
      }).toList();
    } catch (e) {
      print('[Jellyfin] getLibraries failed: $e');
      return [];
    }
  }

  @override
  Future<List<Track>> getLibraryTracks(String libraryId, {int? limit}) async {
    final detail = await getPlaylistDetail(libraryId);
    final mapped = (detail?.tracks ?? const []).map((t) => t.toTrack()).toList();
    if (limit != null && mapped.length > limit) {
      return mapped.take(limit).toList();
    }
    return mapped;
  }

  @override
  Future<bool> createLibrary(String name) async {
    if (!isConfigured || name.trim().isEmpty) return false;
    try {
      await _dio.post(
        '$_serverUrl/Playlists',
        data: {
          'Name': name.trim(),
          'UserId': _userId,
          'MediaType': 'Audio',
        },
        options: Options(headers: _headers()),
      );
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
          .join(',');
      if (ids.isEmpty) return false;
      await _dio.post(
        '$_serverUrl/Playlists/$libraryId/Items',
        queryParameters: {'Ids': ids, 'UserId': _userId},
        options: Options(headers: _headers()),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

