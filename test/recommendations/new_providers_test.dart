import 'dart:convert';

import 'package:beatboss/core/recommendations/apple_music_recommendation_provider.dart';
import 'package:beatboss/core/recommendations/deezer_recommendation_provider.dart';
import 'package:beatboss/core/recommendations/rec_models.dart';
import 'package:beatboss/core/recommendations/recommendation_provider.dart';
import 'package:beatboss/core/recommendations/recommendation_service.dart';
import 'package:beatboss/core/recommendations/ytmusic_recommendation_provider.dart';
import 'package:beatboss/core/services/addon_service.dart';
import 'package:beatboss/core/services/settings_service.dart';
import 'package:beatboss/core/services/ytmusic_innertube.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _EmptyDeadProvider implements RecommendationProvider {
  @override
  String get id => 'lastfm';
  @override
  String get displayName => 'Dead Last.fm';
  @override
  Set<RecCapability> get capabilities => const {
        RecCapability.similarTracks,
        RecCapability.similarArtists,
        RecCapability.artistTopTracks,
      };
  @override
  bool get needsLogin => false;
  @override
  bool get isLoggedIn => true;
  @override
  Future<List<RecTrack>> artistTopTracks(String artist,
          {int limit = 30, int page = 1}) async =>
      const [];
  @override
  Future<List<RecTrack>> chartTopTracks({int limit = 50, int page = 1}) async =>
      const [];
  @override
  Future<List<RecArtist>> similarArtists(String artist,
          {int limit = 20}) async =>
      const [];
  @override
  Future<List<RecTrack>> similarTracks(String artist, String title,
          {int limit = 50}) async =>
      const [];
  @override
  Future<List<RecTrack>> station(StationKind kind) async => const [];
  @override
  Future<List<RecTrack>> tagTopTracks(String tag,
          {int limit = 30, int page = 1}) async =>
      const [];
  @override
  Future<List<RecArtist>> userTopArtists(
          {String period = '3month', int limit = 10}) async =>
      const [];
}

class _FakeSettings extends SettingsService {
  String _autoplayId = SettingsService.autoplayAuto;

  @override
  String get recProviderId => 'lastfm';

  @override
  String get autoplayProviderId => _autoplayId;
}

void main() {
  test('YtMusicRecommendationProvider parses charts, radio similarTracks, and similarArtists',
      () async {
    final client = MockClient((req) async {
      final path = req.url.path;
      final body = jsonDecode(req.body) as Map<String, dynamic>;

      if (path.endsWith('/browse') && body['browseId'] == 'FEmusic_charts') {
        return http.Response(
          jsonEncode({
            'contents': {
              'singleColumnBrowseResultsRenderer': {
                'tabs': [
                  {
                    'tabRenderer': {
                      'content': {
                        'sectionListRenderer': {
                          'contents': [
                            {
                              'musicCarouselShelfRenderer': {
                                'contents': [
                                  {
                                    'musicResponsiveListItemRenderer': {
                                      'flexColumns': [
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Chart Hit'}
                                              ]
                                            }
                                          }
                                        },
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Song • Chart Artist'}
                                              ]
                                            }
                                          }
                                        }
                                      ],
                                      'overlay': {
                                        'musicItemThumbnailOverlayRenderer': {
                                          'content': {
                                            'musicPlayButtonRenderer': {
                                              'playNavigationEndpoint': {
                                                'watchEndpoint': {
                                                  'videoId': 'chartVid001'
                                                }
                                              }
                                            }
                                          }
                                        }
                                      }
                                    }
                                  }
                                ]
                              }
                            }
                          ]
                        }
                      }
                    }
                  }
                ]
              }
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (path.endsWith('/search')) {
        return http.Response(
          jsonEncode({
            'contents': {
              'tabbedSearchResultsRenderer': {
                'tabs': [
                  {
                    'tabRenderer': {
                      'content': {
                        'sectionListRenderer': {
                          'contents': [
                            {
                              'itemSectionRenderer': {
                                'contents': [
                                  {
                                    'musicResponsiveListItemRenderer': {
                                      'flexColumns': [
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Seed Song'}
                                              ]
                                            }
                                          }
                                        },
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Song • Seed Artist'}
                                              ]
                                            }
                                          }
                                        }
                                      ],
                                      'overlay': {
                                        'musicItemThumbnailOverlayRenderer': {
                                          'content': {
                                            'musicPlayButtonRenderer': {
                                              'playNavigationEndpoint': {
                                                'watchEndpoint': {
                                                  'videoId': 'seedVid0001'
                                                }
                                              }
                                            }
                                          }
                                        }
                                      }
                                    }
                                  },
                                  {
                                    'musicResponsiveListItemRenderer': {
                                      'flexColumns': [
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Seed Artist'}
                                              ]
                                            }
                                          }
                                        },
                                        {
                                          'musicResponsiveListItemFlexColumnRenderer': {
                                            'text': {
                                              'runs': [
                                                {'text': 'Artist'}
                                              ]
                                            }
                                          }
                                        }
                                      ],
                                      'navigationEndpoint': {
                                        'browseEndpoint': {
                                          'browseId': 'UCseedArtist1',
                                          'browseEndpointContextSupportedConfigs': {
                                            'browseEndpointContextMusicConfig': {
                                              'pageType':
                                                  'MUSIC_PAGE_TYPE_ARTIST'
                                            }
                                          }
                                        }
                                      }
                                    }
                                  }
                                ]
                              }
                            }
                          ]
                        }
                      }
                    }
                  }
                ]
              }
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (path.endsWith('/next')) {
        expect(body['playlistId'], 'RDAMVMseedVid0001');
        return http.Response(
          jsonEncode({
            'contents': {
              'singleColumnMusicWatchNextResultsRenderer': {
                'tabbedRenderer': {
                  'watchNextTabbedResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'musicQueueRenderer': {
                              'content': {
                                'playlistPanelRenderer': {
                                  'contents': [
                                    {
                                      'playlistPanelVideoRenderer': {
                                        'videoId': 'seedVid0001',
                                        'title': {
                                          'runs': [
                                            {'text': 'Seed Song'}
                                          ]
                                        }
                                      }
                                    },
                                    {
                                      'playlistPanelVideoRenderer': {
                                        'videoId': 'radioVid002',
                                        'title': {
                                          'runs': [
                                            {'text': 'Radio Match'}
                                          ]
                                        },
                                        'longBylineText': {
                                          'runs': [
                                            {'text': 'Related Artist • 3:21'}
                                          ]
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            }
                          }
                        }
                      }
                    ]
                  }
                }
              }
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (path.endsWith('/browse') && body['browseId'] == 'UCseedArtist1') {
        return http.Response(
          jsonEncode({
            'contents': {
              'singleColumnBrowseResultsRenderer': {
                'tabs': [
                  {
                    'tabRenderer': {
                      'content': {
                        'sectionListRenderer': {
                          'contents': [
                            {
                              'musicCarouselShelfRenderer': {
                                'contents': [
                                  {
                                    'musicTwoRowItemRenderer': {
                                      'title': {
                                        'runs': [
                                          {'text': 'Similar Band'}
                                        ]
                                      },
                                      'navigationEndpoint': {
                                        'browseEndpoint': {
                                          'browseId': 'UCsimBand01',
                                          'browseEndpointContextSupportedConfigs': {
                                            'browseEndpointContextMusicConfig': {
                                              'pageType':
                                                  'MUSIC_PAGE_TYPE_ARTIST'
                                            }
                                          }
                                        }
                                      }
                                    }
                                  }
                                ]
                              }
                            }
                          ]
                        }
                      }
                    }
                  }
                ]
              }
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      return http.Response('{}', 404);
    });

    final provider = YtMusicRecommendationProvider(
      innerTube: YtMusicInnerTube(client: client),
    );

    final charts = await provider.chartTopTracks();
    expect(charts.map((t) => t.title), ['Chart Hit']);
    expect(charts.first.artist, 'Chart Artist');

    final similar = await provider.similarTracks('Seed Artist', 'Seed Song');
    expect(similar.map((t) => t.title), ['Radio Match']);
    expect(similar.first.artist, 'Related Artist');

    final artists = await provider.similarArtists('Seed Artist');
    expect(artists.map((a) => a.name), ['Similar Band']);
  });

  test('DeezerRecommendationProvider parses charts and interleaves related-artist top tracks',
      () async {
    final client = MockClient((req) async {
      final path = req.url.path;
      if (path == '/chart/0/tracks') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'title': 'Deezer Chart 1',
                'artist': {'name': 'Chart Singer'},
                'album': {
                  'title': 'Chart Album',
                  'cover_big': 'https://cdn.deezer.com/big.jpg'
                },
              }
            ]
          }),
          200,
        );
      }
      if (path == '/search/artist') {
        final q = req.url.queryParameters['q'];
        if (q == 'Seed Artist') {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 10, 'name': 'Seed Artist'}
              ]
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 20, 'name': 'Rel Artist'}
            ]
          }),
          200,
        );
      }
      if (path == '/artist/10/related') {
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 20, 'name': 'Rel Artist'}
            ]
          }),
          200,
        );
      }
      if (path == '/artist/20/top') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'title': 'Rel Top Track',
                'artist': {'name': 'Rel Artist'},
                'album': {'title': 'Rel Album'},
                'isrc': 'US1234567890',
              }
            ]
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final deezer = DeezerRecommendationProvider(client: client);
    final charts = await deezer.chartTopTracks();
    expect(charts.first.title, 'Deezer Chart 1');
    expect(charts.first.imageUrl, 'https://cdn.deezer.com/big.jpg');

    final sim = await deezer.similarTracks('Seed Artist', 'Seed Song');
    expect(sim.map((t) => t.title), ['Rel Top Track']);
    expect(sim.first.isrc, 'US1234567890');
  });

  test('AppleMusicRecommendationProvider parses RSS charts and upscales artwork',
      () async {
    final client = MockClient((req) async {
      expect(req.url.host, 'rss.marketingtools.apple.com');
      return http.Response(
        jsonEncode({
          'feed': {
            'results': [
              {
                'name': 'Apple Hit',
                'artistName': 'Apple Star',
                'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/100x100bb.jpg',
              }
            ]
          }
        }),
        200,
      );
    });

    final apple = AppleMusicRecommendationProvider(client: client);
    final charts = await apple.chartTopTracks();
    expect(charts.map((t) => t.title), ['Apple Hit']);
    expect(
      charts.first.imageUrl,
      'https://is1-ssl.mzstatic.com/image/600x600bb.jpg',
    );
  });

  test('RecommendationService falls back for autoplay/radio when active provider returns empty',
      () async {
    final deezerClient = MockClient((req) async {
      if (req.url.path == '/search/artist') {
        final q = req.url.queryParameters['q'];
        if (q == 'Seed') {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 10, 'name': 'Seed'}
              ]
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 20, 'name': 'Backup Artist'}
            ]
          }),
          200,
        );
      }
      if (req.url.path == '/artist/10/related') {
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 20, 'name': 'Backup Artist'}
            ]
          }),
          200,
        );
      }
      if (req.url.path == '/artist/20/top') {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'title': 'Fallback Radio Track',
                'artist': {'name': 'Backup Artist'},
              }
            ]
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final settings = _FakeSettings();
    final addons = AddonService(settingsService: settings);
    final service = RecommendationService(
      settings: settings,
      addons: addons,
      providers: [
        _EmptyDeadProvider(),
        DeezerRecommendationProvider(client: deezerClient),
      ],
    );

    final tracks = await service.similarTracksOf('Seed', 'Song');
    expect(tracks.map((t) => t.title), ['Fallback Radio Track']);

    final artists = await service.similarArtistsOf('Seed');
    expect(artists.map((a) => a.name), ['Backup Artist']);

    settings._autoplayId = 'deezer';
    expect(service.autoplayProvider.id, 'deezer');
  });
}

