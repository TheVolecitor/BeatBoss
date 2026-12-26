import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../services/diagnostic_log_service.dart';
import 'discovery_models.dart';
import 'discovery_provider.dart';

/// No-auth Apple Music discovery provider using Apple's public RSS charts,
/// public iTunes Search/Lookup endpoints, and (when available) the public
/// MusicKit web token embedded in music.apple.com for editorial playlists & ISRCs.
class AppleDiscoveryProvider implements DiscoveryProvider {
  static const _timeout = Duration(seconds: 12);
  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  final http.Client _client;
  String? _cachedWebToken;
  DateTime? _tokenFetchedAt;

  AppleDiscoveryProvider({http.Client? client})
      : _client = client ?? http.Client();

  @override
  DiscoveryProviderId get id => DiscoveryProviderId.apple;

  static const _appleGenres = <DiscoveryMood>[
    DiscoveryMood(id: 'g_pop', title: 'Pop', query: 'pop hits'),
    DiscoveryMood(id: 'g_hiphop', title: 'Hip-Hop/Rap', query: 'hip hop rap'),
    DiscoveryMood(id: 'g_rnb', title: 'R&B/Soul', query: 'r&b soul'),
    DiscoveryMood(id: 'g_rock', title: 'Rock', query: 'rock classics'),
    DiscoveryMood(id: 'g_electronic', title: 'Electronic', query: 'electronic dance'),
    DiscoveryMood(id: 'g_alt', title: 'Alternative', query: 'alternative indie'),
    DiscoveryMood(id: 'g_jazz', title: 'Jazz', query: 'jazz essentials'),
    DiscoveryMood(id: 'g_classical', title: 'Classical', query: 'classical essentials'),
    DiscoveryMood(id: 'g_latin', title: 'Latin', query: 'latin hits'),
  ];

  @override
  Future<DiscoveryFeed> fetchFeed({
    String? moodId,
    String country = 'US',
  }) async {
    final cc = country.toLowerCase();
    const moods = kDefaultDiscoveryMoods;
    const genres = _appleGenres;

    if (moodId != null && moodId.isNotEmpty) {
      final all = [...moods, ...genres];
      final selected = all.firstWhere(
        (m) => m.id == moodId,
        orElse: () => DiscoveryMood(id: moodId, title: moodId, query: moodId),
      );
      final token = await _getPublicWebToken();
      final playlists = token != null
          ? await _searchAmpPlaylists(selected.title, cc, token)
          : const <DiscoveryPlaylist>[];
      final tracks = await _searchItunesTracks(selected.query, cc);

      return DiscoveryFeed(
        provider: id,
        moodId: moodId,
        moods: moods,
        genres: genres,
        sections: [
          if (playlists.isNotEmpty)
            DiscoverySection(
              id: 'apple_mood_playlists',
              title: '${selected.title} on Apple Music',
              playlists: playlists,
            ),
          if (tracks.isNotEmpty)
            DiscoverySection(
              id: 'apple_mood_tracks',
              title: '${selected.title} Tracks',
              tracks: tracks,
            ),
        ],
        fetchedAt: DateTime.now(),
      );
    }

    final token = await _getPublicWebToken();
    if (token != null) {
      final ampCharts = await _getAmpJson(
        'https://amp-api.music.apple.com/v1/catalog/$cc/charts?types=playlists,albums,songs&limit=20',
        token,
      );
      final playlists = _parseAmpPlaylists(
        (ampCharts?['results']?['playlists'] as List?)?.firstOrNull?['data'],
      );
      final albums = _parseAmpAlbums(
        (ampCharts?['results']?['albums'] as List?)?.firstOrNull?['data'],
      );
      final songs = _parseAmpTracks(
        (ampCharts?['results']?['songs'] as List?)?.firstOrNull?['data'],
      );
      if (playlists.isNotEmpty || albums.isNotEmpty || songs.isNotEmpty) {
        return DiscoveryFeed(
          provider: id,
          moods: moods,
          genres: genres,
          sections: [
            if (playlists.isNotEmpty)
              DiscoverySection(
                id: 'apple_editorial_playlists',
                title: 'Editorial Playlists',
                subtitle: 'Curated by Apple Music',
                playlists: playlists,
              ),
            if (songs.isNotEmpty)
              DiscoverySection(
                id: 'apple_top_songs',
                title: 'Top Songs',
                subtitle: 'Apple Music Charts ($country)',
                tracks: songs,
              ),
            if (albums.isNotEmpty)
              DiscoverySection(
                id: 'apple_top_albums',
                title: 'Top Albums',
                playlists: albums,
              ),
          ],
          fetchedAt: DateTime.now(),
        );
      }
    }

    final results = await Future.wait([
      _fetchRssSongs(cc),
      _fetchRssAlbums(cc),
    ]);

    final topSongs = results[0] as List<Track>;
    final topAlbums = results[1] as List<DiscoveryPlaylist>;

    return DiscoveryFeed(
      provider: id,
      moods: moods,
      genres: genres,
      sections: [
        if (topSongs.isNotEmpty)
          DiscoverySection(
            id: 'apple_top_songs',
            title: 'Top Songs',
            subtitle: 'Apple Music Charts ($country)',
            tracks: topSongs,
          ),
        if (topAlbums.isNotEmpty)
          DiscoverySection(
            id: 'apple_top_albums',
            title: 'Top Albums',
            playlists: topAlbums,
          ),
      ],
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<Track>> fetchPlaylistTracks(
    DiscoveryPlaylist playlist, {
    String country = 'US',
  }) async {
    final cc = country.toLowerCase();
    if (playlist.browseId == 'album') {
      final json = await _getJson(
        'https://itunes.apple.com/lookup?id=${Uri.encodeComponent(playlist.id)}&entity=song&country=$cc',
      );
      final results = json?['results'];
      if (results is List) {
        return _parseItunesTracks(
          results.where((e) => e is Map && e['wrapperType'] == 'track').toList(),
          fallbackCover: playlist.coverUrl,
        );
      }
      return const [];
    }

    final token = await _getPublicWebToken();
    if (token != null) {
      final tracks = await _fetchAmpPlaylistTracks(playlist.id, cc, token);
      if (tracks.isNotEmpty) return tracks;
    }

    // Fallback: search iTunes by playlist title
    return _searchItunesTracks(playlist.title, cc);
  }

  Future<List<Track>> _fetchRssSongs(String cc) async {
    final json = await _getJson(
      'https://rss.marketingtools.apple.com/api/v2/$cc/music/most-played/25/songs.json',
    );
    final results = json?['feed']?['results'];
    if (results is! List) return const [];
    final tracks = <Track>[];
    for (final item in results) {
      if (item is! Map) continue;
      final trackId = item['id']?.toString() ?? '';
      final name = item['name']?.toString().trim() ?? '';
      final artist = item['artistName']?.toString().trim() ?? 'Unknown Artist';
      if (trackId.isEmpty || name.isEmpty) continue;
      final art = _upscaleAppleArt(item['artworkUrl100']?.toString());
      tracks.add(Track(
        id: 'am_$trackId',
        title: name,
        artist: artist,
        albumTitle: item['collectionName']?.toString().trim(),
        albumCover: art,
        addonId: id.addonTag,
        addonTrackId: trackId,
      ));
    }
    return tracks;
  }

  Future<List<DiscoveryPlaylist>> _fetchRssAlbums(String cc) async {
    final json = await _getJson(
      'https://rss.marketingtools.apple.com/api/v2/$cc/music/most-played/15/albums.json',
    );
    final results = json?['feed']?['results'];
    if (results is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in results) {
      if (item is! Map) continue;
      final aid = item['id']?.toString() ?? '';
      final name = item['name']?.toString().trim() ?? '';
      final artist = item['artistName']?.toString().trim() ?? 'Album';
      if (aid.isEmpty || name.isEmpty) continue;
      out.add(DiscoveryPlaylist(
        id: aid,
        title: name,
        subtitle: artist,
        coverUrl: _upscaleAppleArt(item['artworkUrl100']?.toString()),
        provider: id,
        browseId: 'album',
      ));
    }
    return out;
  }

  Future<List<Track>> _searchItunesTracks(String query, String cc) async {
    final json = await _getJson(
      'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&country=$cc&limit=25',
    );
    return _parseItunesTracks(json?['results']);
  }

  List<Track> _parseItunesTracks(dynamic rawList, {String? fallbackCover}) {
    if (rawList is! List) return const [];
    final out = <Track>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final trackId = item['trackId']?.toString() ?? '';
      final name = item['trackName']?.toString().trim() ?? '';
      final artist = item['artistName']?.toString().trim() ?? 'Unknown Artist';
      if (trackId.isEmpty || name.isEmpty) continue;
      final ms = item['trackTimeMillis'];
      final durSec = ms is int ? (ms / 1000).round() : null;
      final cover =
          _upscaleAppleArt(item['artworkUrl100']?.toString()) ?? fallbackCover;
      out.add(Track(
        id: 'am_$trackId',
        title: name,
        artist: artist,
        albumTitle: item['collectionName']?.toString().trim(),
        albumCover: cover,
        duration: durSec,
        addonId: id.addonTag,
        addonTrackId: trackId,
      ));
    }
    return out;
  }

  Future<String?> _getPublicWebToken() async {
    if (_cachedWebToken != null &&
        _tokenFetchedAt != null &&
        DateTime.now().difference(_tokenFetchedAt!) < const Duration(hours: 6)) {
      return _cachedWebToken;
    }
    try {
      final page = await _client
          .get(Uri.parse('https://music.apple.com/us/browse'),
              headers: {'User-Agent': _ua})
          .timeout(const Duration(seconds: 5));
      if (page.statusCode != 200) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] browse page HTTP ${page.statusCode}, using RSS fallback',
        );
        return null;
      }
      final jsMatch = RegExp(r'/assets/index[~-][a-zA-Z0-9_-]+\.js')
          .firstMatch(page.body);
      if (jsMatch == null) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] JS bundle path not found in browse HTML, using RSS fallback',
        );
        return null;
      }
      final jsResp = await _client
          .get(Uri.parse('https://music.apple.com${jsMatch.group(0)}'),
              headers: {'User-Agent': _ua})
          .timeout(const Duration(seconds: 8));
      if (jsResp.statusCode != 200) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] JS bundle HTTP ${jsResp.statusCode}, using RSS fallback',
        );
        return null;
      }
      final jwtMatch =
          RegExp('eyJhbGciOiJFUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6[^"\']+')
              .firstMatch(jsResp.body);
      if (jwtMatch == null) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] MusicKit JWT not found in JS bundle, using RSS fallback',
        );
        return null;
      }
      _cachedWebToken = jwtMatch.group(0);
      _tokenFetchedAt = DateTime.now();
      DiagnosticLogService.logInfo('[Discovery:Apple] Extracted public MusicKit web token');
      return _cachedWebToken;
    } catch (e) {
      DiagnosticLogService.logWarning(
        '[Discovery:Apple] Web token fetch failed ($e), using RSS fallback',
      );
      return null;
    }
  }

  Future<List<DiscoveryPlaylist>> _searchAmpPlaylists(
      String query, String cc, String token) async {
    final json = await _getAmpJson(
      'https://amp-api.music.apple.com/v1/catalog/$cc/search?types=playlists&term=${Uri.encodeQueryComponent(query)}&limit=15',
      token,
    );
    final data = json?['results']?['playlists']?['data'];
    return _parseAmpPlaylists(data);
  }

  List<DiscoveryPlaylist> _parseAmpPlaylists(dynamic data) {
    if (data is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in data) {
      if (item is! Map) continue;
      final pid = item['id']?.toString() ?? '';
      final attr = item['attributes'];
      if (pid.isEmpty || attr is! Map) continue;
      final name = attr['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final curator = attr['curatorName']?.toString().trim() ?? 'Apple Music';
      final artUrl = attr['artwork'] is Map
          ? (attr['artwork']['url']?.toString() ?? '')
              .replaceAll('{w}', '600')
              .replaceAll('{h}', '600')
          : null;
      out.add(DiscoveryPlaylist(
        id: pid,
        title: name,
        subtitle: curator,
        coverUrl: (artUrl != null && artUrl.isNotEmpty) ? artUrl : null,
        provider: id,
      ));
    }
    return out;
  }

  List<DiscoveryPlaylist> _parseAmpAlbums(dynamic data) {
    if (data is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in data) {
      if (item is! Map) continue;
      final aid = item['id']?.toString() ?? '';
      final attr = item['attributes'];
      if (aid.isEmpty || attr is! Map) continue;
      final name = attr['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final artist = attr['artistName']?.toString().trim() ?? 'Album';
      final artUrl = attr['artwork'] is Map
          ? (attr['artwork']['url']?.toString() ?? '')
              .replaceAll('{w}', '600')
              .replaceAll('{h}', '600')
          : null;
      out.add(DiscoveryPlaylist(
        id: aid,
        title: name,
        subtitle: artist,
        coverUrl: (artUrl != null && artUrl.isNotEmpty) ? artUrl : null,
        provider: id,
        browseId: 'album',
      ));
    }
    return out;
  }

  List<Track> _parseAmpTracks(dynamic data) {
    if (data is! List) return const [];
    final out = <Track>[];
    for (final item in data) {
      if (item is! Map) continue;
      final tid = item['id']?.toString() ?? '';
      final attr = item['attributes'];
      if (tid.isEmpty || attr is! Map) continue;
      final name = attr['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final artist = attr['artistName']?.toString().trim() ?? 'Unknown Artist';
      final album = attr['albumName']?.toString().trim();
      final isrc = attr['isrc']?.toString().trim();
      final ms = attr['durationInMillis'];
      final dur = ms is int ? (ms / 1000).round() : null;
      final artUrl = attr['artwork'] is Map
          ? (attr['artwork']['url']?.toString() ?? '')
              .replaceAll('{w}', '600')
              .replaceAll('{h}', '600')
          : null;
      out.add(Track(
        id: 'am_$tid',
        title: name,
        artist: artist,
        albumTitle: album,
        albumCover: (artUrl != null && artUrl.isNotEmpty) ? artUrl : null,
        duration: dur,
        addonId: id.addonTag,
        addonTrackId: tid,
        isrc: (isrc != null && isrc.isNotEmpty) ? isrc : null,
      ));
    }
    return out;
  }

  Future<List<Track>> _fetchAmpPlaylistTracks(
      String playlistId, String cc, String token) async {
    final json = await _getAmpJson(
      'https://amp-api.music.apple.com/v1/catalog/$cc/playlists/${Uri.encodeComponent(playlistId)}/tracks?limit=50',
      token,
    );
    return _parseAmpTracks(json?['data']);
  }

  Future<Map<String, dynamic>?> _getAmpJson(String url, String token) async {
    try {
      final resp = await _client.get(Uri.parse(url), headers: {
        'Authorization': 'Bearer $token',
        'Origin': 'https://music.apple.com',
        'Referer': 'https://music.apple.com/',
        'User-Agent': _ua,
      }).timeout(_timeout);
      if (resp.statusCode != 200) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] amp-api HTTP ${resp.statusCode} for $url',
        );
        return null;
      }
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      DiagnosticLogService.logError('[Discovery:Apple] amp-api error ($url): $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> _getJson(String url) async {
    try {
      final resp = await _client
          .get(Uri.parse(url), headers: {'Accept': 'application/json'})
          .timeout(_timeout);
      if (resp.statusCode != 200) {
        DiagnosticLogService.logWarning(
          '[Discovery:Apple] HTTP ${resp.statusCode} for $url',
        );
        return null;
      }
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      DiagnosticLogService.logError('[Discovery:Apple] Request error ($url): $e');
      return null;
    }
  }

  static String? _upscaleAppleArt(String? url) {
    if (url == null || url.isEmpty) return null;
    return url.replaceAll(RegExp(r'/\d+x\d+bb\.'), '/600x600bb.');
  }
}

