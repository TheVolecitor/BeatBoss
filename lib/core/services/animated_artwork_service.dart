import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Animated cover art stream URLs returned by `artwork.m8tec.top`.
class AnimatedArtworkResult {
  final String? url;
  final String? urlTall;

  const AnimatedArtworkResult({
    this.url,
    this.urlTall,
  });

  /// Square 1:1 HLS stream preferred for cover art frames, falling back to tall.
  String? get preferredSquareUrl {
    if (url != null && url!.isNotEmpty) return url;
    if (urlTall != null && urlTall!.isNotEmpty) return urlTall;
    return null;
  }

  bool get hasArtwork => preferredSquareUrl != null;
}

/// Fetches and caches Apple Music animated cover art HLS URLs from
/// `https://artwork.m8tec.top/api/v1/artwork/search`.
class AnimatedArtworkService {
  static const String _baseUrl = 'https://artwork.m8tec.top';
  static const int _maxCacheEntries = 200;

  final Dio _dio;
  final Map<String, AnimatedArtworkResult?> _cache = {};
  final Map<String, Future<AnimatedArtworkResult?>> _inFlight = {};

  AnimatedArtworkService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: _baseUrl,
                connectTimeout: const Duration(seconds: 6),
                receiveTimeout: const Duration(seconds: 6),
              ),
            );

  /// Fetches animated artwork for [track], or `null` if unavailable.
  Future<AnimatedArtworkResult?> fetchForTrack(Track track) {
    return search(
      artist: track.artist,
      album: track.album,
      title: track.title,
    );
  }

  /// Searches `GET /api/v1/artwork/search` by [artist], [album], and [title].
  Future<AnimatedArtworkResult?> search({
    required String artist,
    String? album,
    String? title,
  }) async {
    final cleanArtist = artist.trim();
    final cleanAlbum = album?.trim() ?? '';
    final cleanTitle = title?.trim() ?? '';
    if (cleanArtist.isEmpty || (cleanAlbum.isEmpty && cleanTitle.isEmpty)) {
      return null;
    }

    final cacheKey =
        '${cleanArtist.toLowerCase()}|${cleanAlbum.toLowerCase()}|${cleanTitle.toLowerCase()}';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey];
    }

    final existing = _inFlight[cacheKey];
    if (existing != null) return existing;

    final future = _performSearch(
      cacheKey: cacheKey,
      artist: cleanArtist,
      album: cleanAlbum,
      title: cleanTitle,
    );
    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<AnimatedArtworkResult?> _performSearch({
    required String cacheKey,
    required String artist,
    required String album,
    required String title,
  }) async {
    try {
      final cleanArtist = _cleanArtist(artist);
      final cleanAlbum = _cleanMeta(album);
      final cleanTitle = _cleanMeta(title);

      if (cleanAlbum.isNotEmpty) {
        final direct = await _queryApi(
          artist: cleanArtist,
          album: cleanAlbum,
          title: cleanTitle,
        );
        if (direct != null) {
          final resolved = await _resolveBestQuality(direct);
          debugPrint('[AnimatedArt] Hit ($cleanArtist / $cleanAlbum): ${resolved.preferredSquareUrl}');
          _putCache(cacheKey, resolved);
          return resolved;
        }
      }

      // Fallback: artwork.m8tec.top requires an exact Apple Music album name.
      // When album is missing or returns 404 (e.g. Deluxe/Single/Autoplay),
      // resolve Apple Music's canonical artist + collectionName via iTunes Search.
      if (cleanTitle.isNotEmpty) {
        final itunes = await _lookupItunesAlbum(cleanArtist, cleanTitle);
        if (itunes != null) {
          final fallback = await _queryApi(
            artist: itunes.$1,
            album: itunes.$2,
            title: itunes.$3,
          );
          if (fallback != null) {
            final resolved = await _resolveBestQuality(fallback);
            debugPrint('[AnimatedArt] Hit via iTunes (${itunes.$1} / ${itunes.$2}): ${resolved.preferredSquareUrl}');
            _putCache(cacheKey, resolved);
            return resolved;
          }
        }
      }

      debugPrint('[AnimatedArt] No animated art for "$cleanArtist" / "$cleanAlbum" / "$cleanTitle"');
      _putCache(cacheKey, null);
      return null;
    } catch (e) {
      debugPrint('AnimatedArtworkService: lookup failed ($e)');
      _putCache(cacheKey, null);
      return null;
    }
  }

  Future<AnimatedArtworkResult?> _queryApi({
    required String artist,
    required String album,
    required String title,
  }) async {
    if (artist.isEmpty || album.isEmpty) return null;
    final response = await _dio.get<dynamic>(
      '/api/v1/artwork/search',
      queryParameters: {
        'artist': artist,
        'album': album,
        if (title.isNotEmpty) 'title': title,
      },
      options: Options(validateStatus: (s) => s != null && s < 500),
    );
    if (response.statusCode != 200 || response.data is! Map) return null;
    final data = response.data as Map;
    final url = data['url'] as String?;
    final urlTall = data['url_tall'] as String?;
    final result = AnimatedArtworkResult(url: url, urlTall: urlTall);
    return result.hasArtwork ? result : null;
  }

  /// Resolves an HLS master playlist to its best universal H.264 (avc1) variant
  /// (e.g. 1080x1080) so players don't get stuck on the 360x360 ABR starting tier.
  Future<AnimatedArtworkResult> _resolveBestQuality(
      AnimatedArtworkResult result) async {
    final masterUrl = result.preferredSquareUrl;
    if (masterUrl == null || !masterUrl.contains('.m3u8')) return result;
    try {
      final response = await _dio.get<String>(
        masterUrl,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (response.statusCode != 200 || response.data == null) return result;
      final best = pickBestHlsVariant(response.data!, masterUrl);
      if (best == null) return result;
      return AnimatedArtworkResult(url: best, urlTall: result.urlTall);
    } catch (_) {
      return result;
    }
  }

  /// Picks the highest-quality H.264 (`avc1`) variant from an HLS master
  /// playlist (falling back to any codec if no `avc1` variant is present).
  @visibleForTesting
  static String? pickBestHlsVariant(String m3u8Text, String baseUrl) {
    final lines = m3u8Text.split(RegExp(r'\r?\n'));
    final baseUri = Uri.parse(baseUrl);

    final variants = <_HlsVariant>[];
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;

      String? uriLine;
      for (int j = i + 1; j < lines.length; j++) {
        final candidate = lines[j].trim();
        if (candidate.isEmpty) continue;
        if (candidate.startsWith('#')) continue;
        uriLine = candidate;
        break;
      }
      if (uriLine == null) continue;

      final resMatch = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
      final width = resMatch != null ? int.tryParse(resMatch.group(1)!) ?? 0 : 0;
      final height =
          resMatch != null ? int.tryParse(resMatch.group(2)!) ?? 0 : 0;
      final bwMatch = RegExp(r'(?:^|,)BANDWIDTH=(\d+)').firstMatch(line);
      final bandwidth =
          bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
      final codecsMatch = RegExp(r'CODECS="([^"]+)"').firstMatch(line);
      final codecs = codecsMatch?.group(1) ?? '';
      final isAvc1 = codecs.toLowerCase().contains('avc1');

      final resolvedUri = baseUri.resolve(uriLine).toString();
      variants.add(_HlsVariant(
        url: resolvedUri,
        pixels: width * height,
        bandwidth: bandwidth,
        isAvc1: isAvc1,
      ));
    }

    if (variants.isEmpty) return null;

    final avcVariants = variants.where((v) => v.isAvc1).toList();
    final pool = avcVariants.isNotEmpty ? avcVariants : variants;
    pool.sort((a, b) {
      final pxCmp = b.pixels.compareTo(a.pixels);
      if (pxCmp != 0) return pxCmp;
      return b.bandwidth.compareTo(a.bandwidth);
    });
    return pool.first.url;
  }

  Future<(String, String, String)?> _lookupItunesAlbum(
      String artist, String title) async {
    try {
      final response = await _dio.get<dynamic>(
        'https://itunes.apple.com/search',
        queryParameters: {
          'term': '$artist $title',
          'entity': 'song',
          'limit': 1,
        },
        options: Options(
          responseType: ResponseType.json,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (response.statusCode != 200) return null;
      final dynamic body = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
      if (body is! Map) return null;
      final results = body['results'];
      if (results is! List || results.isEmpty) return null;
      final first = results.first;
      if (first is! Map) return null;
      final a = first['artistName']?.toString().trim() ?? '';
      final alb = first['collectionName']?.toString().trim() ?? '';
      final t = first['trackName']?.toString().trim() ?? title;
      if (a.isEmpty || alb.isEmpty) return null;
      return (a, alb, t);
    } catch (_) {
      return null;
    }
  }

  static String _cleanArtist(String input) {
    return input
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .split(RegExp(r'\s*[,&]\s*|\s+(?:feat\.?|ft\.?|with)\s+',
            caseSensitive: false))
        .first
        .trim();
  }

  static String _cleanMeta(String input) {
    return input
        .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
        .replaceAll(RegExp(r'\s+-\s+(?:Single|EP)$', caseSensitive: false), '')
        .trim();
  }

  void _putCache(String key, AnimatedArtworkResult? value) {
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  void clearCache() => _cache.clear();
}

class _HlsVariant {
  final String url;
  final int pixels;
  final int bandwidth;
  final bool isAvc1;

  const _HlsVariant({
    required this.url,
    required this.pixels,
    required this.bandwidth,
    required this.isAvc1,
  });
}

