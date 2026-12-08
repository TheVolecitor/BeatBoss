import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../models/addon_models.dart';
import '../utils/platform_helper.dart';
import '../utils/web_cors_proxy.dart';
import 'user_addon_handler.dart';

/// Built-in addon for KuGou synced lyrics.
class KugouLyricsAddonHandler extends UserAddonHandler {
  final Dio _dio = attachWebCorsProxy(Dio(BaseOptions(
    baseUrl: 'http://lyrics.kugou.com',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
  )));

  final Map<String, String?> _cache = {};

  @override
  AddonManifest get manifest => AddonManifest(
        id: 'com.kugou.lyrics',
        name: 'KuGou Lyrics',
        version: '1.0.0',
        description: 'Synced LRC lyrics from KuGou.',
        icon: null,
        resources: [AddonResource.lyrics],
        types: ['track'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        baseUrl: null,
        installedAt: DateTime(2024, 1, 4),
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
      final durationMs = duration != null && duration > 0
          ? (duration > 10000 ? duration : duration * 1000)
          : null;
      final keyword = '$artist-$title'.trim();

      final searchRes = await _dio.get(
        '/search',
        queryParameters: {
          'ver': 1,
          'man': 'yes',
          'client': 'pc',
          'keyword': keyword,
          if (durationMs != null) 'duration': durationMs,
        },
      );

      final searchData = _asMap(searchRes.data);
      final candidates = searchData?['candidates'];
      if (candidates is! List || candidates.isEmpty) {
        _cache[cacheKey] = null;
        return null;
      }

      final first = candidates.first;
      final id = first['id']?.toString();
      final accesskey = first['accesskey']?.toString();
      if (id == null || accesskey == null) {
        _cache[cacheKey] = null;
        return null;
      }

      // Try word-level .krc first on native platforms (requires dart:io zlib).
      if (!kIsWeb) {
        final krcRes = await _dio.get(
          '/download',
          queryParameters: {
            'ver': 1,
            'client': 'pc',
            'id': id,
            'accesskey': accesskey,
            'fmt': 'krc',
            'charset': 'utf8',
          },
        );
        final krcData = _asMap(krcRes.data);
        final krcEncoded = krcData?['content']?.toString();
        if (krcEncoded != null && krcEncoded.trim().isNotEmpty) {
          final enhanced = _decodeKrcToEnhancedLrc(krcEncoded.trim());
          if (enhanced != null && enhanced.trim().isNotEmpty) {
            _cache[cacheKey] = enhanced;
            return enhanced;
          }
        }
      }

      final dlRes = await _dio.get(
        '/download',
        queryParameters: {
          'ver': 1,
          'client': 'pc',
          'id': id,
          'accesskey': accesskey,
          'fmt': 'lrc',
          'charset': 'utf8',
        },
      );

      final dlData = _asMap(dlRes.data);
      final encoded = dlData?['content']?.toString();
      if (encoded != null && encoded.trim().isNotEmpty) {
        final decoded = utf8.decode(base64.decode(encoded.trim()), allowMalformed: true);
        if (decoded.trim().isNotEmpty) {
          _cache[cacheKey] = decoded;
          return decoded;
        }
      }
    } catch (e) {
      print('[KuGouLyrics] getLyrics error: $e');
    }

    _cache[cacheKey] = null;
    return null;
  }

  /// Decodes KuGou `.krc` (header `krc1` + 16-byte XOR + zlib) to Enhanced LRC.
  static String? _decodeKrcToEnhancedLrc(String b64) {
    try {
      final raw = base64.decode(b64);
      if (raw.length <= 4 ||
          raw[0] != 0x6b ||
          raw[1] != 0x72 ||
          raw[2] != 0x63 ||
          raw[3] != 0x31) {
        return null;
      }
      const key = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105];
      final xored = List<int>.generate(
        raw.length - 4,
        (i) => raw[i + 4] ^ key[i % 16],
      );
      final krcText = utf8.decode(PlatformHelper.zlibDecode(xored), allowMalformed: true);
      return _krcToEnhancedLrc(krcText);
    } catch (_) {
      return null;
    }
  }

  static String? _krcToEnhancedLrc(String krc) {
    final lineRe = RegExp(r'^\[(\d+),(\d+)\](.*)$');
    final wordRe = RegExp(r'<(\d+),(\d+),\d+>([^<]*)');
    final buffer = StringBuffer();
    var hasWords = false;

    for (final rawLine in krc.split('\n')) {
      final line = rawLine.trim();
      final lm = lineRe.firstMatch(line);
      if (lm == null) continue;

      final lineStartMs = int.tryParse(lm.group(1)!) ?? 0;
      final rest = lm.group(3) ?? '';
      final matches = wordRe.allMatches(rest).toList();
      if (matches.isEmpty) continue;

      final lineBuf = StringBuffer('${_formatBracketTag(lineStartMs)} ');
      var lineHasText = false;
      for (final wm in matches) {
        final offsetMs = int.tryParse(wm.group(1)!) ?? 0;
        final wText = wm.group(3) ?? '';
        if (wText.isEmpty) continue;
        lineBuf.write('${_formatAngleTag(lineStartMs + offsetMs)}$wText');
        lineHasText = true;
        hasWords = true;
      }
      if (lineHasText) {
        buffer.writeln(lineBuf.toString());
      }
    }

    if (!hasWords) return null;
    return buffer.toString().trimRight();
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

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }
}

