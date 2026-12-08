import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../models/addon_models.dart';
import '../utils/web_cors_proxy.dart';
import 'user_addon_handler.dart';

/// Built-in addon for NetEase Cloud Music lyrics (supports word-level .yrc and .lrc).
class NetEaseLyricsAddonHandler extends UserAddonHandler {
  final Dio _dio = attachWebCorsProxy(Dio(BaseOptions(
    baseUrl: 'https://music.163.com',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
    headers: kIsWeb
        ? {}
        : {
            'Referer': 'https://music.163.com/',
            'Cookie': 'os=pc; appver=2.9.7',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
  )));

  final Map<String, String?> _cache = {};
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  AddonManifest get manifest => AddonManifest(
        id: 'com.netease.lyrics',
        name: 'NetEase Lyrics',
        version: '1.0.0',
        description:
            'Synced & word-by-word lyrics from NetEase Cloud Music.',
        icon: null,
        resources: [AddonResource.lyrics],
        types: ['track'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        baseUrl: null,
        installedAt: DateTime(2024, 1, 2),
        isBuiltIn: true,
      );

  @override
  Future<AddonSearchResult?> search(String query) async => null;

  @override
  Future<AddonStreamResult?> getStreamResult(String trackId) async => null;

  Future<void> _throttle() async {
    final elapsed = DateTime.now().difference(_lastRequest);
    const minGap = Duration(milliseconds: 350);
    if (elapsed < minGap) {
      await Future.delayed(minGap - elapsed);
    }
    _lastRequest = DateTime.now();
  }

  @override
  Future<String?> getLyrics(String artist, String title,
      {String? album, int? duration, String? trackId}) async {
    final cacheKey = '${artist.toLowerCase()}|${title.toLowerCase()}';
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey];

    try {
      await _throttle();
      final query = '$artist $title'.trim();
      final searchRes = await _dio.post(
        '/api/cloudsearch/pc',
        queryParameters: {'s': query, 'type': 1, 'limit': 5, 'offset': 0},
      );
      final searchData = _asMap(searchRes.data);
      final result = searchData?['result'];
      if (result is! Map) {
        _cache[cacheKey] = null;
        return null;
      }
      final songs = result['songs'];
      if (songs is! List || songs.isEmpty) {
        _cache[cacheKey] = null;
        return null;
      }

      final songId = songs.first['id'];
      if (songId == null) {
        _cache[cacheKey] = null;
        return null;
      }

      await _throttle();
      final lyricRes = await _dio.get(
        '/api/song/lyric',
        queryParameters: {
          'id': songId,
          'lv': 1,
          'kv': 1,
          'tv': -1,
          'yv': 1,
        },
      );
      final lyricData = _asMap(lyricRes.data);
      if (lyricData == null) {
        _cache[cacheKey] = null;
        return null;
      }

      final yrcRaw = lyricData['yrc']?['lyric']?.toString();
      if (yrcRaw != null && yrcRaw.trim().isNotEmpty) {
        final enhanced = _yrcToEnhancedLrc(yrcRaw);
        if (enhanced != null && enhanced.trim().isNotEmpty) {
          _cache[cacheKey] = enhanced;
          return enhanced;
        }
      }

      final lrcRaw = lyricData['lrc']?['lyric']?.toString();
      if (lrcRaw != null && lrcRaw.trim().isNotEmpty) {
        _cache[cacheKey] = lrcRaw;
        return lrcRaw;
      }
    } catch (e) {
      print('[NetEaseLyrics] getLyrics error: $e');
    }

    _cache[cacheKey] = null;
    return null;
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

  /// Converts NetEase `.yrc` format:
  /// `[lineStartMs,lineDurMs](wordStartMs,wordDurMs,0)word...`
  /// into Enhanced LRC `[mm:ss.mmm] <mm:ss.mmm>word...`
  static String? _yrcToEnhancedLrc(String yrc) {
    final lineRe = RegExp(r'^\[(\d+),(\d+)\](.*)$');
    final wordRe = RegExp(r'\((\d+),(\d+),\d+\)([^\(]*)');
    final buffer = StringBuffer();
    var hasWords = false;

    for (final rawLine in yrc.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('{')) continue;
      final lm = lineRe.firstMatch(line);
      if (lm == null) continue;

      final lineStartMs = int.tryParse(lm.group(1)!) ?? 0;
      final rest = lm.group(3) ?? '';
      final matches = wordRe.allMatches(rest).toList();
      if (matches.isEmpty) continue;

      final lineBuf = StringBuffer('${_formatBracketTag(lineStartMs)} ');
      var lineHasText = false;
      for (final wm in matches) {
        final wStart = int.tryParse(wm.group(1)!) ?? lineStartMs;
        final wText = wm.group(3) ?? '';
        if (wText.isEmpty) continue;
        lineBuf.write('${_formatAngleTag(wStart)}$wText');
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
}

