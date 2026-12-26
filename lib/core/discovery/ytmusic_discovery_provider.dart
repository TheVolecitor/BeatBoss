import '../models/addon_models.dart';
import '../models/models.dart';
import '../services/ytmusic_innertube.dart';
import 'discovery_models.dart';
import 'discovery_provider.dart';

class YtmDiscoveryProvider implements DiscoveryProvider {
  final YtMusicInnerTube _innerTube;
  List<DiscoveryMood>? _cachedMoods;
  List<DiscoveryMood>? _cachedGenres;

  YtmDiscoveryProvider({YtMusicInnerTube? innerTube})
      : _innerTube = innerTube ?? YtMusicInnerTube();

  @override
  DiscoveryProviderId get id => DiscoveryProviderId.ytmusic;

  Future<({List<DiscoveryMood> moods, List<DiscoveryMood> genres})>
      _loadMoodsAndGenres() async {
    if (_cachedMoods != null && _cachedGenres != null) {
      return (moods: _cachedMoods!, genres: _cachedGenres!);
    }
    final mg = await _innerTube.getMoodsAndGenres();
    final moods = mg.moods
        .map((e) => DiscoveryMood(
              id: 'm_${e.params ?? e.title}',
              title: e.title,
              query: e.title,
              browseId: e.browseId,
              params: e.params,
            ))
        .toList();
    final genres = mg.genres
        .map((e) => DiscoveryMood(
              id: 'g_${e.params ?? e.title}',
              title: e.title,
              query: e.title,
              browseId: e.browseId,
              params: e.params,
            ))
        .toList();
    _cachedMoods = moods.isNotEmpty ? moods : kDefaultDiscoveryMoods;
    _cachedGenres = genres;
    return (moods: _cachedMoods!, genres: _cachedGenres!);
  }

  @override
  Future<DiscoveryFeed> fetchFeed({
    String? moodId,
    String country = 'US',
  }) async {
    final mg = await _loadMoodsAndGenres();
    final moods = mg.moods;
    final genres = mg.genres;

    if (moodId != null && moodId.isNotEmpty) {
      final all = [...moods, ...genres];
      final selected = all.firstWhere(
        (m) => m.id == moodId,
        orElse: () => DiscoveryMood(id: moodId, title: moodId, query: moodId),
      );

      if (selected.browseId != null && selected.browseId!.isNotEmpty) {
        final shelfList = await _innerTube.getBrowseShelves(
          selected.browseId!,
          params: selected.params,
          addonId: id.addonTag,
          verifiedMusicOnly: true,
        );
        final sections = _shelvesToSections(shelfList, prefix: 'ytm_mg');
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

      final res = await _innerTube.search(
        selected.query,
        addonId: id.addonTag,
      );
      final playlists = res.playlists.map(_mapPlaylist).toList();
      final tracks = res.tracks.map(_mapTrack).toList();
      final albums = res.albums.map(_mapAlbum).toList();
      return DiscoveryFeed(
        provider: id,
        moodId: moodId,
        moods: moods,
        genres: genres,
        sections: [
          if (playlists.isNotEmpty)
            DiscoverySection(
              id: 'ytm_mood_playlists',
              title: '${selected.title} Playlists',
              playlists: playlists,
            ),
          if (albums.isNotEmpty)
            DiscoverySection(
              id: 'ytm_mood_albums',
              title: '${selected.title} Albums',
              playlists: albums,
            ),
          if (tracks.isNotEmpty)
            DiscoverySection(
              id: 'ytm_mood_tracks',
              title: '${selected.title} Tracks',
              tracks: tracks,
            ),
        ],
        fetchedAt: DateTime.now(),
      );
    }

    // Fetch strictly from YouTube Music's New Releases page
    // (https://music.youtube.com/new_releases -> FEmusic_new_releases),
    // excluding Music videos & Trending lists.
    final newReleases = await _innerTube.getBrowseShelves(
      'FEmusic_new_releases',
      addonId: id.addonTag,
      verifiedMusicOnly: true,
      excludeSingles: true,
    );
    final sections = _shelvesToSections(newReleases, prefix: 'ytm');

    return DiscoveryFeed(
      provider: id,
      moods: moods,
      genres: genres,
      sections: sections,
      fetchedAt: DateTime.now(),
    );
  }

  List<DiscoverySection> _shelvesToSections(
    List<({
      String title,
      List<AddonTrack> tracks,
      List<AddonAlbum> albums,
      List<AddonPlaylist> playlists
    })> shelfList, {
    required String prefix,
  }) {
    final sections = <DiscoverySection>[];
    final seenTitles = <String>{};
    for (final shelf in shelfList) {
      final key = shelf.title.toLowerCase();
      if (key.contains('video') ||
          key.contains('podcast') ||
          key.contains('trending') ||
          key == 'languages') {
        continue;
      }
      if (!seenTitles.add(key)) continue;
      final cards = <DiscoveryPlaylist>[
        ...shelf.albums.map(_mapAlbum),
        ...shelf.playlists
            .where((p) => !p.title.toLowerCase().contains('video'))
            .map(_mapPlaylist),
      ];
      final tracks = shelf.tracks.map(_mapTrack).toList();
      if (cards.isEmpty && tracks.isEmpty) continue;
      sections.add(DiscoverySection(
        id: '${prefix}_${sections.length}',
        title: shelf.title,
        playlists: cards,
        tracks: tracks,
      ));
    }
    return sections;
  }

  @override
  Future<List<Track>> fetchPlaylistTracks(
    DiscoveryPlaylist playlist, {
    String country = 'US',
  }) async {
    if (playlist.browseId == 'album') {
      final detail = await _innerTube.getAlbumDetail(
        playlist.id,
        addonId: id.addonTag,
      );
      if (detail == null || detail.tracks == null) return const [];
      return detail.tracks!.map(_mapTrack).toList();
    }
    final detail = await _innerTube.getPlaylistDetail(
      playlist.id,
      addonId: id.addonTag,
    );
    if (detail == null || detail.tracks == null) return const [];
    return detail.tracks!.map(_mapTrack).toList();
  }

  static String? _upscaleThumb(String? url) {
    if (url == null || url.isEmpty) return url;
    if (url.contains('lh3.googleusercontent.com') ||
        url.contains('yt3.ggpht.com') ||
        url.contains('lh3.ggpht.com') ||
        url.contains('yt3.googleusercontent.com')) {
      final resized =
          url.replaceFirst(RegExp(r'=w\d+-h\d+[^?&#]*'), '=w600-h600-l90-rj');
      if (resized != url) return resized;
      return url.replaceFirst(RegExp(r'=s\d+[^?&#]*'), '=s600');
    }
    return url;
  }

  Track _mapTrack(AddonTrack at) {
    return Track(
      id: 'ytm_${at.id}',
      title: at.title,
      artist: at.artist,
      albumTitle: at.album,
      albumCover: _upscaleThumb(at.artworkURL),
      duration: at.duration,
      addonId: id.addonTag,
      addonTrackId: at.id,
      isrc: at.isrc,
    );
  }

  DiscoveryPlaylist _mapPlaylist(AddonPlaylist ap) {
    return DiscoveryPlaylist(
      id: ap.id,
      title: ap.title,
      subtitle: ap.creator ?? 'YouTube Music',
      coverUrl: _upscaleThumb(ap.artworkURL),
      provider: id,
      trackCount: ap.trackCount,
    );
  }

  DiscoveryPlaylist _mapAlbum(AddonAlbum aa) {
    return DiscoveryPlaylist(
      id: aa.id,
      title: aa.title,
      subtitle: aa.artist,
      coverUrl: _upscaleThumb(aa.artworkURL),
      provider: id,
      browseId: 'album',
    );
  }
}
