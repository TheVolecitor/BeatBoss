import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../services/history_service.dart';
import '../utils/web_cors_proxy.dart';
import 'rec_models.dart';
import 'recommendation_provider.dart';

/// Recommendations, charts, autoplay, and artist radio powered by Deezer's
/// public unauthenticated JSON API (`api.deezer.com`) + local history.
class DeezerRecommendationProvider implements RecommendationProvider {
  static const _host = 'https://api.deezer.com';

  final http.Client _client;
  final HistoryService? _history;

  DeezerRecommendationProvider({
    http.Client? client,
    HistoryService? history,
  })  : _client = client ?? createWebCorsHttpClient(),
        _history = history;

  @override
  String get id => 'deezer';

  @override
  String get displayName => 'Deezer';

  @override
  Set<RecCapability> get capabilities => const {
        RecCapability.personalStations,
        RecCapability.similarTracks,
        RecCapability.similarArtists,
        RecCapability.artistTopTracks,
        RecCapability.userTopArtists,
        RecCapability.tagTopTracks,
        RecCapability.charts,
      };

  @override
  bool get needsLogin => false;

  @override
  bool get isLoggedIn => true;

  Future<Map<String, dynamic>?> _get(String path) async {
    try {
      final resp = await _client.get(Uri.parse('$_host$path'));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  RecTrack? _trackFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final title = raw['title']?.toString().trim() ?? '';
    final artist = raw['artist']?['name']?.toString().trim() ?? '';
    if (title.isEmpty || artist.isEmpty) return null;
    final album = raw['album']?['title']?.toString();
    final cover = (raw['album']?['cover_xl'] ??
            raw['album']?['cover_big'] ??
            raw['album']?['cover_medium'])
        ?.toString();
    final isrc = raw['isrc']?.toString();
    return RecTrack(
      title: title,
      artist: artist,
      album: album,
      imageUrl: cover,
      isrc: isrc,
    );
  }

  Future<String?> _findArtistId(String artist) async {
    final q = Uri.encodeQueryComponent(artist.trim());
    if (q.isEmpty) return null;
    final data = await _get('/search/artist?q=$q&limit=1');
    final list = data?['data'] as List?;
    if (list == null || list.isEmpty) return null;
    return list.first?['id']?.toString();
  }

  List<Track> get _recent => _history?.recentlyPlayed ?? const [];

  @override
  Future<List<RecTrack>> station(StationKind kind) async {
    try {
      if (kind == StationKind.library) {
        return _recent
            .take(30)
            .map((t) => RecTrack(
                  title: t.title,
                  artist: t.artist,
                  album: t.albumTitle,
                  imageUrl: t.albumCover,
                  isrc: t.isrc,
                ))
            .toList();
      }
      if (_recent.isNotEmpty) {
        final seed = _recent.first;
        final recs = await similarTracks(seed.artist, seed.title, limit: 30);
        if (recs.isNotEmpty) return recs;
      }
      return chartTopTracks(limit: 30);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> similarTracks(String artist, String title,
      {int limit = 50}) async {
    try {
      final related = await similarArtists(artist, limit: 6);
      if (related.isEmpty) return const [];
      final perArtistLists = await Future.wait(
        related.map((a) => artistTopTracks(a.name, limit: 6)),
      );
      final out = <RecTrack>[];
      final maxLen = perArtistLists.fold<int>(
          0, (m, l) => l.length > m ? l.length : m);
      for (var i = 0; i < maxLen && out.length < limit; i++) {
        for (final list in perArtistLists) {
          if (i < list.length) {
            out.add(list[i]);
            if (out.length >= limit) break;
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecArtist>> similarArtists(String artist, {int limit = 20}) async {
    try {
      final artistId = await _findArtistId(artist);
      if (artistId == null) return const [];
      final data = await _get('/artist/$artistId/related?limit=$limit');
      final list = data?['data'] as List?;
      if (list == null) return const [];
      return [
        for (final a in list)
          if (a is Map && (a['name']?.toString().isNotEmpty ?? false))
            RecArtist(
              name: a['name'].toString(),
              imageUrl:
                  (a['picture_xl'] ?? a['picture_big'] ?? a['picture_medium'])
                      ?.toString(),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> artistTopTracks(String artist,
      {int limit = 30, int page = 1}) async {
    try {
      final artistId = await _findArtistId(artist);
      if (artistId == null) return const [];
      final index = (page - 1) * limit;
      final data =
          await _get('/artist/$artistId/top?limit=$limit&index=$index');
      final list = data?['data'] as List?;
      if (list == null) return const [];
      return list.map(_trackFromJson).whereType<RecTrack>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecArtist>> userTopArtists(
      {String period = '3month', int limit = 10}) async {
    final counts = <String, ({String name, String? art, int count})>{};
    for (final t in _recent) {
      final key = t.artist.trim().toLowerCase();
      if (key.isEmpty) continue;
      final prev = counts[key];
      counts[key] = (
        name: prev?.name ?? t.artist,
        art: prev?.art ?? t.albumCover,
        count: (prev?.count ?? 0) + 1,
      );
    }
    final sorted = counts.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return sorted
        .take(limit)
        .map((e) => RecArtist(name: e.name, imageUrl: e.art))
        .toList();
  }

  @override
  Future<List<RecTrack>> tagTopTracks(String tag,
      {int limit = 30, int page = 1}) async {
    try {
      final q = Uri.encodeQueryComponent(tag.trim());
      final index = (page - 1) * limit;
      final data = await _get('/search/track?q=$q&limit=$limit&index=$index');
      final list = data?['data'] as List?;
      if (list == null) return const [];
      return list.map(_trackFromJson).whereType<RecTrack>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> chartTopTracks({int limit = 50, int page = 1}) async {
    try {
      final index = (page - 1) * limit;
      final data = await _get('/chart/0/tracks?limit=$limit&index=$index');
      final list = data?['data'] as List?;
      if (list == null) return const [];
      return list.map(_trackFromJson).whereType<RecTrack>().toList();
    } catch (_) {
      return const [];
    }
  }
}

