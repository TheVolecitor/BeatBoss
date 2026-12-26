import 'package:beatboss/core/discovery/discovery_models.dart';
import 'package:beatboss/core/services/share_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShareService payload codec', () {
    test('round-trips track payload with full metadata', () {
      const payload = SharePayload(
        type: ShareEntityType.track,
        id: 'dQw4w9WgXcQ',
        addonId: 'com.beatboss.ytmusic',
        addonName: 'YouTube Music',
        title: 'Never Gonna Give You Up',
        artist: 'Rick Astley',
        album: 'Whenever You Need Somebody',
        artworkUrl: 'https://example.com/art.jpg',
        durationSeconds: 213,
      );

      final url = ShareService.buildShareUrl(payload);
      expect(url, startsWith('https://beatboss.thevolecitor.qzz.io/share/?d='));
      expect(Uri.parse(url).queryParameters['d']!.contains('='), isFalse);

      final parsed = ShareService.parseUri(Uri.parse(url));
      expect(parsed, isNotNull);
      expect(parsed!.type, ShareEntityType.track);
      expect(parsed.id, 'dQw4w9WgXcQ');
      expect(parsed.addonId, 'com.beatboss.ytmusic');
      expect(parsed.addonName, 'YouTube Music');
      expect(parsed.title, 'Never Gonna Give You Up');
      expect(parsed.artist, 'Rick Astley');
      expect(parsed.album, 'Whenever You Need Somebody');
      expect(parsed.artworkUrl, 'https://example.com/art.jpg');
      expect(parsed.durationSeconds, 213);
    });

    test('round-trips discovery playlist deep link', () {
      final payload = SharePayload(
        type: ShareEntityType.playlist,
        id: 'RDCLAK5uy_test',
        addonId: ShareService.discoveryAddonId(DiscoveryProviderId.tidal),
        addonName: 'Tidal',
        title: 'Chill Mix',
        artist: 'Tidal Editorial',
        browseId: 'playlist',
      );

      final deepLink = ShareService.buildDeepLink(payload);
      expect(deepLink, startsWith('beatboss://share?d='));

      final parsed = ShareService.parseUri(Uri.parse(deepLink));
      expect(parsed, isNotNull);
      expect(parsed!.isDiscoveryAddon, isTrue);
      expect(parsed.discoveryProvider, DiscoveryProviderId.tidal);
      expect(parsed.type, ShareEntityType.playlist);
      expect(parsed.id, 'RDCLAK5uy_test');
      expect(parsed.browseId, 'playlist');
    });

    test('decodes fragment-based share URIs', () {
      const payload = SharePayload(
        type: ShareEntityType.album,
        id: 'alb_123',
        addonId: 'com.nullbeat.addon.abc',
        addonName: 'NullBeat',
        title: 'Random Access Memories',
        artist: 'Daft Punk',
      );
      final encoded = ShareService.encodePayload(payload);
      final parsed = ShareService.parseUri(
        Uri.parse('https://beatboss.thevolecitor.qzz.io/share/#d=$encoded'),
      );
      expect(parsed, isNotNull);
      expect(parsed!.type, ShareEntityType.album);
      expect(parsed.addonId, 'com.nullbeat.addon.abc');
    });

    test('returns null for invalid payloads', () {
      expect(ShareService.decodePayload(''), isNull);
      expect(ShareService.decodePayload('not-valid-base64!!!'), isNull);
      expect(
        ShareService.parseUri(Uri.parse('beatboss://share')),
        isNull,
      );
    });
  });
}

