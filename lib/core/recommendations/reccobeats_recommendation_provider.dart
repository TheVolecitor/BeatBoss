import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../services/history_service.dart';
import 'rec_models.dart';
import 'recommendation_provider.dart';
import 'track_matching.dart';

/// Recommendations and autoplay powered by the ReccoBeats API
/// (`https://api.reccobeats.com/v1`), with ISRC-first seed matching.
class ReccoBeatsRecommendationProvider implements RecommendationProvider {
  static const _host = 'https://api.reccobeats.com/v1';

  final http.Client _client;
  final HistoryService? _history;

  ReccoBeatsRecommendationProvider({
    http.Client? client,
    HistoryService? history,
  })  : _client = client ?? http.Client(),
        _history = history;

  @override
  String get id => 'reccobeats';

  @override
  String get displayName => 'ReccoBeats';

  @override
  Set<RecCapability> get capabilities => const {
        RecCapability.similarTracks,
      };

  @override
  bool get needsLogin => false;

  @override
  bool get isLoggedIn => true;

  Future<Map<String, dynamic>?> _get(Uri uri) async {
    try {
      final resp = await _client.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static RecTrack? _trackFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final title = raw['trackTitle']?.toString().trim() ?? '';
    final artistsList = raw['artists'] as List?;
    final artistNames = artistsList
            ?.whereType<Map>()
            .map((a) => a['name']?.toString().trim() ?? '')
            .where((n) => n.isNotEmpty)
            .toList() ??
        const <String>[];
    final artist = artistNames.join(', ');
    if (title.isEmpty || artist.isEmpty) return null;

    final durationMs = (raw['durationMs'] as num?)?.toInt();
    final isrc = raw['isrc']?.toString().trim();

    return RecTrack(
      title: title,
      artist: artist,
      durationMs: durationMs,
      isrc: (isrc != null && isrc.isNotEmpty) ? isrc : null,
    );
  }

  /// Resolves a ReccoBeats seed ID. When [isrc] is provided, queries
  /// `/track?ids=<isrc>` first (picking the most popular match), then falls
  /// back to `/track/search` with ISRC and normalized artist+title matching.
  Future<String?> _findSeedTrackId({
    required String artist,
    required String title,
    String? isrc,
  }) async {
    final cleanIsrc = isrc?.trim();
    if (cleanIsrc != null && cleanIsrc.isNotEmpty) {
      final byIsrcUri = Uri.parse('$_host/track').replace(
        queryParameters: {'ids': cleanIsrc},
      );
      final byIsrcData = await _get(byIsrcUri);
      final byIsrcContent = byIsrcData?['content'] as List?;
      if (byIsrcContent != null && byIsrcContent.isNotEmpty) {
        String? bestId;
        var bestPopularity = -1;
        for (final item in byIsrcContent) {
          if (item is! Map) continue;
          final id = item['id']?.toString().trim();
          if (id == null || id.isEmpty) continue;
          final popularity = (item['popularity'] as num?)?.toInt() ?? 0;
          if (bestId == null || popularity > bestPopularity) {
            bestId = id;
            bestPopularity = popularity;
          }
        }
        if (bestId != null) return bestId;
      }
    }

    final primaryArtist = artist
        .split(RegExp(r',|&|\bfeat\.?\b|\bft\.?\b', caseSensitive: false))
        .first
        .trim();
    final queries = <String>[
      if (title.trim().isNotEmpty && primaryArtist.isNotEmpty)
        '${title.trim()} $primaryArtist',
      if (title.trim().isNotEmpty) title.trim(),
    ];
    if (queries.isEmpty) return null;

    for (final text in queries) {
      final uri = Uri.parse('$_host/track/search').replace(
        queryParameters: {'searchText': text, 'size': '15'},
      );
      final data = await _get(uri);
      final content = data?['content'] as List?;
      if (content == null || content.isEmpty) continue;

      if (cleanIsrc != null && cleanIsrc.isNotEmpty) {
        final targetIsrc = cleanIsrc.toUpperCase();
        for (final item in content) {
          if (item is Map &&
              item['isrc']?.toString().trim().toUpperCase() == targetIsrc) {
            final id = item['id']?.toString().trim();
            if (id != null && id.isNotEmpty) return id;
          }
        }
      }

      final wantKey = matchKey(primaryArtist.isNotEmpty ? primaryArtist : artist, title);
      for (final item in content) {
        final parsed = _trackFromJson(item);
        if (parsed != null &&
            matchKey(parsed.artist, parsed.title) == wantKey) {
          final id = (item as Map)['id']?.toString().trim();
          if (id != null && id.isNotEmpty) return id;
        }
      }
      final firstId = (content.first as Map?)?['id']?.toString().trim();
      if (firstId != null && firstId.isNotEmpty) return firstId;
    }

    return null;
  }

  Future<List<RecTrack>> similarTracksWithSeed({
    required String artist,
    required String title,
    String? isrc,
    int limit = 50,
  }) async {
    try {
      final seedId = await _findSeedTrackId(
        artist: artist,
        title: title,
        isrc: isrc,
      );
      if (seedId == null) return const [];

      final clampedSize = limit.clamp(1, 100);
      final uri = Uri.parse('$_host/track/recommendation').replace(
        queryParameters: {
          'seeds': seedId,
          'size': '$clampedSize',
        },
      );
      final data = await _get(uri);
      final content = data?['content'] as List?;
      if (content == null || content.isEmpty) return const [];

      return [
        for (final item in content)
          if (_trackFromJson(item) case final t?) t,
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> similarTracks(String artist, String title,
          {int limit = 50}) =>
      similarTracksWithSeed(artist: artist, title: title, limit: limit);

  @override
  Future<List<RecTrack>> station(StationKind kind) async {
    final recent = _history?.recentlyPlayed ?? const <Track>[];
    if (recent.isNotEmpty) {
      final seed = recent.first;
      return similarTracksWithSeed(
        artist: seed.artist,
        title: seed.title,
        isrc: seed.isrc,
        limit: 30,
      );
    }
    return const [];
  }

  @override
  Future<List<RecArtist>> similarArtists(String artist, {int limit = 20}) async =>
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
  Future<List<RecTrack>> chartTopTracks({int limit = 50, int page = 1}) async =>
      const [];

  @override
  Future<List<RecTrack>> tagTopTracks(String tag,
          {int limit = 30, int page = 1}) async =>
      const [];
}

