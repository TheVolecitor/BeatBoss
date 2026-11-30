import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:yaml/yaml.dart';
import '../models/addon_models.dart';
import 'user_addon_handler.dart';

/// Inbuilt addon for LRCLIB (synced lyrics database).
/// https://lrclib.net/docs
class LrcLibAddonHandler extends UserAddonHandler {
  final Dio _dio = Dio(BaseOptions(
    baseUrl: 'https://lrclib.net/api',
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 20),
    headers: kIsWeb ? {} : {
      'accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7',
      'accept-encoding': 'gzip, deflate, br, zstd',
      'accept-language': 'en-US,en;q=0.9',
      'cache-control': 'max-age=0',
      'connection': 'keep-alive',
      'host': 'lrclib.net',
      'sec-ch-ua': '"Google Chrome";v="147", "Not.A/Brand";v="8", "Chromium";v="147"',
      'sec-ch-ua-mobile': '?0',
      'sec-ch-ua-platform': '"Windows"',
      'sec-fetch-dest': 'document',
      'sec-fetch-mode': 'navigate',
      'sec-fetch-site': 'none',
      'sec-fetch-user': '?1',
      'upgrade-insecure-requests': '1',
      'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36',
    },

  ));

  @override
  AddonManifest get manifest => AddonManifest(
        id: 'net.lrclib',
        name: 'LRCLIB',
        version: '1.0.0',
        description: 'Synced lyrics database. Provides high-quality lyrics for millions of tracks.',
        icon: null,
        resources: [AddonResource.lyrics],
        types: ['track'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        baseUrl: null,
        installedAt: DateTime(2024, 1, 1),
        isBuiltIn: true,
      );

  @override
  Future<AddonSearchResult?> search(String query) async => null;

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async => null;

  @override
  Future<String?> getLyrics(String artist, String title,
      {String? album, int? duration, String? trackId}) async {
    final durSeconds = duration != null && duration > 10000
        ? duration ~/ 1000
        : duration;
    try {
      // 1. Try exact match first (/get)
      final response = await _dio.get('/get', queryParameters: {
        'artist_name': artist,
        'track_name': title,
        if (album != null && album.isNotEmpty) 'album_name': album,
        if (durSeconds != null && durSeconds > 0) 'duration': durSeconds,
      });

      if (response.statusCode == 200 && response.data != null) {
        final text = _extractLyrics(response.data);
        if (text != null && text.trim().isNotEmpty) return text;
      }
    } catch (e) {
      if (e is! DioException || e.response?.statusCode != 404) {
        print('[LRCLIB] getLyrics error: $e');
      }
    }
    return _searchFallback(artist, title);
  }

  /// Extracts Enhanced LRC from `lyricsfile` when `hasWordSync` is true,
  /// otherwise falls back to `syncedLyrics` or `plainLyrics`.
  String? _extractLyrics(dynamic data) {
    if (data is! Map) return null;
    if (data['hasWordSync'] == true && data['lyricsfile'] != null) {
      final enhanced = lyricsfileToEnhancedLrc(data['lyricsfile'].toString());
      if (enhanced != null && enhanced.trim().isNotEmpty) {
        return enhanced;
      }
    }
    final text = (data['syncedLyrics'] ?? data['plainLyrics'])?.toString();
    if (text != null && text.trim().isNotEmpty) return text;
    return null;
  }

  /// Converts LRCLIB `lyricsfile` YAML (with `lines[].words[]`) to Enhanced LRC
  /// format: `[mm:ss.mmm] <mm:ss.mmm>word1 <mm:ss.mmm>word2`.
  @visibleForTesting
  static String? lyricsfileToEnhancedLrc(String yamlText) {
    try {
      final doc = loadYaml(yamlText);
      if (doc is! YamlMap) return null;
      final lines = doc['lines'];
      if (lines is! YamlList || lines.isEmpty) return null;

      final buffer = StringBuffer();
      var hasAnyWord = false;

      for (final line in lines) {
        if (line is! YamlMap) continue;
        final words = line['words'];
        if (words is! YamlList || words.isEmpty) {
          final lineMs = _readMs(line['start_ms'] ?? line['start'] ?? line['time']);
          final lineText = line['text']?.toString() ?? '';
          if (lineMs != null && lineText.isNotEmpty) {
            buffer.writeln('${_formatBracketTag(lineMs)} $lineText');
          }
          continue;
        }

        final firstWordMs =
            _readMs(words.first['start_ms'] ?? words.first['start'] ?? words.first['time']);
        final lineMs = _readMs(line['start_ms'] ?? line['start'] ?? line['time']) ??
            firstWordMs;
        if (lineMs == null) continue;

        final lineBuf = StringBuffer(_formatBracketTag(lineMs));
        lineBuf.write(' ');
        var lineHasWords = false;

        for (final word in words) {
          if (word is! YamlMap) continue;
          final wMs = _readMs(word['start_ms'] ?? word['start'] ?? word['time']);
          final wText = word['text']?.toString() ?? '';
          if (wMs == null || wText.isEmpty) continue;
          lineBuf.write('${_formatAngleTag(wMs)}$wText');
          lineHasWords = true;
          hasAnyWord = true;
        }

        if (lineHasWords) {
          buffer.writeln(lineBuf.toString());
        }
      }

      if (!hasAnyWord) return null;
      return buffer.toString().trimRight();
    } catch (e) {
      print('[LRCLIB] lyricsfile parse error: $e');
      return null;
    }
  }

  static int? _readMs(dynamic raw) {
    if (raw is int) return raw;
    if (raw is double) return raw.round();
    if (raw is String) return num.tryParse(raw)?.round();
    return null;
  }

  static String _formatBracketTag(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final minutes = (safe ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
    final millis = (safe % 1000).toString().padLeft(3, '0');
    return '[$minutes:$seconds.$millis]';
  }

  static String _formatAngleTag(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final minutes = (safe ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((safe % 60000) ~/ 1000).toString().padLeft(2, '0');
    final millis = (safe % 1000).toString().padLeft(3, '0');
    return '<$minutes:$seconds.$millis>';
  }

  String _cleanQueryPart(String input) {
    return input
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
        .replaceAll(RegExp(r'\s+(feat\.?|ft\.?|with)\s+.*$', caseSensitive: false), '')
        .trim();
  }

  Future<String?> _searchFallback(String artist, String title) async {
    final primaryArtist = artist.split(RegExp(r'\s*[,&]\s*')).first.trim();
    final queries = <String>{
      '$artist $title'.trim(),
      '${_cleanQueryPart(primaryArtist)} ${_cleanQueryPart(title)}'.trim(),
      _cleanQueryPart(title),
    }..removeWhere((q) => q.isEmpty);

    for (final q in queries) {
      try {
        final response = await _dio.get('/search', queryParameters: {'q': q});
        if (response.statusCode == 200 &&
            response.data is List &&
            (response.data as List).isNotEmpty) {
          final list = response.data as List;
          // Prefer a record with word-level sync when available.
          for (final item in list) {
            if (item is Map && item['hasWordSync'] == true) {
              final text = _extractLyrics(item);
              if (text != null) return text;
            }
          }
          for (final item in list) {
            final text = _extractLyrics(item);
            if (text != null) return text;
          }
        }
      } catch (e) {
        print('[LRCLIB] searchFallback error: $e');
      }
    }
    return null;
  }
}
