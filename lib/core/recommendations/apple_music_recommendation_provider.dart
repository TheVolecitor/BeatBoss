import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/web_cors_proxy.dart';
import 'rec_models.dart';
import 'recommendation_provider.dart';

/// Top Charts powered by Apple Music's free, unauthenticated RSS JSON feed
/// (`rss.marketingtools.apple.com`). Autoplay/radio automatically falls back
/// to YouTube Music / Deezer via [RecommendationService].
class AppleMusicRecommendationProvider implements RecommendationProvider {
  final http.Client _client;
  final String country;

  AppleMusicRecommendationProvider({
    http.Client? client,
    this.country = 'us',
  }) : _client = client ?? createWebCorsHttpClient();

  @override
  String get id => 'apple_rss';

  @override
  String get displayName => 'Apple Music Charts';

  @override
  Set<RecCapability> get capabilities => const {RecCapability.charts};

  @override
  bool get needsLogin => false;

  @override
  bool get isLoggedIn => true;

  @override
  Future<List<RecTrack>> chartTopTracks({int limit = 50, int page = 1}) async {
    if (page > 1) return const [];
    final count = limit.clamp(1, 50);
    try {
      final uri = Uri.parse(
        'https://rss.marketingtools.apple.com/api/v2/$country/music/most-played/$count/songs.json',
      );
      final resp = await _client.get(uri);
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(resp.body);
      final feed = decoded is Map ? decoded['feed'] : null;
      final results = feed is Map ? feed['results'] as List? : null;
      if (results == null) return const [];
      return [
        for (final r in results)
          if (r is Map &&
              (r['name']?.toString().isNotEmpty ?? false) &&
              (r['artistName']?.toString().isNotEmpty ?? false))
            RecTrack(
              title: r['name'].toString(),
              artist: r['artistName'].toString(),
              imageUrl: r['artworkUrl100']
                  ?.toString()
                  .replaceAll('100x100bb', '600x600bb'),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> station(StationKind kind) async => const [];

  @override
  Future<List<RecTrack>> similarTracks(String artist, String title,
          {int limit = 50}) async =>
      const [];

  @override
  Future<List<RecArtist>> similarArtists(String artist,
          {int limit = 20}) async =>
      const [];

  @override
  Future<List<RecTrack>> artistTopTracks(String artist,
          {int limit = 30, int page = 1}) async =>
      const [];

  @override
  Future<List<RecArtist>> userTopArtists(
          {String period = '3month', int limit = 10}) async =>
      const [];

  @override
  Future<List<RecTrack>> tagTopTracks(String tag,
          {int limit = 30, int page = 1}) async =>
      const [];
}

