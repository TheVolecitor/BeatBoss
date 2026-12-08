import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beatboss/core/services/jellyfin_addon_handler.dart';
import 'package:beatboss/core/services/settings_service.dart';
import 'package:beatboss/core/services/subsonic_addon_handler.dart';

class _FakeSettingsService extends SettingsService {
  final Map<String, Map<String, dynamic>> _addonSettings = {};

  @override
  Map<String, dynamic> getAddonSettings(String addonId) =>
      Map<String, dynamic>.from(_addonSettings[addonId] ?? const {});

  @override
  Future<void> setAddonSetting(
      String addonId, String key, dynamic value) async {
    final map = _addonSettings.putIfAbsent(addonId, () => {});
    map[key] = value;
  }
}

typedef _MockResponder = ({int statusCode, dynamic body}) Function(
  RequestOptions options,
);

class _MockAdapter implements HttpClientAdapter {
  final _MockResponder responder;
  final List<RequestOptions> requests = [];

  _MockAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final res = responder(options);
    final bytes = utf8.encode(jsonEncode(res.body));
    return ResponseBody.fromBytes(
      bytes,
      res.statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('SubsonicAddonHandler', () {
    test('normalizeServerUrl adds https and strips trailing slashes', () {
      expect(
        SubsonicAddonHandler.normalizeServerUrl('music.example.com///'),
        'https://music.example.com',
      );
      expect(
        SubsonicAddonHandler.normalizeServerUrl('http://192.168.1.10:4533/'),
        'http://192.168.1.10:4533',
      );
    });

    test('buildAuthParams computes salted MD5 token', () {
      final settings = _FakeSettingsService();
      final handler = SubsonicAddonHandler(settingsService: settings);
      final params = handler.buildAuthParams(
        username: 'alice',
        password: 'secret',
        saltOverride: 'mysalt',
      );
      expect(params['u'], 'alice');
      expect(params['s'], 'mysalt');
      expect(
        params['t'],
        md5.convert(utf8.encode('secretmysalt')).toString(),
      );
      expect(params['v'], '1.16.1');
      expect(params['c'], 'BeatBoss');
      expect(params['f'], 'json');
    });

    test('configureAndTest, search, stream, and lyrics work end-to-end',
        () async {
      final settings = _FakeSettingsService();
      final dio = Dio();
      dio.httpClientAdapter = _MockAdapter((opts) {
        if (opts.path.endsWith('/rest/ping.view')) {
          return (
            statusCode: 200,
            body: {
              'subsonic-response': {'status': 'ok', 'version': '1.16.1'}
            },
          );
        }
        if (opts.path.endsWith('/rest/search3.view')) {
          return (
            statusCode: 200,
            body: {
              'subsonic-response': {
                'status': 'ok',
                'searchResult3': {
                  'song': [
                    {
                      'id': 's1',
                      'title': 'Midnight City',
                      'artist': 'M83',
                      'album': 'Hurry Up',
                      'duration': 243,
                      'bitDepth': 24,
                      'samplingRate': 96000,
                      'suffix': 'flac',
                    }
                  ],
                  'album': [
                    {
                      'id': 'al1',
                      'name': 'Hurry Up',
                      'artist': 'M83',
                      'songCount': 22,
                      'year': 2011,
                    }
                  ],
                  'artist': [
                    {'id': 'ar1', 'name': 'M83'}
                  ],
                }
              }
            },
          );
        }
        if (opts.path.endsWith('/rest/getSong.view')) {
          return (
            statusCode: 200,
            body: {
              'subsonic-response': {
                'status': 'ok',
                'song': {
                  'id': 's1',
                  'title': 'Midnight City',
                  'artist': 'M83',
                  'album': 'Hurry Up',
                  'duration': 243,
                  'suffix': 'flac',
                  'bitDepth': 24,
                  'samplingRate': 96000,
                  'bitRate': 2800,
                }
              }
            },
          );
        }
        if (opts.path.endsWith('/rest/getLyricsBySongId.view')) {
          return (
            statusCode: 200,
            body: {
              'subsonic-response': {
                'status': 'ok',
                'lyricsList': {
                  'structuredLyrics': [
                    {
                      'synced': true,
                      'line': [
                        {'start': 12500, 'value': 'Waiting in a car'},
                      ],
                    }
                  ],
                },
              }
            },
          );
        }
        return (statusCode: 404, body: {});
      });

      final handler = SubsonicAddonHandler(settingsService: settings, dio: dio);
      expect(handler.isConfigured, isFalse);

      await handler.configureAndTest(
        serverUrl: 'https://navidrome.local/',
        username: 'ayush',
        password: 'pw',
      );
      expect(handler.isConfigured, isTrue);

      final searchRes = await handler.search('M83');
      expect(searchRes, isNotNull);
      expect(searchRes!.tracks.single.title, 'Midnight City');
      expect(searchRes.tracks.single.hiRes, isTrue);
      expect(searchRes.albums.single.title, 'Hurry Up');
      expect(searchRes.artists.single.name, 'M83');

      final stream = await handler.getStreamResult('s1');
      expect(stream, isNotNull);
      expect(stream!.url, contains('/rest/stream.view'));
      expect(stream.url, contains('id=s1'));
      expect(stream.format, 'flac');
      expect(stream.bitDepth, 24);
      expect(stream.sampleRate, 96000);

      final lrc = await handler.getLyrics('M83', 'Midnight City', trackId: 's1');
      expect(lrc, '[00:12.50]Waiting in a car');
    });
  });

  group('JellyfinAddonHandler', () {
    test('authenticateAndSave, search, stream, and lyrics work end-to-end',
        () async {
      final settings = _FakeSettingsService();
      final dio = Dio();
      dio.httpClientAdapter = _MockAdapter((opts) {
        if (opts.path.endsWith('/Users/AuthenticateByName')) {
          return (
            statusCode: 200,
            body: {
              'AccessToken': 'tok_123',
              'User': {'Id': 'usr_456', 'Name': 'ayush'},
            },
          );
        }
        if (opts.path.endsWith('/Users/usr_456/Items') &&
            opts.queryParameters.containsKey('searchTerm')) {
          return (
            statusCode: 200,
            body: {
              'Items': [
                {
                  'Id': 'jf_song_1',
                  'Type': 'Audio',
                  'Name': 'Resonance',
                  'Artists': ['HOME'],
                  'Album': 'Odyssey',
                  'RunTimeTicks': 2120000000,
                  'MediaSources': [
                    {
                      'Container': 'flac',
                      'MediaStreams': [
                        {'Type': 'Audio', 'BitDepth': 16, 'SampleRate': 44100}
                      ]
                    }
                  ],
                },
                {
                  'Id': 'jf_alb_1',
                  'Type': 'MusicAlbum',
                  'Name': 'Odyssey',
                  'AlbumArtist': 'HOME',
                  'ProductionYear': 2014,
                  'ChildCount': 12,
                },
              ],
            },
          );
        }
        if (opts.path.endsWith('/Users/usr_456/Items/jf_song_1')) {
          return (
            statusCode: 200,
            body: {
              'Id': 'jf_song_1',
              'Name': 'Resonance',
              'Artists': ['HOME'],
              'Album': 'Odyssey',
              'RunTimeTicks': 2120000000,
              'MediaSources': [
                {
                  'Container': 'flac',
                  'Bitrate': 950000,
                  'MediaStreams': [
                    {'Type': 'Audio', 'BitDepth': 16, 'SampleRate': 44100}
                  ]
                }
              ],
            },
          );
        }
        if (opts.path.endsWith('/Audio/jf_song_1/Lyrics')) {
          return (
            statusCode: 200,
            body: {
              'Lyrics': [
                {'Start': 65000000, 'Text': 'Instrumental'}
              ],
            },
          );
        }
        return (statusCode: 404, body: {});
      });

      final handler = JellyfinAddonHandler(settingsService: settings, dio: dio);
      expect(handler.isConfigured, isFalse);

      await handler.authenticateAndSave(
        serverUrl: 'https://jf.example.com/',
        username: 'ayush',
        password: 'pw',
      );
      expect(handler.isConfigured, isTrue);

      final res = await handler.search('Resonance');
      expect(res, isNotNull);
      expect(res!.tracks.single.title, 'Resonance');
      expect(res.albums.single.title, 'Odyssey');

      final stream = await handler.getStreamResult('jf_song_1');
      expect(stream, isNotNull);
      expect(stream!.url, contains('/Audio/jf_song_1/stream'));
      expect(stream.url, contains('api_key=tok_123'));
      expect(stream.format, 'flac');

      final lrc =
          await handler.getLyrics('HOME', 'Resonance', trackId: 'jf_song_1');
      expect(lrc, '[00:06.50]Instrumental');
    });
  });
}

