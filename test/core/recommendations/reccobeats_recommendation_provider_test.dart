import 'dart:convert';

import 'package:beatboss/core/recommendations/reccobeats_recommendation_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ReccoBeatsRecommendationProvider', () {
    test('prioritizes ISRC match for seed lookup and parses recommendation ISRCs',
        () async {
      final requestedUris = <Uri>[];
      final client = MockClient((request) async {
        requestedUris.add(request.url);
        if (request.url.path == '/v1/track/search') {
          return http.Response(
            jsonEncode({
              'content': [
                {
                  'id': 'wrong-cover-id',
                  'trackTitle': 'Blinding Lights',
                  'artists': [
                    {'name': 'Cover Band'}
                  ],
                  'durationMs': 180000,
                  'isrc': 'OTHERISRC001',
                },
                {
                  'id': 'exact-isrc-seed-id',
                  'trackTitle': 'Blinding Lights',
                  'artists': [
                    {'name': 'The Weeknd'}
                  ],
                  'durationMs': 200040,
                  'isrc': 'USUG11904206',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/track/recommendation') {
          expect(request.url.queryParameters['seeds'], 'exact-isrc-seed-id');
          return http.Response(
            jsonEncode({
              'content': [
                {
                  'id': 'rec-1',
                  'trackTitle': 'Save Your Tears',
                  'artists': [
                    {'name': 'The Weeknd'}
                  ],
                  'durationMs': 215626,
                  'isrc': 'USUG12000658',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final provider = ReccoBeatsRecommendationProvider(client: client);
      final recs = await provider.similarTracksWithSeed(
        artist: 'The Weeknd',
        title: 'Blinding Lights',
        isrc: 'USUG11904206',
        limit: 10,
      );

      expect(recs, hasLength(1));
      expect(recs.first.title, 'Save Your Tears');
      expect(recs.first.artist, 'The Weeknd');
      expect(recs.first.isrc, 'USUG12000658');
      expect(recs.first.durationMs, 215626);
      expect(
        requestedUris.any((u) => u.path == '/v1/track/recommendation'),
        isTrue,
      );
    });

    test('falls back to artist+title search when ISRC is not provided',
        () async {
      final client = MockClient((request) async {
        if (request.url.path == '/v1/track/search') {
          return http.Response(
            jsonEncode({
              'content': [
                {
                  'id': 'name-matched-id',
                  'trackTitle': 'Starboy',
                  'artists': [
                    {'name': 'The Weeknd'},
                    {'name': 'Daft Punk'}
                  ],
                  'durationMs': 230453,
                  'isrc': 'USUG11600976',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/v1/track/recommendation') {
          expect(request.url.queryParameters['seeds'], 'name-matched-id');
          return http.Response(
            jsonEncode({
              'content': [
                {
                  'id': 'rec-2',
                  'trackTitle': 'I Feel It Coming',
                  'artists': [
                    {'name': 'The Weeknd'},
                    {'name': 'Daft Punk'}
                  ],
                  'durationMs': 269186,
                  'isrc': 'USUG11601013',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final provider = ReccoBeatsRecommendationProvider(client: client);
      final recs = await provider.similarTracks('The Weeknd', 'Starboy');

      expect(recs, hasLength(1));
      expect(recs.first.title, 'I Feel It Coming');
      expect(recs.first.artist, 'The Weeknd, Daft Punk');
      expect(recs.first.isrc, 'USUG11601013');
    });
  });
}

