import 'dart:convert';

import 'package:beatboss/core/discovery/apple_discovery_provider.dart';
import 'package:beatboss/core/discovery/deezer_discovery_provider.dart';
import 'package:beatboss/core/discovery/discovery_models.dart';
import 'package:beatboss/core/discovery/discovery_provider.dart';
import 'package:beatboss/core/discovery/discovery_service.dart';
import 'package:beatboss/core/discovery/tidal_discovery_provider.dart';
import 'package:beatboss/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('Track.isUnresolvedDiscovery', () {
    test('detects discovery:* addonId as unresolved metadata-only track', () {
      final t1 = Track(
        id: 'dz_1',
        title: 'Midnight',
        artist: 'Artist',
        addonId: 'discovery:deezer',
      );
      final t2 = Track(
        id: 'yt_1',
        title: 'Midnight',
        artist: 'Artist',
        addonId: 'com.beatboss.ytmusic',
      );
      expect(t1.isUnresolvedDiscovery, isTrue);
      expect(t2.isUnresolvedDiscovery, isFalse);
    });
  });

  group('DeezerDiscoveryProvider', () {
    test('fetchFeed parses genres, charts, playlists, albums, and ISRCs',
        () async {
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/genre') {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 0, 'name': 'All'},
                {'id': 132, 'name': 'Pop'},
                {'id': 116, 'name': 'Rap/Hip Hop'},
              ],
            }),
            200,
          );
        }
        if (path == '/chart/0') {
          return http.Response(
            jsonEncode({
              'tracks': {
                'data': [
                  {
                    'id': 101,
                    'title': 'Blinding Lights',
                    'duration': 200,
                    'isrc': 'USUG11904206',
                    'artist': {'name': 'The Weeknd'},
                    'album': {
                      'title': 'After Hours',
                      'cover_big': 'https://cdn.dz/cover.jpg',
                    },
                  },
                ],
              },
              'playlists': {
                'data': [
                  {
                    'id': 501,
                    'title': 'Top Global',
                    'nb_tracks': 50,
                    'picture_big': 'https://cdn.dz/pl.jpg',
                    'user': {'name': 'Deezer'},
                  },
                ],
              },
              'albums': {
                'data': [
                  {
                    'id': 901,
                    'title': 'After Hours',
                    'cover_big': 'https://cdn.dz/alb.jpg',
                    'artist': {'name': 'The Weeknd'},
                  },
                ],
              },
            }),
            200,
          );
        }
        if (path == '/editorial/0/releases') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 902,
                  'title': 'Fresh Drop',
                  'cover_big': 'https://cdn.dz/rel.jpg',
                  'artist': {'name': 'Artist'},
                },
              ],
            }),
            200,
          );
        }
        if (path == '/editorial/0/selection') {
          return http.Response(jsonEncode({'data': []}), 200);
        }
        if (path == '/playlist/501/tracks') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 202,
                  'title': 'Starboy',
                  'duration': 230,
                  'isrc': 'USUG11600976',
                  'artist': {'name': 'The Weeknd'},
                  'album': {'title': 'Starboy'},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = DeezerDiscoveryProvider(client: client);
      final feed = await provider.fetchFeed();

      expect(feed.provider, DiscoveryProviderId.deezer);
      expect(feed.genres.map((m) => m.title), ['Pop', 'Rap/Hip Hop']);
      expect(feed.moods, isNotEmpty);
      expect(feed.sections.length, 4);
      expect(feed.sections[0].playlists.first.title, 'Top Global');
      expect(feed.sections[1].playlists.first.title, 'Fresh Drop');
      expect(feed.sections[2].tracks.first.isrc, 'USUG11904206');
      expect(feed.sections[2].tracks.first.isUnresolvedDiscovery, isTrue);

      final plTracks =
          await provider.fetchPlaylistTracks(feed.sections[0].playlists.first);
      expect(plTracks.length, 1);
      expect(plTracks.first.title, 'Starboy');
      expect(plTracks.first.addonId, 'discovery:deezer');
    });

    test('fetchFeed(moodId) falls back to track search when genre chart is empty',
        () async {
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/genre') {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 98, 'name': 'Classical'},
              ],
            }),
            200,
          );
        }
        if (path == '/chart/98/tracks') {
          return http.Response(jsonEncode({'data': []}), 200);
        }
        if (path == '/search/playlist') {
          return http.Response(jsonEncode({'data': []}), 200);
        }
        if (path == '/search/track') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 303,
                  'title': 'Clair de Lune',
                  'duration': 300,
                  'artist': {'name': 'Debussy'},
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = DeezerDiscoveryProvider(client: client);
      final feed = await provider.fetchFeed(moodId: '98');
      expect(feed.sections.single.tracks.single.title, 'Clair de Lune');
    });
  });

  group('AppleDiscoveryProvider', () {
    test('fetchFeed uses MusicKit web token + RSS charts and parses ISRCs',
        () async {
      final fakeJwt =
          'eyJhbGciOiJFUzI1NiIsInR5cCI6IkpXVCIsImtpZCI6IjEyMyJ9.payload.sig';
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url.startsWith('https://music.apple.com/us/browse')) {
          return http.Response(
            '<script src="/assets/index~abc123.js"></script>',
            200,
          );
        }
        if (url.startsWith('https://music.apple.com/assets/index~abc123.js')) {
          return http.Response('const t="$fakeJwt";', 200);
        }
        if (url.contains('amp-api.music.apple.com/v1/catalog/us/charts')) {
          return http.Response(
            jsonEncode({
              'results': {
                'playlists': [
                  {
                    'data': [
                      {
                        'id': 'pl.123',
                        'attributes': {
                          'name': "Today's Hits",
                          'curatorName': 'Apple Music',
                          'artwork': {'url': 'https://is1.mzstatic.com/{w}x{h}.jpg'},
                        },
                      },
                    ],
                  },
                ],
                'songs': [
                  {
                    'data': [
                      {
                        'id': '777',
                        'attributes': {
                          'name': 'Birds of a Feather',
                          'artistName': 'Billie Eilish',
                          'isrc': 'USUM72401994',
                          'durationInMillis': 210000,
                          'artwork': {'url': 'https://is1.mzstatic.com/{w}x{h}.jpg'},
                        },
                      },
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        if (url.contains('amp-api.music.apple.com/v1/catalog/us/playlists/pl.123/tracks')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': '999',
                  'attributes': {
                    'name': 'Espresso',
                    'artistName': 'Sabrina Carpenter',
                    'albumName': 'Short n Sweet',
                    'isrc': 'USUM72403305',
                    'durationInMillis': 175000,
                    'artwork': {'url': 'https://is1.mzstatic.com/{w}x{h}.jpg'},
                  },
                },
              ],
            }),
            200,
          );
        }
        if (url.contains('rss.marketingtools.apple.com') &&
            url.contains('songs.json')) {
          return http.Response(
            jsonEncode({
              'feed': {
                'results': [
                  {
                    'id': '777',
                    'name': 'Birds of a Feather',
                    'artistName': 'Billie Eilish',
                    'artworkUrl100': 'https://is1.mzstatic.com/100x100bb.jpg',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (url.contains('rss.marketingtools.apple.com') &&
            url.contains('albums.json')) {
          return http.Response(jsonEncode({'feed': {'results': []}}), 200);
        }
        return http.Response('{}', 404);
      });

      final provider = AppleDiscoveryProvider(client: client);
      final feed = await provider.fetchFeed();

      expect(feed.sections.length, 2);
      expect(feed.sections[0].playlists.first.title, "Today's Hits");
      expect(feed.sections[1].tracks.first.title, 'Birds of a Feather');
      expect(
        feed.sections[1].tracks.first.albumCover,
        'https://is1.mzstatic.com/600x600.jpg',
      );

      final tracks =
          await provider.fetchPlaylistTracks(feed.sections[0].playlists.first);
      expect(tracks.single.isrc, 'USUM72403305');
      expect(tracks.single.duration, 175);
      expect(tracks.single.addonId, 'discovery:apple');
    });

    test('falls back to iTunes Search on mood when MusicKit token unavailable',
        () async {
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url.startsWith('https://music.apple.com')) {
          return http.Response('blocked', 403);
        }
        if (url.startsWith('https://itunes.apple.com/search')) {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'trackId': 555,
                  'trackName': 'Lo-Fi Rain',
                  'artistName': 'Chillhop',
                  'collectionName': 'Study Beats',
                  'trackTimeMillis': 140000,
                  'artworkUrl100': 'https://is1.mzstatic.com/100x100bb.jpg',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = AppleDiscoveryProvider(client: client);
      final feed = await provider.fetchFeed(moodId: 'chill');
      expect(feed.sections.single.tracks.single.title, 'Lo-Fi Rain');
      expect(feed.sections.single.tracks.single.duration, 140);
    });
  });

  group('TidalDiscoveryProvider', () {
    test('fetchFeed parses moods, home rows, and playlist tracks with ISRCs',
        () async {
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path == '/v1/pages/moods') {
          return http.Response(
            jsonEncode({
              'rows': [
                {
                  'modules': [
                    {
                      'pagedList': {
                        'items': [
                          {'title': 'Chill', 'apiPath': 'pages/genre_chill'},
                        ],
                      },
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (path == '/v1/pages/genres') {
          return http.Response(
            jsonEncode({
              'rows': [
                {
                  'modules': [
                    {
                      'pagedList': {
                        'items': [
                          {'title': 'Jazz', 'apiPath': 'pages/genre_jazz'},
                        ],
                      },
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (path == '/v1/pages/home') {
          return http.Response(
            jsonEncode({
              'rows': [
                {
                  'modules': [
                    {
                      'title': 'Trending Videos',
                      'type': 'VIDEO_LIST',
                      'pagedList': {
                        'items': [
                          {'id': 1, 'title': 'Video Slop'},
                        ],
                      },
                    },
                    {
                      'title': 'Hi-Res Essentials',
                      'pagedList': {
                        'items': [
                          {
                            'uuid': 'abc-123',
                            'title': 'TIDAL Masters',
                            'numberOfTracks': 30,
                            'squareImage': '1111-2222-3333',
                          },
                        ],
                      },
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (path == '/v1/playlists/abc-123/items') {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'item': {
                    'id': 888,
                    'title': 'So What',
                    'duration': 562,
                    'isrc': 'USSM15900112',
                    'artist': {'name': 'Miles Davis'},
                    'album': {
                      'title': 'Kind of Blue',
                      'cover': 'aa-bb-cc',
                    },
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final provider = TidalDiscoveryProvider(client: client);
      final feed = await provider.fetchFeed();

      expect(feed.moods.single.title, 'Chill');
      expect(feed.genres, isEmpty);
      expect(feed.sections.single.playlists.single.title, 'TIDAL Masters');
      expect(
        feed.sections.single.playlists.single.coverUrl,
        'https://resources.tidal.com/images/1111/2222/3333/640x640.jpg',
      );

      final tracks =
          await provider.fetchPlaylistTracks(feed.sections.single.playlists.single);
      expect(tracks.single.isrc, 'USSM15900112');
      expect(tracks.single.addonId, 'discovery:tidal');
      expect(
        tracks.single.albumCover,
        'https://resources.tidal.com/images/aa/bb/cc/640x640.jpg',
      );
    });
  });

  group('DiscoveryService', () {
    test('caches feed per provider+mood and refreshes on forceRefresh',
        () async {
      var calls = 0;
      final fake = _FakeProvider(
        DiscoveryProviderId.deezer,
        onFetch: () => calls++,
      );
      final service = DiscoveryService(
        providers: {DiscoveryProviderId.deezer: fake},
        initialProvider: DiscoveryProviderId.deezer,
      );

      await service.loadFeed();
      await service.loadFeed();
      expect(calls, 1);

      await service.loadFeed(forceRefresh: true);
      expect(calls, 2);

      await service.setMood('chill');
      expect(calls, 3);
    });
  });
}

class _FakeProvider implements DiscoveryProvider {
  @override
  final DiscoveryProviderId id;
  final void Function() onFetch;

  _FakeProvider(this.id, {required this.onFetch});

  @override
  Future<DiscoveryFeed> fetchFeed({String? moodId, String country = 'US'}) async {
    onFetch();
    return DiscoveryFeed(
      provider: id,
      moodId: moodId,
      moods: kDefaultDiscoveryMoods,
      sections: [
        DiscoverySection(
          id: 's1',
          title: 'Test',
          tracks: [
            Track(
              id: 't1',
              title: 'Song',
              artist: 'Artist',
              addonId: id.addonTag,
            ),
          ],
        ),
      ],
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<List<Track>> fetchPlaylistTracks(DiscoveryPlaylist playlist,
          {String country = 'US'}) async =>
      const [];
}

