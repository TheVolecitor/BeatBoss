import 'dart:convert';
import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'discovery_models.dart';
import 'discovery_provider.dart';

class DeezerDiscoveryProvider implements DiscoveryProvider {
  static const _base = 'https://api.deezer.com';
  static const _timeout = Duration(seconds: 12);

  final http.Client _client;

  DeezerDiscoveryProvider({http.Client? client})
      : _client = client ?? http.Client();

  @override
  DiscoveryProviderId get id => DiscoveryProviderId.deezer;

  @override
  Future<DiscoveryFeed> fetchFeed({
    String? moodId,
    String country = 'US',
  }) async {
    final genres = await _fetchGenres();
    const moods = kDefaultDiscoveryMoods;

    if (moodId != null && moodId.isNotEmpty) {
      final all = [...moods, ...genres];
      final selected = all.firstWhere(
        (m) => m.id == moodId,
        orElse: () => DiscoveryMood(id: moodId, title: moodId, query: moodId),
      );
      final isGenre = genres.any((g) => g.id == selected.id);
      final genreId = isGenre ? (selected.genreId ?? int.tryParse(selected.id)) : null;
      final results = await Future.wait([
        if (genreId != null)
          _getJson('$_base/chart/$genreId/tracks?limit=25')
        else
          _getJson(
              '$_base/search/track?q=${Uri.encodeQueryComponent(selected.query)}&limit=25'),
        _getJson(
            '$_base/search/playlist?q=${Uri.encodeQueryComponent(selected.title)}&limit=15'),
      ]);

      var tracks = _parseTracks(results[0]?['data']);
      if (tracks.isEmpty) {
        final fallback = await _getJson(
          '$_base/search/track?q=${Uri.encodeQueryComponent(selected.title)}&limit=25',
        );
        tracks = _parseTracks(fallback?['data']);
      }
      final playlists = _parsePlaylists(results[1]?['data']);

      return DiscoveryFeed(
        provider: id,
        moodId: moodId,
        moods: moods,
        genres: genres,
        sections: [
          if (playlists.isNotEmpty)
            DiscoverySection(
              id: 'deezer_mood_playlists',
              title: '${selected.title} Playlists',
              playlists: playlists,
            ),
          if (tracks.isNotEmpty)
            DiscoverySection(
              id: 'deezer_mood_tracks',
              title: '${selected.title} Tracks',
              tracks: tracks,
            ),
        ],
        fetchedAt: DateTime.now(),
      );
    }

    final results = await Future.wait([
      _getJson('$_base/chart/0?limit=20'),
      _getJson('$_base/editorial/0/releases?limit=15'),
      _getJson('$_base/editorial/0/selection?limit=15'),
    ]);

    final chart = results[0];
    final chartTracks = _parseTracks(chart?['tracks']?['data']);
    final chartPlaylists = _parsePlaylists(chart?['playlists']?['data']);
    final chartAlbums = _parseAlbumsAsPlaylists(chart?['albums']?['data']);
    final newReleases = _parseAlbumsAsPlaylists(results[1]?['data']);
    final editorialSelection = _parseAlbumsAsPlaylists(results[2]?['data']);

    return DiscoveryFeed(
      provider: id,
      moods: moods,
      genres: genres,
      sections: [
        if (chartPlaylists.isNotEmpty)
          DiscoverySection(
            id: 'deezer_top_playlists',
            title: 'Top Playlists',
            subtitle: 'Curated & trending on Deezer',
            playlists: chartPlaylists,
          ),
        if (newReleases.isNotEmpty)
          DiscoverySection(
            id: 'deezer_new_releases',
            title: 'New Releases',
            subtitle: 'Fresh albums & singles',
            playlists: newReleases,
          ),
        if (chartTracks.isNotEmpty)
          DiscoverySection(
            id: 'deezer_top_tracks',
            title: 'Top Charts',
            subtitle: 'Most played worldwide',
            tracks: chartTracks,
          ),
        if (chartAlbums.isNotEmpty)
          DiscoverySection(
            id: 'deezer_top_albums',
            title: 'Trending Albums',
            playlists: chartAlbums,
          ),
        if (editorialSelection.isNotEmpty)
          DiscoverySection(
            id: 'deezer_editorial_selection',
            title: 'Editorial Picks',
            playlists: editorialSelection,
          ),
      ],
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<Track>> fetchPlaylistTracks(
    DiscoveryPlaylist playlist, {
    String country = 'US',
  }) async {
    final isAlbum = playlist.browseId == 'album';
    final url = isAlbum
        ? '$_base/album/${Uri.encodeComponent(playlist.id)}/tracks?limit=50'
        : '$_base/playlist/${Uri.encodeComponent(playlist.id)}/tracks?limit=50';
    final json = await _getJson(url);
    return _parseTracks(
      json?['data'],
      fallbackCover: playlist.coverUrl,
      fallbackAlbum: isAlbum ? playlist.title : null,
    );
  }

  Future<List<DiscoveryMood>> _fetchGenres() async {
    final json = await _getJson('$_base/genre');
    final data = json?['data'];
    if (data is! List) return const [];
    final moods = <DiscoveryMood>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final gid = raw['id'];
      final name = raw['name']?.toString().trim() ?? '';
      if (gid == null || gid.toString() == '0' || name.isEmpty) continue;
      moods.add(DiscoveryMood(
        id: gid.toString(),
        title: name,
        query: name,
        genreId: gid is int ? gid : int.tryParse(gid.toString()),
      ));
      if (moods.length >= 14) break;
    }
    return moods;
  }

  Future<Map<String, dynamic>?> _getJson(String url) async {
    try {
      final resp = await _client
          .get(Uri.parse(url), headers: {'Accept': 'application/json'})
          .timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  List<Track> _parseTracks(
    dynamic rawList, {
    String? fallbackCover,
    String? fallbackAlbum,
  }) {
    if (rawList is! List) return const [];
    final tracks = <Track>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final trackId = item['id']?.toString() ?? '';
      final title = item['title']?.toString().trim() ?? '';
      if (trackId.isEmpty || title.isEmpty) continue;

      final artistObj = item['artist'];
      final artist = artistObj is Map
          ? (artistObj['name']?.toString().trim() ?? 'Unknown Artist')
          : 'Unknown Artist';
      final albumObj = item['album'];
      final albumTitle = albumObj is Map
          ? albumObj['title']?.toString().trim()
          : fallbackAlbum;
      final cover = (albumObj is Map
              ? (albumObj['cover_big'] ??
                  albumObj['cover_xl'] ??
                  albumObj['cover_medium'] ??
                  albumObj['cover'])
              : null)
          ?.toString() ??
          fallbackCover;
      final dur = item['duration'] is int
          ? item['duration'] as int
          : int.tryParse(item['duration']?.toString() ?? '');
      final isrc = item['isrc']?.toString().trim();

      tracks.add(Track(
        id: 'dz_$trackId',
        title: title,
        artist: artist,
        albumTitle: albumTitle,
        albumCover: cover,
        duration: dur,
        addonId: id.addonTag,
        addonTrackId: trackId,
        isrc: (isrc != null && isrc.isNotEmpty) ? isrc : null,
      ));
    }
    return tracks;
  }

  List<DiscoveryPlaylist> _parsePlaylists(dynamic rawList) {
    if (rawList is! List) return const [];
    final out = <DiscoveryPlaylist>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final pid = item['id']?.toString() ?? '';
      final title = item['title']?.toString().trim() ?? '';
      if (pid.isEmpty || title.isEmpty) continue;
      final userObj = item['user'];
      final creator = userObj is Map ? userObj['name']?.toString() ?? '' : '';
      final nb = item['nb_tracks'] is int
          ? item['nb_tracks'] as int
          : int.tryParse(item['nb_tracks']?.toString() ?? '');
      final cover = (item['picture_big'] ??
              item['picture_xl'] ??
              item['picture_medium'] ??
              item['picture'])
          ?.toString();
      out.add(DiscoveryPlaylist(
        id: pid,
        title: title,
        subtitle: creator.isNotEmpty
            ? creator
            : (nb != null ? '$nb tracks' : 'Deezer Playlist'),
        coverUrl: cover,
        provider: id,
        trackCount: nb,
      ));
    }
    return out;
  }

  List<DiscoveryPlaylist> _parseAlbumsAsPlaylists(dynamic rawList) {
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
      final cover = (item['cover_big'] ??
              item['cover_xl'] ??
              item['cover_medium'] ??
              item['cover'])
          ?.toString();
      out.add(DiscoveryPlaylist(
        id: aid,
        title: title,
        subtitle: artist.isNotEmpty ? artist : 'Album',
        coverUrl: cover,
        provider: id,
        browseId: 'album',
      ));
    }
    return out;
  }
}

