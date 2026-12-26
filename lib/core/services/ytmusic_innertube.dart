import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/addon_models.dart';
import '../models/models.dart';
import '../utils/web_cors_proxy.dart';

/// Lightweight YouTube Music (`WEB_REMIX`) InnerTube client for pure YT Music
/// search (tracks, artists, albums, playlists), catalog detail pages, and
/// playlist import.
class YtMusicInnerTube {
  static const String _apiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const String _clientVersion = '1.20251013.03.00';

  final http.Client _client;
  static final Map<String, String> _artworkCache = {};
  static String? _sessionVisitorData;

  YtMusicInnerTube({http.Client? client})
      : _client = client ?? createWebCorsHttpClient();

  /// Fetches the highest-resolution artwork for a YouTube Music [videoId]
  /// via `next` (queue panel square album art) with `player` fallback, cached
  /// in memory per videoId.
  Future<String?> getTrackArtwork(String videoId) async {
    if (kIsWeb || videoId.isEmpty) return null;
    final cached = _artworkCache[videoId];
    if (cached != null) return cached;

    String? best;
    final nextJson = await _post('next', {'videoId': videoId});
    if (nextJson != null) {
      final queueContents = nextJson['contents']
              ?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']
          ?['watchNextTabbedResultsRenderer']?['tabs']?[0]?['tabRenderer']
          ?['content']?['musicQueueRenderer']?['content']
          ?['playlistPanelRenderer']?['contents'] as List?;
      if (queueContents != null) {
        for (final entry in queueContents) {
          final renderer = entry is Map
              ? entry['playlistPanelVideoRenderer'] as Map?
              : null;
          if (renderer == null) continue;
          if (renderer['videoId']?.toString() == videoId || best == null) {
            best = _bestThumb(renderer);
            if (renderer['videoId']?.toString() == videoId && best != null) {
              break;
            }
          }
        }
      }
    }

    if (best == null || best.contains('i.ytimg.com')) {
      final playerJson = await _post('player', {'videoId': videoId});
      final thumbs =
          playerJson?['videoDetails']?['thumbnail']?['thumbnails'] as List?;
      if (thumbs != null && thumbs.isNotEmpty) {
        final raw = thumbs.last?['url']?.toString();
        final upscaled = upscaleThumbnail(raw);
        if (upscaled != null && upscaled.isNotEmpty) {
          best = upscaled;
        }
      }
    }

    if (best == null || best.contains('i.ytimg.com')) {
      for (final variant in const ['maxresdefault.jpg', 'sddefault.jpg']) {
        final probe = Uri.parse('https://i.ytimg.com/vi/$videoId/$variant');
        try {
          final resp = await _client.head(probe).timeout(
                const Duration(seconds: 3),
              );
          if (resp.statusCode == 200) {
            best = probe.toString();
            break;
          }
        } catch (_) {}
      }
    }

    if (best != null && best.isNotEmpty) {
      _artworkCache[videoId] = best;
    }
    return best;
  }

  /// Fetches synced or plain lyrics for a YouTube Music [videoId] via `next`
  /// (Lyrics tab `MPLYt_...`) + `browse`. Returns null if unavailable.
  Future<String?> getLyrics(String videoId) async {
    if (videoId.isEmpty) return null;
    final nextJson = await _post('next', {'videoId': videoId});
    if (nextJson == null) return null;

    final tabs = nextJson['contents']
            ?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']
        ?['watchNextTabbedResultsRenderer']?['tabs'] as List?;
    if (tabs == null) return null;

    String? lyricsBrowseId;
    for (final tab in tabs) {
      final tr = tab is Map ? tab['tabRenderer'] as Map? : null;
      if (tr == null) continue;
      final bid = tr['endpoint']?['browseEndpoint']?['browseId']?.toString();
      final title = tr['title']?.toString().toLowerCase() ?? '';
      if (bid != null &&
          bid.isNotEmpty &&
          (bid.startsWith('MPLYt_') || title == 'lyrics')) {
        lyricsBrowseId = bid;
        break;
      }
    }
    if (lyricsBrowseId == null) return null;

    final browseJson = await _post('browse', {'browseId': lyricsBrowseId});
    if (browseJson == null) return null;

    final sections = browseJson['contents']?['sectionListRenderer']
        ?['contents'] as List?;
    if (sections != null) {
      for (final section in sections) {
        if (section is! Map) continue;
        final desc = section['musicDescriptionShelfRenderer']?['description']
            ?['runs'];
        final text = _runsText(desc);
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  Map<String, dynamic> get _context => {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': _clientVersion,
            'hl': 'en',
            if (_sessionVisitorData != null) 'visitorData': _sessionVisitorData,
          },
        },
      };

  Map<String, String> get _headers => const {
        'User-Agent': 'Mozilla/5.0',
        'X-Youtube-Client-Name': '67',
        'X-Youtube-Client-Version': _clientVersion,
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
        'Content-Type': 'application/json',
      };

  static Map<String, dynamic>? _decodeJsonMap(String raw) {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<Map<String, dynamic>?> _post(
    String endpoint,
    Map<String, dynamic> extra,
  ) async {
    if (kIsWeb) return null;
    try {
      final body = {..._context, ...extra};
      final resp = await _client
          .post(
            Uri.parse(
                'https://music.youtube.com/youtubei/v1/$endpoint?key=$_apiKey&prettyPrint=false'),
            headers: _headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      final decoded = resp.body.length > 16384
          ? await compute(_decodeJsonMap, resp.body)
          : _decodeJsonMap(resp.body);
      final vd = decoded?['responseContext']?['visitorData']?.toString();
      if (_sessionVisitorData == null && vd != null && vd.isNotEmpty) {
        _sessionVisitorData = vd;
      }
      return decoded;
    } catch (e) {
      print('[YtMusicInnerTube] $endpoint error: $e');
      return null;
    }
  }

  /// Fetches real-time autocomplete search suggestions from YouTube Music
  /// (`music/get_search_suggestions`). Returns an empty list on web/error.
  Future<List<String>> getSearchSuggestions(String query, {int limit = 8}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _post('music/get_search_suggestions', {
      'input': trimmed,
    });
    if (json == null) return const [];

    final contents = json['contents'] as List?;
    if (contents == null) return const [];

    final seen = <String>{};
    final out = <String>[];
    for (final section in contents) {
      if (section is! Map) continue;
      final items = section['searchSuggestionsSectionRenderer']?['contents']
          as List?;
      if (items == null) continue;
      for (final item in items) {
        if (item is! Map) continue;
        final suggestion = item['searchSuggestionRenderer'] as Map? ??
            item['historySuggestionRenderer'] as Map?;
        if (suggestion == null) continue;
        final text = _runsText(suggestion['suggestion']?['runs']).trim();
        if (text.isEmpty) continue;
        final key = text.toLowerCase();
        if (seen.add(key)) {
          out.add(text);
          if (out.length >= limit) return out;
        }
      }
    }
    return out;
  }

  /// Searches YouTube Music (`WEB_REMIX`) and returns tracks, albums,
  /// artists, and playlists. Songs are placed before music videos.
  Future<AddonSearchResult> search(
    String query, {
    required String addonId,
  }) async {
    final json = await _post('search', {'query': query});
    if (json == null) return AddonSearchResult();
    return parseSearchResponse(json, addonId: addonId);
  }

  @visibleForTesting
  AddonSearchResult parseSearchResponse(
    Map json, {
    required String addonId,
  }) {
    final songs = <AddonTrack>[];
    final videos = <AddonTrack>[];
    final albums = <AddonAlbum>[];
    final artists = <AddonArtist>[];
    final playlists = <AddonPlaylist>[];
    final podcasts = <AddonPlaylist>[];
    final seenTracks = <String>{};
    final seenAlbums = <String>{};
    final seenArtists = <String>{};
    final seenPlaylists = <String>{};
    final seenPodcasts = <String>{};

    void addTrack(AddonTrack t, {bool isVideo = false}) {
      if (t.id.isEmpty || !seenTracks.add(t.id)) return;
      if (isVideo) {
        videos.add(t);
      } else {
        songs.add(t);
      }
    }

    void addAlbum(AddonAlbum a) {
      if (a.id.isEmpty || !seenAlbums.add(a.id)) return;
      albums.add(a);
    }

    void addArtist(AddonArtist a) {
      if (a.id.isEmpty || !seenArtists.add(a.id)) return;
      artists.add(a);
    }

    void addPlaylist(AddonPlaylist p) {
      if (p.id.isEmpty || !seenPlaylists.add(p.id)) return;
      playlists.add(p);
    }

    void addPodcast(AddonPlaylist p) {
      if (p.id.isEmpty || !seenPodcasts.add(p.id)) return;
      podcasts.add(p);
    }

    final tabs = json['contents']?['tabbedSearchResultsRenderer']?['tabs'];
    final firstTab = (tabs is List && tabs.isNotEmpty) ? tabs.first : null;
    List? sections;
    if (firstTab is Map) {
      sections = firstTab['tabRenderer']?['content']?['sectionListRenderer']
          ?['contents'] as List?;
    }

    if (sections != null) {
      for (final section in sections) {
        if (section is! Map) continue;

        final card = section['musicCardShelfRenderer'];
        if (card is Map) {
          _parseTopCard(
            card,
            addonId: addonId,
            onTrack: (t, isVid) => addTrack(t, isVideo: isVid),
            onAlbum: addAlbum,
            onArtist: addArtist,
            onPlaylist: addPlaylist,
            onPodcast: addPodcast,
          );
          final cardContents = card['contents'] as List?;
          if (cardContents != null) {
            for (final c in cardContents) {
              if (c is Map && c['musicResponsiveListItemRenderer'] is Map) {
                _parseListItem(
                  c['musicResponsiveListItemRenderer'] as Map,
                  shelfHint: 'videos',
                  addonId: addonId,
                  onTrack: (t, isVid) => addTrack(t, isVideo: isVid),
                  onAlbum: addAlbum,
                  onArtist: addArtist,
                  onPlaylist: addPlaylist,
                  onPodcast: addPodcast,
                );
              }
            }
          }
        }

        final itemSection = section['itemSectionRenderer'];
        if (itemSection is Map) {
          final contents = itemSection['contents'] as List?;
          if (contents != null) {
            for (final item in contents) {
              if (item is! Map) continue;
              if (item['musicResponsiveListItemRenderer'] is Map) {
                _parseListItem(
                  item['musicResponsiveListItemRenderer'] as Map,
                  shelfHint: '',
                  addonId: addonId,
                  onTrack: (t, isVid) => addTrack(t, isVideo: isVid),
                  onAlbum: addAlbum,
                  onArtist: addArtist,
                  onPlaylist: addPlaylist,
                  onPodcast: addPodcast,
                );
              }
            }
          }
        }

        final shelf = section['musicShelfRenderer'];
        if (shelf is Map) {
          final shelfTitle = _runsText(shelf['title']?['runs']).toLowerCase();
          final contents = shelf['contents'] as List?;
          if (contents != null) {
            for (final item in contents) {
              if (item is! Map) continue;
              if (item['musicResponsiveListItemRenderer'] is Map) {
                _parseListItem(
                  item['musicResponsiveListItemRenderer'] as Map,
                  shelfHint: shelfTitle,
                  addonId: addonId,
                  onTrack: (t, isVid) => addTrack(t, isVideo: isVid),
                  onAlbum: addAlbum,
                  onArtist: addArtist,
                  onPlaylist: addPlaylist,
                  onPodcast: addPodcast,
                );
              } else if (item['musicMultiRowListItemRenderer'] is Map) {
                _parseMultiRowEpisode(
                  item['musicMultiRowListItemRenderer'] as Map,
                  addonId: addonId,
                  onTrack: (t) => addTrack(t, isVideo: false),
                );
              }
            }
          }
        }
      }
    }

    return AddonSearchResult(
      tracks: [...songs, ...videos],
      albums: albums,
      artists: artists,
      playlists: playlists,
      podcasts: podcasts,
    );
  }

  /// Fetches YouTube Music's global/regional Top Charts (`FEmusic_charts`).
  Future<List<AddonTrack>> getCharts({String addonId = 'ytmusic'}) async {
    final json = await _post('browse', {'browseId': 'FEmusic_charts'});
    if (json == null) return const [];

    final tracks = <AddonTrack>[];
    final seen = <String>{};
    void add(AddonTrack t, bool _) {
      if (t.id.isNotEmpty && seen.add(t.id)) tracks.add(t);
    }

    final sections = json['contents']?['singleColumnBrowseResultsRenderer']
            ?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']
        ?['contents'] as List?;
    if (sections == null) return const [];

    for (final section in sections) {
      if (section is! Map) continue;
      final shelf = section['musicCarouselShelfRenderer'] ??
          section['musicShelfRenderer'];
      if (shelf is! Map) continue;
      final contents = shelf['contents'] as List?;
      if (contents == null) continue;
      for (final item in contents) {
        if (item is! Map) continue;
        final listItem = item['musicResponsiveListItemRenderer'] as Map?;
        if (listItem != null) {
          _parseListItem(
            listItem,
            shelfHint: 'songs',
            addonId: addonId,
            onTrack: add,
          );
          continue;
        }
        final twoRow = item['musicTwoRowItemRenderer'] as Map?;
        if (twoRow != null) {
          final nav = twoRow['navigationEndpoint'] as Map?;
          final vid = nav?['watchEndpoint']?['videoId']?.toString() ?? '';
          if (vid.isEmpty) continue;
          final title = _runsText(twoRow['title']?['runs']);
          if (title.isEmpty) continue;
          final subRuns = _textRuns(twoRow['subtitle']?['runs']);
          add(
            AddonTrack(
              id: vid,
              title: title,
              artist: _pickArtistFromRuns(subRuns) ?? 'YouTube Music',
              artworkURL: _bestThumb(twoRow) ??
                  'https://i.ytimg.com/vi/$vid/sddefault.jpg',
              addonId: addonId,
            ),
            false,
          );
        }
      }
    }
    return tracks;
  }

  /// Fetches YouTube Music's Explore page (`FEmusic_explore`) or a mood/genre
  /// browse page (`browseId` + optional `params`), returning parsed shelves of
  /// tracks, albums, and playlists in a single request.
  Future<List<({String title, List<AddonTrack> tracks, List<AddonAlbum> albums, List<AddonPlaylist> playlists})>>
      getBrowseShelves(
    String browseId, {
    String? params,
    required String addonId,
    bool verifiedMusicOnly = false,
    bool excludeSingles = false,
  }) async {
    final json = await _post('browse', {
      'browseId': browseId,
      if (params != null && params.isNotEmpty) 'params': params,
    });
    if (json == null) return const [];
    return parseBrowseShelves(
      json,
      addonId: addonId,
      verifiedMusicOnly: verifiedMusicOnly,
      excludeSingles: excludeSingles,
    );
  }

  /// Parses shelves from an InnerTube `browse` response (`FEmusic_explore`,
  /// `FEmusic_charts`, mood/genre pages, etc.).
  List<({String title, List<AddonTrack> tracks, List<AddonAlbum> albums, List<AddonPlaylist> playlists})>
      parseBrowseShelves(
    Map json, {
    required String addonId,
    bool verifiedMusicOnly = false,
    bool excludeSingles = false,
  }) {
    final sections = json['contents']?['singleColumnBrowseResultsRenderer']
            ?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']
        ?['contents'] as List?;
    if (sections == null) return const [];

    final out = <({
      String title,
      List<AddonTrack> tracks,
      List<AddonAlbum> albums,
      List<AddonPlaylist> playlists
    })>[];

    for (final section in sections) {
      if (section is! Map) continue;
      final shelf = section['musicCarouselShelfRenderer'] ??
          section['musicShelfRenderer'];
      if (shelf is! Map) continue;
      final headerTitle = _runsText(
        shelf['header']?['musicCarouselShelfBasicHeaderRenderer']?['title']
                ?['runs'] ??
            shelf['title']?['runs'],
      );
      final lowerTitle = headerTitle.toLowerCase();
      if (lowerTitle.contains('video') ||
          lowerTitle.contains('podcast') ||
          lowerTitle.contains('episode')) {
        continue;
      }
      final contents = shelf['contents'] as List?;
      if (contents == null || contents.isEmpty) continue;

      final tracks = <AddonTrack>[];
      final albums = <AddonAlbum>[];
      final playlists = <AddonPlaylist>[];
      final seenTracks = <String>{};

      for (final item in contents) {
        if (item is! Map) continue;
        final listItem = item['musicResponsiveListItemRenderer'] as Map?;
        if (listItem != null) {
          final vType = listItem['overlay']?['musicItemThumbnailOverlayRenderer']
                  ?['content']?['musicPlayButtonRenderer']
                  ?['playNavigationEndpoint']?['watchEndpoint']
                  ?['watchEndpointMusicSupportedConfigs']
                  ?['watchEndpointMusicConfig']?['musicVideoType']
              ?.toString();
          if (vType == 'MUSIC_VIDEO_TYPE_UGC' ||
              vType == 'MUSIC_VIDEO_TYPE_OMV') {
            continue;
          }
          if (verifiedMusicOnly &&
              vType != null &&
              vType != 'MUSIC_VIDEO_TYPE_ATV') {
            continue;
          }
          _parseListItem(
            listItem,
            shelfHint: 'songs',
            addonId: addonId,
            onTrack: (t, _) {
              if (t.id.isNotEmpty && seenTracks.add(t.id)) tracks.add(t);
            },
          );
          continue;
        }
        final twoRow = item['musicTwoRowItemRenderer'] as Map?;
        if (twoRow != null) {
          final nav = twoRow['navigationEndpoint'] as Map?;
          final vid = nav?['watchEndpoint']?['videoId']?.toString() ?? '';
          final vType = nav?['watchEndpoint']
                  ?['watchEndpointMusicSupportedConfigs']
                  ?['watchEndpointMusicConfig']?['musicVideoType']
              ?.toString();
          if (vType == 'MUSIC_VIDEO_TYPE_UGC' ||
              vType == 'MUSIC_VIDEO_TYPE_OMV') {
            continue;
          }
          if (verifiedMusicOnly &&
              vid.isNotEmpty &&
              vType != 'MUSIC_VIDEO_TYPE_ATV') {
            continue;
          }
          final bid = nav?['browseEndpoint']?['browseId']?.toString() ?? '';
          final pageType = nav?['browseEndpoint']
                  ?['browseEndpointContextSupportedConfigs']
                  ?['browseEndpointContextMusicConfig']?['pageType']
              ?.toString();
          final title = _runsText(twoRow['title']?['runs']);
          if (title.isEmpty) continue;
          final subRuns = _textRuns(twoRow['subtitle']?['runs']);
          final thumb = _bestThumb(twoRow);

          if (vid.isNotEmpty) {
            if (seenTracks.add(vid)) {
              tracks.add(AddonTrack(
                id: vid,
                title: title,
                artist: _pickArtistFromRuns(subRuns) ?? 'YouTube Music',
                artworkURL:
                    thumb ?? 'https://i.ytimg.com/vi/$vid/sddefault.jpg',
                addonId: addonId,
              ));
            }
          } else if (bid.isNotEmpty) {
            if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
                bid.startsWith('MPREb_')) {
              if (excludeSingles &&
                  subRuns.any((r) => r.trim().toLowerCase() == 'single')) {
                continue;
              }
              albums.add(AddonAlbum(
                id: bid,
                title: title,
                artist: _pickArtistFromRuns(subRuns) ?? 'Album',
                artworkURL: thumb,
                addonId: addonId,
              ));
            } else if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
                bid.startsWith('VL') ||
                bid.startsWith('MPSP') ||
                bid.startsWith('PL')) {
              playlists.add(AddonPlaylist(
                id: bid,
                title: title,
                creator: subRuns.isNotEmpty ? subRuns.join(' ') : 'YouTube Music',
                artworkURL: thumb,
                addonId: addonId,
              ));
            }
          }
        }
      }

      if (tracks.isEmpty && albums.isEmpty && playlists.isEmpty) continue;
      out.add((
        title: headerTitle.isNotEmpty ? headerTitle : 'Explore',
        tracks: tracks,
        albums: albums,
        playlists: playlists,
      ));
    }
    return out;
  }

  /// Fetches YouTube Music's Moods & Genres (`FEmusic_moods_and_genres`),
  /// returning separated lists of moods and genres with `browseId` + `params`.
  Future<({
    List<({String title, String browseId, String? params})> moods,
    List<({String title, String browseId, String? params})> genres,
  })> getMoodsAndGenres() async {
    final json = await _post('browse', {'browseId': 'FEmusic_moods_and_genres'});
    if (json == null) {
      return (
        moods: const <({String title, String browseId, String? params})>[],
        genres: const <({String title, String browseId, String? params})>[],
      );
    }

    final sections = json['contents']?['singleColumnBrowseResultsRenderer']
            ?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']
        ?['contents'] as List?;
    if (sections == null) {
      return (
        moods: const <({String title, String browseId, String? params})>[],
        genres: const <({String title, String browseId, String? params})>[],
      );
    }

    final moods = <({String title, String browseId, String? params})>[];
    final genres = <({String title, String browseId, String? params})>[];

    for (final section in sections) {
      if (section is! Map) continue;
      final grid = section['gridRenderer'] as Map?;
      if (grid == null) continue;
      final header = _runsText(
        grid['header']?['gridHeaderRenderer']?['title']?['runs'],
      ).toLowerCase();
      final isGenre = header.contains('genre');
      final items = grid['items'] as List?;
      if (items == null) continue;

      for (final item in items) {
        if (item is! Map) continue;
        final btn = item['musicNavigationButtonRenderer'] as Map?;
        if (btn == null) continue;
        final title = _runsText(btn['buttonText']?['runs']);
        final ep = btn['clickCommand']?['browseEndpoint'] as Map?;
        final browseId = ep?['browseId']?.toString() ?? '';
        final params = ep?['params']?.toString();
        if (title.isEmpty || browseId.isEmpty) continue;
        final entry = (title: title, browseId: browseId, params: params);
        if (isGenre) {
          genres.add(entry);
        } else {
          moods.add(entry);
        }
      }
    }
    return (moods: moods, genres: genres);
  }

  /// Fetches YouTube Music's Up Next radio queue (`RDAMVM<videoId>`) for
  /// autoplay and song radio.
  Future<List<AddonTrack>> getRadioTracks(
    String videoId, {
    String addonId = 'ytmusic',
  }) async {
    if (videoId.isEmpty) return const [];
    final json = await _post('next', {
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
    });
    if (json == null) return const [];

    final contents = json['contents']
            ?['singleColumnMusicWatchNextResultsRenderer']?['tabbedRenderer']
        ?['watchNextTabbedResultsRenderer']?['tabs']?[0]?['tabRenderer']
        ?['content']?['musicQueueRenderer']?['content']
        ?['playlistPanelRenderer']?['contents'] as List?;
    if (contents == null) return const [];

    final tracks = <AddonTrack>[];
    final seen = <String>{videoId};
    for (final entry in contents) {
      final r = entry is Map
          ? entry['playlistPanelVideoRenderer'] as Map?
          : null;
      if (r == null) continue;
      final vid = r['videoId']?.toString() ?? '';
      if (vid.isEmpty || !seen.add(vid)) continue;
      final title = _runsText(r['title']?['runs']);
      if (title.isEmpty) continue;
      final byRuns = _textRuns(r['longBylineText']?['runs'] ??
          r['shortBylineText']?['runs']);
      final durText = _runsText(r['lengthText']?['runs']);
      tracks.add(AddonTrack(
        id: vid,
        title: title,
        artist: _pickArtistFromRuns(byRuns) ?? 'YouTube Music',
        duration: _pickDurationFromRuns([durText]) ?? _pickDurationFromRuns(byRuns),
        artworkURL:
            _bestThumb(r) ?? 'https://i.ytimg.com/vi/$vid/sddefault.jpg',
        addonId: addonId,
      ));
    }
    return tracks;
  }

  /// Fetches related artists ("Fans might also like") from an artist's YTM page.
  Future<List<AddonArtist>> getArtistRelated(
    String artistId, {
    String addonId = 'ytmusic',
  }) async {
    if (artistId.isEmpty) return const [];
    final json = await _post('browse', {'browseId': artistId});
    if (json == null) return const [];

    final sections = json['contents']?['singleColumnBrowseResultsRenderer']
            ?['tabs']?[0]?['tabRenderer']?['content']?['sectionListRenderer']
        ?['contents'] as List?;
    if (sections == null) return const [];

    final artists = <AddonArtist>[];
    final seen = <String>{artistId};
    for (final section in sections) {
      if (section is! Map) continue;
      final carousel = section['musicCarouselShelfRenderer'] as Map?;
      if (carousel == null) continue;
      final contents = carousel['contents'] as List?;
      if (contents == null) continue;
      for (final item in contents) {
        final twoRow = item is Map
            ? item['musicTwoRowItemRenderer'] as Map?
            : null;
        if (twoRow == null) continue;
        final browse =
            twoRow['navigationEndpoint']?['browseEndpoint'] as Map?;
        final browseId = browse?['browseId']?.toString() ?? '';
        final pageType = browse?['browseEndpointContextSupportedConfigs']
                ?['browseEndpointContextMusicConfig']?['pageType']
            ?.toString();
        if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
            browseId.startsWith('UC')) {
          if (!seen.add(browseId)) continue;
          final name = _runsText(twoRow['title']?['runs']);
          if (name.isEmpty) continue;
          artists.add(AddonArtist(
            id: browseId,
            name: name,
            artworkURL: _bestThumb(twoRow),
            addonId: addonId,
          ));
        }
      }
    }
    return artists;
  }

  /// Fetches full album metadata and tracklist (`MPREb_...`).
  Future<AddonAlbum?> getAlbumDetail(
    String albumId, {
    required String addonId,
  }) async {
    final json = await _post('browse', {'browseId': albumId});
    if (json == null) return null;

    final header = _findHeader(json);
    final title = _runsText(header?['title']?['runs']);
    final artwork = _bestThumb(header);
    final subtitleRuns = _textRuns(header?['subtitle']?['runs']);
    final artist = _pickArtistFromRuns(subtitleRuns) ?? 'Unknown Artist';
    final year = _pickYearFromRuns(subtitleRuns);

    final tracks = <AddonTrack>[];
    for (final item in _collectListItems(json)) {
      _parseListItem(
        item,
        shelfHint: 'songs',
        addonId: addonId,
        defaultArtist: artist,
        defaultAlbum: title,
        defaultArtwork: artwork,
        onTrack: (t, _) => tracks.add(t),
      );
    }

    if (title.isEmpty && tracks.isEmpty) return null;
    return AddonAlbum(
      id: albumId,
      title: title.isNotEmpty ? title : 'Album',
      artist: artist,
      artworkURL: artwork,
      year: year,
      trackCount: tracks.length,
      tracks: tracks,
      addonId: addonId,
    );
  }

  /// Fetches full artist metadata, top tracks, and albums (`UC...`).
  Future<AddonArtist?> getArtistDetail(
    String artistId, {
    required String addonId,
  }) async {
    final json = await _post('browse', {'browseId': artistId});
    if (json == null) return null;

    final header = _findHeader(json);
    final name = _runsText(header?['title']?['runs']);
    final artwork = _bestThumb(header);

    final topTracks = <AddonTrack>[];
    final albums = <AddonAlbum>[];
    final seenTracks = <String>{};
    final seenAlbums = <String>{};

    for (final item in _collectListItems(json)) {
      _parseListItem(
        item,
        shelfHint: 'songs',
        addonId: addonId,
        defaultArtist: name,
        onTrack: (t, _) {
          if (seenTracks.add(t.id)) topTracks.add(t);
        },
        onAlbum: (a) {
          if (seenAlbums.add(a.id)) albums.add(a);
        },
      );
    }

    for (final card in _collectTwoRowItems(json)) {
      final nav = card['navigationEndpoint']?['browseEndpoint'] as Map?;
      final browseId = nav?['browseId']?.toString() ?? '';
      final pageType = nav?['browseEndpointContextSupportedConfigs']
              ?['browseEndpointContextMusicConfig']?['pageType']
          ?.toString();
      if (browseId.isEmpty) continue;
      if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' || browseId.startsWith('MPREb_')) {
        if (!seenAlbums.add(browseId)) continue;
        final title = _runsText(card['title']?['runs']);
        final subRuns = _textRuns(card['subtitle']?['runs']);
        albums.add(AddonAlbum(
          id: browseId,
          title: title,
          artist: name.isNotEmpty ? name : 'Artist',
          artworkURL: _bestThumb(card),
          year: _pickYearFromRuns(subRuns),
          addonId: addonId,
        ));
      }
    }

    if (name.isEmpty && topTracks.isEmpty && albums.isEmpty) return null;
    return AddonArtist(
      id: artistId,
      name: name.isNotEmpty ? name : 'Artist',
      artworkURL: artwork,
      topTracks: topTracks,
      albums: albums,
      addonId: addonId,
    );
  }

  /// Fetches full playlist or podcast show metadata and tracks/episodes
  /// (`VL...`, `PL...`, or `MPSP...`).
  Future<AddonPlaylist?> getPlaylistDetail(
    String playlistId, {
    required String addonId,
  }) async {
    final browseId = (playlistId.startsWith('VL') || playlistId.startsWith('MPSP'))
        ? playlistId
        : 'VL$playlistId';
    final json = await _post('browse', {'browseId': browseId});
    if (json == null) return null;
    return parsePlaylistDetail(playlistId, json, addonId: addonId);
  }

  @visibleForTesting
  AddonPlaylist? parsePlaylistDetail(
    String playlistId,
    Map json, {
    required String addonId,
  }) {
    final isPodcastShow = playlistId.startsWith('MPSP');
    final header = _findHeader(json);
    final title = _runsText(header?['title']?['runs']);
    final artwork = _bestThumb(header);
    final subRuns = _textRuns(header?['subtitle']?['runs']);
    final creator = _pickArtistFromRuns(subRuns);

    final tracks = <AddonTrack>[];
    final seen = <String>{};
    for (final item in _collectListItems(json)) {
      _parseListItem(
        item,
        shelfHint: isPodcastShow ? 'episodes' : 'songs',
        addonId: addonId,
        defaultArtist: isPodcastShow ? (creator ?? (title.isNotEmpty ? title : 'Podcast')) : null,
        defaultAlbum: isPodcastShow && title.isNotEmpty ? title : null,
        defaultArtwork: artwork,
        onTrack: (t, _) {
          if (seen.add(t.id)) tracks.add(t);
        },
      );
    }
    for (final item in _collectMultiRowItems(json)) {
      _parseMultiRowEpisode(
        item,
        addonId: addonId,
        defaultArtist: creator ?? (title.isNotEmpty ? title : 'Podcast'),
        defaultAlbum: title.isNotEmpty ? title : null,
        defaultArtwork: artwork,
        onTrack: (t) {
          if (seen.add(t.id)) tracks.add(t);
        },
      );
    }

    if (title.isEmpty && tracks.isEmpty) return null;
    return AddonPlaylist(
      id: playlistId,
      title: title.isNotEmpty ? title : (isPodcastShow ? 'Podcast' : 'Playlist'),
      creator: creator,
      artworkURL: artwork,
      trackCount: tracks.length,
      tracks: tracks,
      addonId: addonId,
    );
  }

  /// Fetches playlist items for YT Music / YouTube import (replacing
  /// `youtube_explode_dart`). Tries YouTube Music `WEB_REMIX` browse with
  /// continuations first, then falls back to `darttubefix` `WEB` browse.
  Future<List<YouTubePlaylistItem>> getPlaylistItems(String playlistId) async {
    if (kIsWeb) return const [];
    final browseId =
        playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    final items = <YouTubePlaylistItem>[];
    final seen = <String>{};

    Map<String, dynamic>? page = await _post('browse', {'browseId': browseId});
    var safety = 0;
    while (page != null && safety < 25) {
      safety++;
      for (final raw in _collectListItems(page)) {
        _parseListItem(
          raw,
          shelfHint: 'songs',
          addonId: 'import',
          onTrack: (t, _) {
            if (t.id.isNotEmpty && seen.add(t.id)) {
              items.add(YouTubePlaylistItem(
                videoId: t.id,
                title: t.title,
                channel: t.artist,
              ));
            }
          },
        );
      }
      final cont = _extractContinuation(page);
      if (cont == null || cont.isEmpty) break;
      page = await _post('browse', {'continuation': cont});
    }

    if (items.isNotEmpty) return items;

    // Fallback for standard YouTube playlists via YouTube WEB InnerTube.
    try {
      final resp = await _client.post(
        Uri.parse(
            'https://www.youtube.com/youtubei/v1/browse?key=$_apiKey&prettyPrint=false'),
        headers: const {
          'User-Agent': 'Mozilla/5.0',
          'X-Youtube-Client-Name': '1',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': 'WEB',
              'clientVersion': '2.20251021.01.00',
            },
          },
          'browseId': browseId,
        }),
      );
      if (resp.statusCode == 200) {
        final webJson = jsonDecode(resp.body);
        for (final raw in _collectPlaylistVideoRenderers(webJson)) {
          final vid = raw['videoId']?.toString() ?? '';
          final title = _runsText(raw['title']?['runs']);
          final author = _runsText(raw['shortBylineText']?['runs']);
          if (vid.isNotEmpty && title.isNotEmpty && seen.add(vid)) {
            items.add(YouTubePlaylistItem(
              videoId: vid,
              title: title,
              channel: author.isNotEmpty ? author : 'YouTube',
            ));
          }
        }
      }
    } catch (e) {
      print('[YtMusicInnerTube] WEB browse fallback error: $e');
    }

    return items;
  }

  // ---- Parsing helpers ----

  void _parseTopCard(
    Map card, {
    required String addonId,
    required void Function(AddonTrack, bool isVideo) onTrack,
    required void Function(AddonAlbum) onAlbum,
    required void Function(AddonArtist) onArtist,
    required void Function(AddonPlaylist) onPlaylist,
    void Function(AddonPlaylist)? onPodcast,
  }) {
    final title = _runsText(card['title']?['runs']);
    if (title.isEmpty) return;
    final thumb = _bestThumb(card);
    final subRuns = _textRuns(card['subtitle']?['runs']);
    final nav = card['title']?['runs']?[0]?['navigationEndpoint'] as Map? ??
        card['onTap'] as Map?;
    final browse = nav?['browseEndpoint'] as Map?;
    final browseId = browse?['browseId']?.toString() ?? '';
    final pageType = browse?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType']
        ?.toString();
    final watch = nav?['watchEndpoint'] as Map?;
    final watchVid = watch?['videoId']?.toString() ?? '';
    final videoType = watch?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType']
        ?.toString();

    if (pageType == 'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE' ||
        browseId.startsWith('MPSP')) {
      onPodcast?.call(AddonPlaylist(
        id: browseId,
        title: title,
        creator: _pickArtistFromRuns(subRuns),
        artworkURL: thumb,
        addonId: addonId,
      ));
    } else if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
        browseId.startsWith('UC')) {
      onArtist(AddonArtist(
        id: browseId,
        name: title,
        artworkURL: thumb,
        addonId: addonId,
      ));
    } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
        browseId.startsWith('MPREb_')) {
      onAlbum(AddonAlbum(
        id: browseId,
        title: title,
        artist: _pickArtistFromRuns(subRuns) ?? 'Unknown Artist',
        artworkURL: thumb,
        year: _pickYearFromRuns(subRuns),
        addonId: addonId,
      ));
    } else if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
        browseId.startsWith('VL') ||
        browseId.startsWith('PL')) {
      onPlaylist(AddonPlaylist(
        id: browseId,
        title: title,
        creator: _pickArtistFromRuns(subRuns),
        artworkURL: thumb,
        addonId: addonId,
      ));
    } else if (watchVid.isNotEmpty) {
      final isPodcastEp = videoType == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE' ||
          subRuns.any((s) {
            final l = s.toLowerCase();
            return l == 'episode' || l == 'podcast';
          });
      final isVid = !isPodcastEp && subRuns.any((s) => s.toLowerCase() == 'video');
      onTrack(
        AddonTrack(
          id: watchVid,
          title: title,
          artist: _pickArtistFromRuns(subRuns) ??
              (isPodcastEp ? 'Podcast' : 'YouTube Music'),
          duration: _pickDurationFromRuns(subRuns),
          artworkURL: thumb ?? 'https://i.ytimg.com/vi/$watchVid/hqdefault.jpg',
          addonId: addonId,
          isPodcast: isPodcastEp,
        ),
        isVid,
      );
    }
  }

  void _parseListItem(
    Map item, {
    required String shelfHint,
    required String addonId,
    String? defaultArtist,
    String? defaultAlbum,
    String? defaultArtwork,
    void Function(AddonTrack, bool isVideo)? onTrack,
    void Function(AddonAlbum)? onAlbum,
    void Function(AddonArtist)? onArtist,
    void Function(AddonPlaylist)? onPlaylist,
    void Function(AddonPlaylist)? onPodcast,
  }) {
    final flex = item['flexColumns'] as List?;
    if (flex == null || flex.isEmpty) return;

    final col0 = flex[0]?['musicResponsiveListItemFlexColumnRenderer']?['text'];
    final title = _runsText(col0?['runs']);
    if (title.isEmpty) return;

    final col1RawRuns = flex.length > 1
        ? (flex[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']
                ?['runs'] as List?)
        : null;
    final col1Runs =
        col1RawRuns != null ? _textRuns(col1RawRuns) : const <String>[];
    final fixedCols = item['fixedColumns'] as List?;
    final fixedRuns = (fixedCols != null && fixedCols.isNotEmpty)
        ? _textRuns(
            fixedCols[0]?['musicResponsiveListItemFixedColumnRenderer']?['text']
                ?['runs'],
          )
        : const <String>[];

    final thumb = _bestThumb(item) ?? defaultArtwork;

    final nav = item['navigationEndpoint'] as Map? ??
        col0?['runs']?[0]?['navigationEndpoint'] as Map?;
    final browse = nav?['browseEndpoint'] as Map?;
    final browseId = browse?['browseId']?.toString() ?? '';
    final pageType = browse?['browseEndpointContextSupportedConfigs']
            ?['browseEndpointContextMusicConfig']?['pageType']
        ?.toString();

    final overlayNav = item['overlay']?['musicItemThumbnailOverlayRenderer']
            ?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']
        as Map?;
    final watch = (overlayNav?['watchEndpoint'] ??
            nav?['watchEndpoint'] ??
            item['playlistItemData'])
        as Map?;
    final videoId = watch?['videoId']?.toString() ?? '';
    final videoType = watch?['watchEndpointMusicSupportedConfigs']
            ?['watchEndpointMusicConfig']?['musicVideoType']
        ?.toString();

    if (pageType == 'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE' ||
        browseId.startsWith('MPSP') ||
        (shelfHint.contains('podcast') &&
            browseId.isNotEmpty &&
            videoId.isEmpty)) {
      onPodcast?.call(AddonPlaylist(
        id: browseId,
        title: title,
        creator: _pickArtistFromRuns(col1Runs),
        artworkURL: thumb,
        addonId: addonId,
      ));
      return;
    }

    if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
        (shelfHint == 'artists' && browseId.isNotEmpty)) {
      onArtist?.call(AddonArtist(
        id: browseId,
        name: title,
        artworkURL: thumb,
        addonId: addonId,
      ));
      return;
    }

    if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
        browseId.startsWith('MPREb_') ||
        (shelfHint == 'albums' && browseId.isNotEmpty)) {
      onAlbum?.call(AddonAlbum(
        id: browseId,
        title: title,
        artist: _pickArtistFromRuns(col1Runs) ?? defaultArtist ?? 'Unknown Artist',
        artworkURL: thumb,
        year: _pickYearFromRuns(col1Runs),
        addonId: addonId,
      ));
      return;
    }

    if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
        (shelfHint.contains('playlist') && browseId.isNotEmpty)) {
      onPlaylist?.call(AddonPlaylist(
        id: browseId,
        title: title,
        creator: _pickArtistFromRuns(col1Runs),
        artworkURL: thumb,
        addonId: addonId,
      ));
      return;
    }

    if (videoId.isNotEmpty) {
      final isPodcastEp = videoType == 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE' ||
          shelfHint.contains('episode') ||
          shelfHint.contains('podcast') ||
          col1Runs.any((s) {
            final l = s.toLowerCase();
            return l == 'episode' || l == 'podcast';
          });
      final isVideo = !isPodcastEp &&
          (shelfHint == 'videos' ||
              videoType == 'MUSIC_VIDEO_TYPE_OMV' ||
              videoType == 'MUSIC_VIDEO_TYPE_UGC' ||
              col1Runs.any((s) => s.toLowerCase() == 'video'));
      final duration = _pickDurationFromRuns(fixedRuns) ??
          _pickDurationFromRuns(col1Runs);
      final linkedArtist = _pickLinkedArtist(col1RawRuns);
      final artist = linkedArtist?.$1 ??
          _pickArtistFromRuns(col1Runs) ??
          defaultArtist ??
          (isPodcastEp ? 'Podcast' : 'YouTube Music');
      final artistId = linkedArtist?.$2;
      final album = _pickAlbumFromRuns(col1Runs) ?? defaultAlbum;
      onTrack?.call(
        AddonTrack(
          id: videoId,
          title: title,
          artist: artist,
          album: album,
          duration: duration,
          artworkURL: thumb ?? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
          artistId: artistId,
          addonId: addonId,
          isPodcast: isPodcastEp,
        ),
        isVideo,
      );
    }
  }

  void _parseMultiRowEpisode(
    Map item, {
    required String addonId,
    String? defaultArtist,
    String? defaultAlbum,
    String? defaultArtwork,
    void Function(AddonTrack)? onTrack,
  }) {
    final title = _runsText(item['title']?['runs']);
    if (title.isEmpty) return;

    final onTap = item['onTap'] as Map? ??
        item['title']?['runs']?[0]?['navigationEndpoint'] as Map? ??
        item['overlay']?['musicItemThumbnailOverlayRenderer']?['content']
            ?['musicPlayButtonRenderer']?['playNavigationEndpoint'] as Map?;
    final videoId = onTap?['watchEndpoint']?['videoId']?.toString() ?? '';
    if (videoId.isEmpty) return;

    final subRuns = _textRuns(item['subtitle']?['runs']);
    final thumb = _bestThumb(item) ?? defaultArtwork;
    final duration = _pickDurationFromRuns(subRuns);
    final artist =
        _pickArtistFromRuns(subRuns) ?? defaultArtist ?? 'Podcast';

    onTrack?.call(
      AddonTrack(
        id: videoId,
        title: title,
        artist: artist,
        album: defaultAlbum,
        duration: duration,
        artworkURL: thumb ?? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        addonId: addonId,
        isPodcast: true,
      ),
    );
  }

  static (String, String)? _pickLinkedArtist(List? rawRuns) {
    if (rawRuns == null) return null;
    for (final r in rawRuns) {
      if (r is! Map) continue;
      final text = r['text']?.toString().trim() ?? '';
      if (text.isEmpty || _isNoiseRun(text)) continue;
      final browseId =
          r['navigationEndpoint']?['browseEndpoint']?['browseId']?.toString();
      if (browseId != null && browseId.startsWith('UC')) {
        return (text, browseId);
      }
    }
    return null;
  }

  static String _runsText(dynamic runs) {
    if (runs is! List) return '';
    return runs
        .whereType<Map>()
        .map((r) => r['text']?.toString() ?? '')
        .join()
        .trim();
  }

  static List<String> _textRuns(dynamic runs) {
    if (runs is! List) return const [];
    return [
      for (final r in runs)
        if (r is Map)
          for (final part in (r['text']?.toString() ?? '').split('•'))
            if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  static String? _bestThumb(Map? node) {
    if (node == null) return null;
    final thumbs = (node['thumbnail']?['musicThumbnailRenderer']?['thumbnail']
                ?['thumbnails'] ??
            node['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']
                ?['thumbnails'] ??
            node['thumbnail']?['thumbnails'])
        as List?;
    if (thumbs == null || thumbs.isEmpty) return null;
    final raw = thumbs.last?['url']?.toString();
    return upscaleThumbnail(raw);
  }

  /// Requests a crisp 1200px image from YouTube Music's CDN instead of the
  /// small search-preview sizes (e.g. w120-h120 or s120).
  static String? upscaleThumbnail(String? url) {
    if (url == null || url.isEmpty) return url;
    if (url.contains('lh3.googleusercontent.com') ||
        url.contains('yt3.ggpht.com') ||
        url.contains('lh3.ggpht.com') ||
        url.contains('yt3.googleusercontent.com')) {
      final resizedWh = url.replaceFirst(
          RegExp(r'=w\d+-h\d+[^?&#]*'), '=w1200-h1200-l90-rj');
      if (resizedWh != url) return resizedWh;
      return url.replaceFirst(RegExp(r'=s\d+[^?&#]*'), '=s1200');
    }
    // Mutating signed i.ytimg.com paths (?sqp=...&rs=...) invalidates the CDN
    // signature and yields HTTP 404, so only rewrite unsigned URLs.
    if (url.contains('i.ytimg.com/vi/') && !url.contains('?')) {
      return url.replaceFirst(
          RegExp(r'/(default|mqdefault|hqdefault)\.jpg'), '/sddefault.jpg');
    }
    return url;
  }

  static bool _isNoiseRun(String s) {
    final lower = s.toLowerCase();
    return const {
          'song',
          'video',
          'album',
          'single',
          'ep',
          'playlist',
          'artist',
          'episode',
          'episodes',
          'podcast',
          'podcasts',
          'show',
          'today',
          'yesterday',
        }.contains(lower) ||
        RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(s) ||
        RegExp(r'^\d{4}$').hasMatch(s) ||
        RegExp(
          r'^\d+\s*(hr|hrs|hour|hours|min|mins|minute|minutes|sec|secs|second|seconds|episode|episodes)\b',
          caseSensitive: false,
        ).hasMatch(s) ||
        RegExp(
          r'^(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\s+\d{1,2}(,\s*\d{4})?$',
          caseSensitive: false,
        ).hasMatch(s) ||
        lower.endsWith(' ago') ||
        lower.endsWith('plays') ||
        lower.endsWith('views') ||
        lower.endsWith('subscribers') ||
        lower.endsWith('songs') ||
        lower.endsWith('tracks');
  }

  static String? _pickArtistFromRuns(List<String> runs) {
    for (final r in runs) {
      if (!_isNoiseRun(r)) return r;
    }
    return null;
  }

  static String? _pickAlbumFromRuns(List<String> runs) {
    final meaningful = runs.where((r) => !_isNoiseRun(r)).toList();
    return meaningful.length >= 2 ? meaningful[1] : null;
  }

  static String? _pickYearFromRuns(List<String> runs) {
    for (final r in runs) {
      if (RegExp(r'^\d{4}$').hasMatch(r)) return r;
    }
    return null;
  }

  static int? _pickDurationFromRuns(List<String> runs) {
    for (final r in runs) {
      if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(r)) {
        final parts = r.split(':').map(int.tryParse).toList();
        if (parts.any((p) => p == null)) continue;
        if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
        if (parts.length == 3) {
          return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
        }
      }
      final wordMatch = RegExp(
        r'(?:(\d+)\s*hr?s?)?\s*(?:(\d+)\s*mins?)?\s*(?:(\d+)\s*secs?)?',
        caseSensitive: false,
      ).firstMatch(r.trim());
      if (wordMatch != null) {
        final h = int.tryParse(wordMatch.group(1) ?? '') ?? 0;
        final m = int.tryParse(wordMatch.group(2) ?? '') ?? 0;
        final s = int.tryParse(wordMatch.group(3) ?? '') ?? 0;
        final total = h * 3600 + m * 60 + s;
        if (total > 0) return total;
      }
    }
    return null;
  }

  static Map? _findHeader(Map json) {
    final header = json['header'];
    if (header is Map) {
      return (header['musicResponsiveHeaderRenderer'] ??
              header['musicDetailHeaderRenderer'] ??
              header['musicImmersiveHeaderRenderer'] ??
              header['musicVisualHeaderRenderer'])
          as Map?;
    }
    // Two-column browse layout (newer YT Music albums/playlists)
    final col = json['contents']?['twoColumnBrowseResultsRenderer']?['tabs']?[0]
        ?['tabRenderer']?['content']?['sectionListRenderer']?['contents']?[0];
    if (col is Map) {
      return (col['musicResponsiveHeaderRenderer'] ??
              col['musicEditablePlaylistDetailHeaderRenderer']?['header']
                  ?['musicResponsiveHeaderRenderer'])
          as Map?;
    }
    return null;
  }

  static List<Map> _collectListItems(dynamic node) {
    final out = <Map>[];
    void walk(dynamic n) {
      if (n is Map) {
        if (n['musicResponsiveListItemRenderer'] is Map) {
          out.add(n['musicResponsiveListItemRenderer'] as Map);
        } else {
          for (final v in n.values) {
            walk(v);
          }
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return out;
  }

  static List<Map> _collectMultiRowItems(dynamic node) {
    final out = <Map>[];
    void walk(dynamic n) {
      if (n is Map) {
        if (n['musicMultiRowListItemRenderer'] is Map) {
          out.add(n['musicMultiRowListItemRenderer'] as Map);
        } else {
          for (final v in n.values) {
            walk(v);
          }
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return out;
  }

  static List<Map> _collectTwoRowItems(dynamic node) {
    final out = <Map>[];
    void walk(dynamic n) {
      if (n is Map) {
        if (n['musicTwoRowItemRenderer'] is Map) {
          out.add(n['musicTwoRowItemRenderer'] as Map);
        } else {
          for (final v in n.values) {
            walk(v);
          }
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return out;
  }

  static List<Map> _collectPlaylistVideoRenderers(dynamic node) {
    final out = <Map>[];
    void walk(dynamic n) {
      if (n is Map) {
        if (n['playlistVideoRenderer'] is Map) {
          out.add(n['playlistVideoRenderer'] as Map);
        } else {
          for (final v in n.values) {
            walk(v);
          }
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return out;
  }

  static String? _extractContinuation(dynamic node) {
    String? found;
    void walk(dynamic n) {
      if (found != null) return;
      if (n is Map) {
        final next = n['nextContinuationData']?['continuation']?.toString() ??
            n['continuationEndpoint']?['continuationCommand']?['token']
                ?.toString();
        if (next != null && next.isNotEmpty) {
          found = next;
          return;
        }
        for (final v in n.values) {
          walk(v);
        }
      } else if (n is List) {
        for (final item in n) {
          walk(item);
        }
      }
    }

    walk(node);
    return found;
  }

  static const String _directWebUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0';

  static const List<Map<String, dynamic>> _directPlayerClients = [
    {
      'name': 'VISIONOS',
      'version': '1.04',
      'id': '101',
      'origin': 'https://www.youtube.com',
      'ownVisitorId': true,
      'userAgent':
          'com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; US)',
      'clientContext': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.04',
        'gl': 'US',
        'hl': 'en',
        'clientScreen': 'WATCH',
        'utcOffsetMinutes': 0,
        'platform': 'MOBILE',
        'osName': 'visionOS',
        'osVersion': '26.6.0.23O770',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
      },
    },
    {
      'name': 'IOS',
      'version': '21.03.3',
      'id': '5',
      'origin': 'https://music.youtube.com',
      'ownVisitorId': false,
      'userAgent':
          'com.google.ios.youtube/21.03.3 (iPad7,6; U; CPU iPadOS 17_7_10 like Mac OS X; en-US)',
      'clientContext': {
        'clientName': 'IOS',
        'clientVersion': '21.03.3',
        'gl': 'US',
        'hl': 'en',
        'osName': 'iPadOS',
        'osVersion': '17.7.10.21H450',
        'deviceMake': 'Apple',
        'deviceModel': 'iPad7,6',
      },
    },
  ];

  String? _sharedVisitorData;
  final Map<String, String> _ownVisitorIds = {};

  Future<String?> _ensureSharedVisitorData() async {
    if (_sharedVisitorData != null) return _sharedVisitorData;
    try {
      final resp = await _client
          .get(
            Uri.parse('https://music.youtube.com/sw.js_data'),
            headers: const {'User-Agent': _directWebUa},
          )
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200 && resp.body.length > 5) {
        final decoded = jsonDecode(resp.body.substring(5));
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded[0];
          if (first is List && first.length > 2 && first[2] is List) {
            for (final item in first[2] as List) {
              if (item is String &&
                  (item.startsWith('Cgt') || item.startsWith('Cgs'))) {
                _sharedVisitorData = item;
                return item;
              }
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _visitorForClient(Map<String, dynamic> cfg) async {
    if (cfg['ownVisitorId'] != true) {
      return _ensureSharedVisitorData();
    }
    final name = cfg['name'] as String;
    if (_ownVisitorIds.containsKey(name)) return _ownVisitorIds[name];
    try {
      final resp = await _postDirectPlayer(
        cfg,
        'visitor_id',
        {'context': {'client': Map<String, dynamic>.from(cfg['clientContext'] as Map)}},
        visitorData: null,
      );
      final v = resp?['responseContext']?['visitorData']?.toString();
      if (v != null && v.isNotEmpty) {
        _ownVisitorIds[name] = v;
        return v;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _postDirectPlayer(
    Map<String, dynamic> cfg,
    String endpoint,
    Map<String, dynamic> body, {
    required String? visitorData,
  }) async {
    final clientCtx = Map<String, dynamic>.from(cfg['clientContext'] as Map);
    if (visitorData != null && visitorData.isNotEmpty) {
      clientCtx['visitorData'] = visitorData;
    }
    final payload = {...body, 'context': {'client': clientCtx}};
    final headers = <String, String>{
      'User-Agent': cfg['userAgent'] as String,
      'X-Youtube-Client-Name': cfg['id'] as String,
      'X-Youtube-Client-Version': cfg['version'] as String,
      'Content-Type': 'application/json',
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
    };
    final resp = await _client
        .post(
          Uri.parse('${cfg['origin']}/youtubei/v1/$endpoint?prettyPrint=false'),
          headers: headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return null;
    final decoded = jsonDecode(resp.body);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<bool> _servesWholeSong(
    String url,
    String userAgent,
    int? contentLength,
  ) async {
    final sizeKnown = contentLength != null && contentLength > 1;
    final byte = sizeKnown ? contentLength - 1 : 2 * 1024 * 1024;
    try {
      final resp = await _client
          .get(
            Uri.parse(url),
            headers: {
              'User-Agent': userAgent,
              'Range': 'bytes=$byte-$byte',
            },
          )
          .timeout(const Duration(seconds: 6));
      return (resp.statusCode >= 200 && resp.statusCode < 300) ||
          (!sizeKnown && resp.statusCode == 416);
    } catch (_) {
      return false;
    }
  }

  /// Direct InnerTube stream resolution (`VISIONOS` -> `IOS`) with
  /// `visitorData` minting, bot-check retry, and tail `Range` verification.
  Future<({List<Map<String, dynamic>> formats, String userAgent})?>
      fetchDirectAudioStreams(String videoId) async {
    if (kIsWeb) return null;
    for (final cfg in _directPlayerClients) {
      try {
        final ua = cfg['userAgent'] as String;
        var visitor = await _visitorForClient(cfg);
        var data = await _postDirectPlayer(
          cfg,
          'player',
          {'videoId': videoId, 'contentCheckOk': true, 'racyCheckOk': true},
          visitorData: visitor,
        );
        var status = data?['playabilityStatus']?['status']?.toString();
        var reason =
            data?['playabilityStatus']?['reason']?.toString().toLowerCase() ?? '';
        if (status != 'OK' &&
            (reason.contains('not a bot') ||
                reason.contains('login_required') ||
                status == 'LOGIN_REQUIRED')) {
          if (cfg['ownVisitorId'] == true) {
            _ownVisitorIds.remove(cfg['name']);
          } else {
            _sharedVisitorData = null;
          }
          visitor = await _visitorForClient(cfg);
          data = await _postDirectPlayer(
            cfg,
            'player',
            {'videoId': videoId, 'contentCheckOk': true, 'racyCheckOk': true},
            visitorData: visitor,
          );
          status = data?['playabilityStatus']?['status']?.toString();
        }
        if (status != 'OK') continue;

        final adaptive = data?['streamingData']?['adaptiveFormats'];
        if (adaptive is! List) continue;
        final audioFormats = <Map<String, dynamic>>[];
        for (final item in adaptive) {
          if (item is! Map<String, dynamic>) continue;
          final mime = item['mimeType']?.toString() ?? '';
          final url = item['url']?.toString() ?? '';
          if (mime.startsWith('audio/') && url.isNotEmpty) {
            audioFormats.add(item);
          }
        }
        if (audioFormats.isEmpty) continue;

        final sample = audioFormats.first;
        final sampleUrl = sample['url']?.toString() ?? '';
        final sampleLen =
            int.tryParse(sample['contentLength']?.toString() ?? '');
        final ok = await _servesWholeSong(sampleUrl, ua, sampleLen);
        if (!ok) continue;

        return (formats: audioFormats, userAgent: ua);
      } catch (e) {
        print('[YtMusicInnerTube] Direct ${cfg['name']} failed: $e');
      }
    }
    return null;
  }
}

