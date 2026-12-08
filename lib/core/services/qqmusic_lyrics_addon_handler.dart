import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../models/addon_models.dart';
import '../utils/web_cors_proxy.dart';
import 'user_addon_handler.dart';

/// Built-in addon for QQ Music synced lyrics.
class QqMusicLyricsAddonHandler extends UserAddonHandler {
  final Dio _dio = attachWebCorsProxy(Dio(BaseOptions(
    baseUrl: 'https://c.y.qq.com',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
    headers: kIsWeb
        ? {}
        : {
            'Referer': 'https://y.qq.com/',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
          },
  )));

  final Map<String, String?> _cache = {};
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  AddonManifest get manifest => AddonManifest(
        id: 'com.qqmusic.lyrics',
        name: 'QQ Music Lyrics',
        version: '1.0.0',
        description: 'Synced LRC lyrics from QQ Music.',
        icon: null,
        resources: [AddonResource.lyrics],
        types: ['track'],
        contentType: AddonContentType.music,
        addonType: AddonType.user,
        baseUrl: null,
        installedAt: DateTime(2024, 1, 3),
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
      String? songmid;
      try {
        final searchRes = await _dio.get(
          '/soso/fcgi-bin/client_search_cp',
          queryParameters: {'w': query, 'format': 'json', 'n': 5},
        );
        final searchData = _asMap(searchRes.data);
        final list = searchData?['data']?['song']?['list'];
        if (list is List && list.isNotEmpty) {
          songmid = list.first['songmid']?.toString();
        }
      } catch (_) {}

      if (songmid == null || songmid.isEmpty) {
        final smartRes = await _dio.get(
          '/splcloud/fcgi-bin/smartbox_new.fcg',
          queryParameters: {'key': query, 'format': 'json'},
        );
        final smartData = _asMap(smartRes.data);
        final itemList = smartData?['data']?['song']?['itemlist'];
        if (itemList is List && itemList.isNotEmpty) {
          songmid = itemList.first['mid']?.toString();
        }
      }

      if (songmid == null || songmid.isEmpty) {
        _cache[cacheKey] = null;
        return null;
      }

      await _throttle();
      final lyricRes = await _dio.get(
        '/lyric/fcgi-bin/fcg_query_lyric_new.fcg',
        queryParameters: {
          'songmid': songmid,
          'format': 'json',
          'nobase64': 0,
        },
      );
      final lyricData = _asMap(lyricRes.data);
      final encoded = lyricData?['lyric']?.toString();
      if (encoded != null && encoded.trim().isNotEmpty) {
        final decoded = utf8.decode(base64.decode(encoded.trim()), allowMalformed: true);
        if (decoded.trim().isNotEmpty) {
          _cache[cacheKey] = decoded;
          return decoded;
        }
      }
    } catch (e) {
      print('[QQMusicLyrics] getLyrics error: $e');
    }

    _cache[cacheKey] = null;
    return null;
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      var raw = data.trim();
      // Handle JSONP wrapper if returned despite format=json
      final start = raw.indexOf('{');
      final end = raw.lastIndexOf('}');
      if (start >= 0 && end > start) {
        raw = raw.substring(start, end + 1);
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }
}

