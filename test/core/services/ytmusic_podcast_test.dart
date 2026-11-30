import 'package:beatboss/core/models/addon_models.dart';
import 'package:beatboss/core/models/models.dart';
import 'package:beatboss/core/services/ytmusic_innertube.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ytm = YtMusicInnerTube();
  const addonId = 'com.beatboss.ytmusic';

  group('YtMusicInnerTube podcast & music parsing', () {
    test('podcast episode does not label artist as Episode and sets isPodcast', () {
      final json = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'title': {
                              'runs': [
                                {'text': 'Episodes'},
                              ],
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Deep Dive into Audio'},
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Episode'},
                                            {'text': ' • '},
                                            {
                                              'text': 'Waveform Podcast',
                                              'navigationEndpoint': {
                                                'browseEndpoint': {
                                                  'browseId': 'UCpodhost123',
                                                },
                                              },
                                            },
                                            {'text': ' • '},
                                            {'text': '45 min'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                  'overlay': {
                                    'musicItemThumbnailOverlayRenderer': {
                                      'content': {
                                        'musicPlayButtonRenderer': {
                                          'playNavigationEndpoint': {
                                            'watchEndpoint': {
                                              'videoId': 'epVid001',
                                              'watchEndpointMusicSupportedConfigs': {
                                                'watchEndpointMusicConfig': {
                                                  'musicVideoType':
                                                      'MUSIC_VIDEO_TYPE_PODCAST_EPISODE',
                                                },
                                              },
                                            },
                                          },
                                        },
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final res = ytm.parseSearchResponse(json, addonId: addonId);
      expect(res.tracks, hasLength(1));
      final ep = res.tracks.first;
      expect(ep.id, 'epVid001');
      expect(ep.title, 'Deep Dive into Audio');
      expect(ep.artist, 'Waveform Podcast');
      expect(ep.artistId, 'UCpodhost123');
      expect(ep.duration, 45 * 60);
      expect(ep.isPodcast, isTrue);
    });

    test('podcast shows go into podcasts list without Podcast noise as creator', () {
      final json = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'title': {
                              'runs': [
                                {'text': 'Podcasts'},
                              ],
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Darknet Diaries'},
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Podcast • Jack Rhysider'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                  'navigationEndpoint': {
                                    'browseEndpoint': {
                                      'browseId': 'MPSPP_darknet123',
                                      'browseEndpointContextSupportedConfigs': {
                                        'browseEndpointContextMusicConfig': {
                                          'pageType':
                                              'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE',
                                        },
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final res = ytm.parseSearchResponse(json, addonId: addonId);
      expect(res.podcasts, hasLength(1));
      expect(res.playlists, isEmpty);
      expect(res.artists, isEmpty);
      final show = res.podcasts.first;
      expect(show.id, 'MPSPP_darknet123');
      expect(show.title, 'Darknet Diaries');
      expect(show.creator, 'Jack Rhysider');
    });

    test('podcast show detail parses musicMultiRowListItemRenderer episodes', () {
      final json = {
        'header': {
          'musicResponsiveHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'Darknet Diaries'},
              ],
            },
            'subtitle': {
              'runs': [
                {'text': 'Podcast • Jack Rhysider'},
              ],
            },
          },
        },
        'contents': {
          'twoColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'contents': [
                              {
                                'musicMultiRowListItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'Ep 150: Hardware Implant'},
                                    ],
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'Oct 12 • 1 hr 15 min'},
                                    ],
                                  },
                                  'onTap': {
                                    'watchEndpoint': {
                                      'videoId': 'ep150vid',
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final detail = ytm.parsePlaylistDetail(
        'MPSPP_darknet123',
        json,
        addonId: addonId,
      );
      expect(detail, isNotNull);
      expect(detail!.title, 'Darknet Diaries');
      expect(detail.creator, 'Jack Rhysider');
      expect(detail.tracks, hasLength(1));
      final ep = detail.tracks!.first;
      expect(ep.id, 'ep150vid');
      expect(ep.artist, 'Jack Rhysider');
      expect(ep.duration, 75 * 60);
      expect(ep.isPodcast, isTrue);
    });

    test('music tracks, albums, artists, and playlists remain unaffected', () {
      final json = {
        'contents': {
          'tabbedSearchResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicShelfRenderer': {
                            'title': {
                              'runs': [
                                {'text': 'Songs'},
                              ],
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Blinding Lights'},
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer': {
                                        'text': {
                                          'runs': [
                                            {'text': 'Song • The Weeknd • After Hours • 3:20'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                  'overlay': {
                                    'musicItemThumbnailOverlayRenderer': {
                                      'content': {
                                        'musicPlayButtonRenderer': {
                                          'playNavigationEndpoint': {
                                            'watchEndpoint': {
                                              'videoId': 'fHI8X4OXluQ',
                                              'watchEndpointMusicSupportedConfigs': {
                                                'watchEndpointMusicConfig': {
                                                  'musicVideoType':
                                                      'MUSIC_VIDEO_TYPE_ATV',
                                                },
                                              },
                                            },
                                          },
                                        },
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final res = ytm.parseSearchResponse(json, addonId: addonId);
      expect(res.podcasts, isEmpty);
      expect(res.tracks, hasLength(1));
      final song = res.tracks.first;
      expect(song.id, 'fHI8X4OXluQ');
      expect(song.artist, 'The Weeknd');
      expect(song.album, 'After Hours');
      expect(song.duration, 200);
      expect(song.isPodcast, isFalse);
    });

    test('Track and AddonTrack preserve isPodcast across conversions', () {
      final addonTrack = AddonTrack(
        id: 'ep1',
        title: 'Episode 1',
        artist: 'Host',
        addonId: addonId,
        isPodcast: true,
      );
      final track = addonTrack.toTrack();
      expect(track.isPodcast, isTrue);

      final roundTrip = Track.fromJson(track.toJson());
      expect(roundTrip.isPodcast, isTrue);
    });
  });
}

