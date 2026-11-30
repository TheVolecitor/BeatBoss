import '../models/models.dart';
import '../services/history_service.dart';
import '../services/ytmusic_innertube.dart';
import 'rec_models.dart';
import 'recommendation_provider.dart';

/// Recommendations, charts, autoplay radio, and artist mixes powered by
/// YouTube Music (`WEB_REMIX` InnerTube) plus local listening history.
/// Requires no login or API key.
class YtMusicRecommendationProvider implements RecommendationProvider {
  final YtMusicInnerTube _ytm;
  final HistoryService? _history;

  YtMusicRecommendationProvider({
    YtMusicInnerTube? innerTube,
    HistoryService? history,
  })  : _ytm = innerTube ?? YtMusicInnerTube(),
        _history = history;

  @override
  String get id => 'ytmusic';

  @override
  String get displayName => 'YouTube Music';

  @override
  Set<RecCapability> get capabilities => const {
        RecCapability.personalStations,
        RecCapability.similarTracks,
        RecCapability.similarArtists,
        RecCapability.artistTopTracks,
        RecCapability.userTopArtists,
        RecCapability.charts,
      };

  @override
  bool get needsLogin => false;

  @override
  bool get isLoggedIn => true;

  RecTrack _toRecTrack(dynamic t) => RecTrack(
        title: t.title as String,
        artist: t.artist as String,
        album: t.album as String?,
        imageUrl: t.artworkURL as String?,
      );

  List<Track> get _recent => _history?.recentlyPlayed ?? const [];

  @override
  Future<List<RecTrack>> station(StationKind kind) async {
    try {
      if (kind == StationKind.library) {
        return _recent
            .take(30)
            .map((t) => RecTrack(
                  title: t.title,
                  artist: t.artist,
                  album: t.albumTitle,
                  imageUrl: t.albumCover,
                  isrc: t.isrc,
                ))
            .toList();
      }

      if (_recent.isNotEmpty) {
        final seed = _recent.first;
        final radio = await similarTracks(seed.artist, seed.title, limit: 30);
        if (radio.isNotEmpty) {
          if (kind == StationKind.mix) {
            final mixed = <RecTrack>[];
            final histRecs = _recent
                .take(10)
                .map((t) => RecTrack(
                      title: t.title,
                      artist: t.artist,
                      album: t.albumTitle,
                      imageUrl: t.albumCover,
                      isrc: t.isrc,
                    ))
                .toList();
            final maxLen =
                radio.length > histRecs.length ? radio.length : histRecs.length;
            for (var i = 0; i < maxLen; i++) {
              if (i < radio.length) mixed.add(radio[i]);
              if (i < histRecs.length) mixed.add(histRecs[i]);
            }
            return mixed.take(30).toList();
          }
          return radio;
        }
      }
      return chartTopTracks(limit: 30);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> similarTracks(String artist, String title,
      {int limit = 50}) async {
    try {
      final q = '$artist $title'.trim();
      if (q.isEmpty) return const [];
      final search = await _ytm.search(q, addonId: id);
      if (search.tracks.isEmpty) return const [];
      final radio =
          await _ytm.getRadioTracks(search.tracks.first.id, addonId: id);
      return radio.take(limit).map(_toRecTrack).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecArtist>> similarArtists(String artist, {int limit = 20}) async {
    try {
      final search = await _ytm.search(artist, addonId: id);
      if (search.artists.isEmpty) return const [];
      final related =
          await _ytm.getArtistRelated(search.artists.first.id, addonId: id);
      return related
          .take(limit)
          .map((a) => RecArtist(name: a.name, imageUrl: a.artworkURL))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> artistTopTracks(String artist,
      {int limit = 30, int page = 1}) async {
    if (page > 1) return const [];
    try {
      final search = await _ytm.search(artist, addonId: id);
      if (search.artists.isEmpty) {
        return search.tracks.take(limit).map(_toRecTrack).toList();
      }
      final detail =
          await _ytm.getArtistDetail(search.artists.first.id, addonId: id);
      final top = detail?.topTracks;
      if (top == null) return const [];
      return top.take(limit).map(_toRecTrack).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecArtist>> userTopArtists(
      {String period = '3month', int limit = 10}) async {
    final counts = <String, ({String name, String? art, int count})>{};
    for (final t in _recent) {
      final key = t.artist.trim().toLowerCase();
      if (key.isEmpty) continue;
      final prev = counts[key];
      counts[key] = (
        name: prev?.name ?? t.artist,
        art: prev?.art ?? t.albumCover,
        count: (prev?.count ?? 0) + 1,
      );
    }
    final sorted = counts.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return sorted
        .take(limit)
        .map((e) => RecArtist(name: e.name, imageUrl: e.art))
        .toList();
  }

  @override
  Future<List<RecTrack>> tagTopTracks(String tag,
      {int limit = 30, int page = 1}) async {
    if (page > 1) return const [];
    try {
      final res = await _ytm.search(tag, addonId: id);
      return res.tracks.take(limit).map(_toRecTrack).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<RecTrack>> chartTopTracks({int limit = 50, int page = 1}) async {
    if (page > 1) return const [];
    try {
      final charts = await _ytm.getCharts(addonId: id);
      return charts.take(limit).map(_toRecTrack).toList();
    } catch (_) {
      return const [];
    }
  }
}

