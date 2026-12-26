import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/models.dart';
import '../services/diagnostic_log_service.dart';
import 'discovery_models.dart';
import 'discovery_provider.dart';

/// No-auth Tidal storefront discovery provider using Tidal's public web client
/// token (`X-Tidal-Token`) against `api.tidal.com/v1`.
class TidalDiscoveryProvider implements DiscoveryProvider {
  static const _base = 'https://api.tidal.com/v1';
  static const _defaultWebToken = 'txNoH4kkV41MfH25';
  static const _timeout = Duration(seconds: 12);

  final http.Client _client;
  final String _webToken;

  TidalDiscoveryProvider({
    http.Client? client,
    String webToken = _defaultWebToken,
  })  : _client = client ?? http.Client(),
        _webToken = webToken;

  @override
  DiscoveryProviderId get id => DiscoveryProviderId.tidal;

  @override
  Future<DiscoveryFeed> fetchFeed({
    String? moodId,
    String country = 'US',
  }) async {
    final cc = country.toUpperCase();
    final moodsRes = await _fetchMoodOrGenrePage('pages/moods', cc, prefix: 'm_');
    final moods = moodsRes.isNotEmpty ? moodsRes : kDefaultDiscoveryMoods;
    const genres = <DiscoveryMood>[];

    if (moodId != null && moodId.isNotEmpty) {
      final selected = moods.firstWhere(
        (m) => m.id == moodId,
        orElse: () => DiscoveryMood(id: moodId, title: moodId, query: moodId),
      );
      final pagePath = selected.browseId;
      if (pagePath != null && pagePath.isNotEmpty) {
        final pageJson = await _getJson(
          '$_base/pages/$pagePath?countryCode=$cc&deviceType=BROWSER',
        );
        final sections = _parsePageRows(pageJson);
        if (sections.isNotEmpty) {
          return DiscoveryFeed(
            provider: id,
            moodId: moodId,
            moods: moods,
            genres: genres,
            sections: sections,
            fetchedAt: DateTime.now(),
          );
        }
      }

      return DiscoveryFeed(
        provider: id,
        moodId: moodId,
        moods: moods,
        genres: genres,
        sections: const [],
        fetchedAt: DateTime.now(),
      );
    }

    final pages = await Future.wait([
      _getJson('$_base/pages/explore?countryCode=$cc&deviceType=BROWSER'),
      _getJson('$_base/pages/home?countryCode=$cc&deviceType=BROWSER'),
    ]);
    final sections = <DiscoverySection>[];
    final seenTitles = <String>{};
    for (final page in pages) {
      for (final sec in _parsePageRows(page)) {
        if (seenTitles.add(sec.title.toLowerCase())) {
          sections.add(sec);
        }
      }
    }

    return DiscoveryFeed(
      provider: id,
      moods: moods,
      genres: genres,
      sections: sections,
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<Track>> fetchPlaylistTracks(
    DiscoveryPlaylist playlist, {
    String country = 'US',
  }) async {
    final cc = country.toUpperCase();
    final isAlbum = playlist.browseId == 'album';
    final url = isAlbum
        ? '$_base/albums/${Uri.encodeComponent(playlist.id)}/tracks?countryCode=$cc&limit=50'
        : '$_base/playlists/${Uri.encodeComponent(playlist.id)}/items?countryCode=$cc&limit=50';
    final json = await _getJson(url);
    final items = json?['items'];
    if (items is! List) return const [];
    final unwrapped = items.map((e) {
      if (e is Map && e['item'] is Map) return e['item'];
      return e;
    }).toList();
    return _parseTracks(unwrapped, fallbackCover: playlist.coverUrl);
  }

  Future<List<DiscoveryMood>> _fetchMoodOrGenrePage(
    String page,
    String cc, {
    required String prefix,
  }) async {
    final json = await _getJson(
      '$_base/$page?countryCode=$cc&deviceType=BROWSER',
    );
    final rows = json?['rows'];
    if (rows is! List) return const [];
    final out = <DiscoveryMood>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final modules = row['modules'];
      if (modules is! List) continue;
      for (final mod in modules) {
        if (mod is! Map) continue;
        final paged = mod['pagedList'];
        final items = paged is Map ? paged['items'] : null;
        if (items is! List) continue;
        for (final item in items) {
          if (item is! Map) continue;
          final title = item['title']?.toString().trim() ?? '';
          final apiPath = item['apiPath']?.toString().trim() ?? '';
          if (title.isEmpty || apiPath.isEmpty) continue;
          if (_isExcludedCategory(title, apiPath)) continue;
          final slug = apiPath.replaceFirst(RegExp(r'^pages/'), '');
          out.add(DiscoveryMood(
            id: '$prefix$slug',
            title: title,
            query: title,
            browseId: slug,
          ));
          if (out.length >= 16) return out;
        }
      }
    }
    return out;
  }

  static bool _isExcludedCategory(String title, [String apiPath = '']) {
    final t = title.toLowerCase();
    final p = apiPath.toLowerCase();
    return t.contains('video') ||
        t.contains('magazine') ||
        t.contains('record label') ||
        t.contains('artist experience') ||
        p.contains('magazine') ||
        p.contains('record_label') ||
        p.contains('record-label') ||
        p.contains('artist_experience') ||
        p.contains('artist-experience');
  }

  List<DiscoverySection> _parsePageRows(Map<String, dynamic>? pageJson) {
    final rows = pageJson?['rows'];
    if (rows is! List) return const [];
    final sections = <DiscoverySection>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is! Map) continue;
      final modules = row['modules'];
      if (modules is! List) continue;
      for (final mod in modules) {
        if (mod is! Map) continue;
        final title = mod['title']?.toString().trim() ?? '';
        final modType = mod['type']?.toString().toUpperCase() ?? '';
        if (_isExcludedCategory(title) || modType.contains('VIDEO')) {
          continue;
        }
        final paged = mod['pagedList'];
        final rawItems = (paged is Map ? paged['items'] : null) ??
            mod['items'] ??
            mod['highlights'];
        final items = rawItems is List
            ? rawItems
                .map((e) => (e is Map && e['item'] is Map) ? e['item'] : e)
                .toList()
            : null;
        if (items == null || items.isEmpty) continue;

        final playlists = <DiscoveryPlaylist>[];
        final tracks = <Track>[];
        for (final item in items) {
          if (item is! Map) continue;
          if (item['type']?.toString().toUpperCase() == 'VIDEO' ||
              item.containsKey('videoId') ||
              (item.containsKey('imageId') && !item.containsKey('uuid'))) {
            continue;
          }
          if (item.containsKey('uuid')) {
            playlists.addAll(_parsePlaylists([item]));
          } else if (item.containsKey('numberOfTracks') ||
              item.containsKey('releaseDate')) {
            playlists.addAll(_parseAlbums([item]));
          } else if (item.containsKey('duration') && item.containsKey('title')) {
            tracks.addAll(_parseTracks([item]));
          }
        }
        if (playlists.isEmpty && tracks.isEmpty) continue;
        sections.add(DiscoverySection(
          id: 'tidal_sec_${sections.length}',
          title: title.isNotEmpty ? title : 'Featured',
          playlists: playlists,
          tracks: tracks,
        ));
      }
    }
    return sections;
  }

  List<DiscoveryPlaylist> _parsePlaylists(dynamic rawList) {
    if (rawList is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final uuid = item['uuid']?.toString() ?? '';
      final title = item['title']?.toString().trim() ?? '';
      if (uuid.isEmpty || title.isEmpty) continue;
      final count = item['numberOfTracks'] is int
          ? item['numberOfTracks'] as int
          : int.tryParse(item['numberOfTracks']?.toString() ?? '');
      final image = _tidalImage(
        (item['squareImage'] ?? item['image'])?.toString(),
      );
      out.add(DiscoveryPlaylist(
        id: uuid,
        title: title,
        subtitle: count != null ? '$count tracks' : 'Tidal Playlist',
        coverUrl: image,
        provider: id,
        trackCount: count,
      ));
    }
    return out;
  }

  List<DiscoveryPlaylist> _parseAlbums(dynamic rawList) {
    if (rawList is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final aid = item['id']?.toString() ?? '';
      final title = item['title']?.toString().trim() ?? '';
      if (aid.isEmpty || title.isEmpty) continue;
      final artistObj = item['artist'];
      final artist =
          artistObj is Map ? artistObj['name']?.toString() ?? '' : '';
      out.add(DiscoveryPlaylist(
        id: aid,
        title: title,
        subtitle: artist.isNotEmpty ? artist : 'Album',
        coverUrl: _tidalImage(item['cover']?.toString()),
        provider: id,
        browseId: 'album',
      ));
    }
    return out;
  }

  List<Track> _parseTracks(dynamic rawList, {String? fallbackCover}) {
    if (rawList is! List) return const [];
    final out = <Track>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final tid = item['id']?.toString() ?? '';
      final title = item['title']?.toString().trim() ?? '';
      if (tid.isEmpty || title.isEmpty) continue;
      final artistObj = item['artist'];
      final artistsList = item['artists'];
      var artist = artistObj is Map ? artistObj['name']?.toString().trim() : null;
      if ((artist == null || artist.isEmpty) && artistsList is List && artistsList.isNotEmpty) {
        artist = artistsList
            .whereType<Map>()
            .map((a) => a['name']?.toString().trim() ?? '')
            .where((n) => n.isNotEmpty)
            .join(', ');
      }
      final albumObj = item['album'];
      final albumTitle =
          albumObj is Map ? albumObj['title']?.toString().trim() : null;
      final cover = (albumObj is Map
              ? _tidalImage(albumObj['cover']?.toString())
              : null) ??
          fallbackCover;
      final dur = item['duration'] is int
          ? item['duration'] as int
          : int.tryParse(item['duration']?.toString() ?? '');
      final isrc = item['isrc']?.toString().trim();

      out.add(Track(
        id: 'td_$tid',
        title: title,
        artist: (artist != null && artist.isNotEmpty) ? artist : 'Unknown Artist',
        albumTitle: albumTitle,
        albumCover: cover,
        duration: dur,
        addonId: id.addonTag,
        addonTrackId: tid,
        isrc: (isrc != null && isrc.isNotEmpty) ? isrc : null,
      ));
    }
    return out;
  }

  Future<Map<String, dynamic>?> _getJson(String url) async {
    try {
      final resp = await _client.get(Uri.parse(url), headers: {
        'x-tidal-token': _webToken,
        'Accept': 'application/json',
      }).timeout(_timeout);
      if (resp.statusCode != 200) {
        DiagnosticLogService.logWarning(
          '[Discovery:Tidal] HTTP ${resp.statusCode} for $url',
        );
        return null;
      }
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      DiagnosticLogService.logError('[Discovery:Tidal] Request failed ($url): $e');
      return null;
    }
  }

  static String? _tidalImage(String? uuid) {
    if (uuid == null || uuid.isEmpty) return null;
    if (uuid.startsWith('http')) return uuid;
    final path = uuid.replaceAll('-', '/');
    return 'https://resources.tidal.com/images/$path/640x640.jpg';
  }
}

