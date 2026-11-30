import 'package:beatboss/core/services/animated_artwork_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnimatedArtworkService', () {
    test('queries /api/v1/artwork/search and caches response', () async {
      var calls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://artwork.m8tec.top'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.endsWith('.m3u8')) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '#EXTM3U',
                ),
              );
              return;
            }
            calls++;
            expect(options.path, '/api/v1/artwork/search');
            expect(options.queryParameters['artist'], 'LINKIN PARK');
            expect(options.queryParameters['album'], 'LIVING THINGS');
            expect(options.queryParameters['title'], 'BURN IT DOWN');
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'url': 'https://example.com/square.m3u8',
                  'url_tall': 'https://example.com/tall.m3u8',
                  'artist': 'LINKIN PARK',
                  'album': 'LIVING THINGS',
                  'isCached': true,
                },
              ),
            );
          },
        ),
      );

      final service = AnimatedArtworkService(dio: dio);
      final first = await service.search(
        artist: 'LINKIN PARK',
        album: 'LIVING THINGS',
        title: 'BURN IT DOWN',
      );
      final second = await service.search(
        artist: 'linkin park',
        album: 'living things',
        title: 'burn it down',
      );

      expect(first?.url, 'https://example.com/square.m3u8');
      expect(first?.urlTall, 'https://example.com/tall.m3u8');
      expect(first?.preferredSquareUrl, 'https://example.com/square.m3u8');
      expect(second?.preferredSquareUrl, 'https://example.com/square.m3u8');
      expect(calls, 1);
    });

    test('falls back to url_tall when url is missing', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://artwork.m8tec.top'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'url': null,
                  'url_tall': 'https://example.com/tall.m3u8',
                },
              ),
            );
          },
        ),
      );

      final service = AnimatedArtworkService(dio: dio);
      final res = await service.search(artist: 'Gorillaz', album: 'Plastic Beach');
      expect(res?.preferredSquareUrl, 'https://example.com/tall.m3u8');
    });

    test('returns null without hitting API when artist is empty', () async {
      var calls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://artwork.m8tec.top'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.endsWith('.m3u8')) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '#EXTM3U',
                ),
              );
              return;
            }
            calls++;
            handler.next(options);
          },
        ),
      );

      final service = AnimatedArtworkService(dio: dio);
      final res = await service.search(artist: '   ', album: 'Album');
      expect(res, isNull);
      expect(calls, 0);
    });

    test('pickBestHlsVariant selects highest resolution H.264 (avc1) stream', () {
      const m3u8 = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=293430,CODECS="avc1.64001f",RESOLUTION=360x360
https://example.com/360.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2499558,CODECS="avc1.64001f",RESOLUTION=768x768
https://example.com/768.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5500000,CODECS="avc1.640020",RESOLUTION=1080x1080
https://example.com/1080.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=30635508,CODECS="hvc1.2.20000000.H150.B0",RESOLUTION=2160x2160
https://example.com/2160_hevc.m3u8
''';

      expect(
        AnimatedArtworkService.pickBestHlsVariant(
            m3u8, 'https://example.com/master.m3u8'),
        'https://example.com/1080.m3u8',
      );
    });
  });
}

