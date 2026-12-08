import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../models/addon_models.dart';
import '../utils/web_cors_proxy.dart';
import 'user_addon_handler.dart';

/// Built-in addon for Megalobiz LRC lyrics (kept lowest priority due to strict rate limits).
class MegalobizLyricsAddonHandler extends UserAddonHandler {
  final Dio _dio = attachWebCorsProxy(Dio(BaseOptions(
    baseUrl: 'https://www.megalobiz.com',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
    headers: kIsWeb
        ? {}
        : {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          },
  )));

  final Map<String, String?> _cache = {};

  @override
  AddonManifest get manifest => AddonManifest(
        id: 'com.megalobiz.lyrics',
        name: 'Megalobiz Lyrics',
        version: '1.0.0',
        description: 'Fallback synced LRC lyrics from Megalobiz.',
        icon: null,
        resources: [AddonResource.lyrics],
        types: ['track'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        baseUrl: null,
        installedAt: DateTime(2024, 1, 5),
        isBuiltIn: true,
      );

  @override
  Future<AddonSearchResult?> search(String query) async => null;

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async => null;

  @override
  Future<String?> getLyrics(String artist, String title,
      {String? album, int? duration, String? trackId}) async {
    final cacheKey = '${artist.toLowerCase()}|${title.toLowerCase()}';
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey];

    try {
      final query = '$artist $title'.trim();
      final searchRes = await _dio.get<String>(
        '/search/all',
        queryParameters: {
          'qry': query,
          'searchButton.x': 0,
          'searchButton.y': 0,
        },
        options: Options(responseType: ResponseType.plain),
      );

      final html = searchRes.data;
      if (html == null || html.isEmpty) {
        _cache[cacheKey] = null;
        return null;
      }

      final hrefMatch = RegExp(r'href="(/lrc/maker/[^"]+)"').firstMatch(html);
      if (hrefMatch == null) {
        _cache[cacheKey] = null;
        return null;
      }

      final pageRes = await _dio.get<String>(
        hrefMatch.group(1)!,
        options: Options(responseType: ResponseType.plain),
      );
      final pageHtml = pageRes.data;
      if (pageHtml == null || pageHtml.isEmpty) {
        _cache[cacheKey] = null;
        return null;
      }

      final detailsMatch = RegExp(
        r'<div[^>]*class="[^"]*lyrics_details[^"]*"[^>]*>([\s\S]*?)</div>',
        caseSensitive: false,
      ).firstMatch(pageHtml);

      if (detailsMatch != null) {
        final raw = detailsMatch
            .group(1)!
            .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .replaceAll('&amp;', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&#39;', "'")
            .replaceAll('&apos;', "'")
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .trim();
        if (raw.isNotEmpty) {
          _cache[cacheKey] = raw;
          return raw;
        }
      }
    } catch (e) {
      print('[MegalobizLyrics] getLyrics error: $e');
    }

    _cache[cacheKey] = null;
    return null;
  }
}

