import 'package:beatboss/core/models/models.dart';
import 'package:beatboss/core/services/spotify_service.dart';
import 'package:beatboss/core/utils/csv_playlist_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CsvPlaylistCodec parses Exportify/BeatBoss CSV with quotes', () {
    const csv = '\uFEFFTrack Name,Artist Name(s),Album Name\n'
        '"Hello, World","Artist A, Artist B","Album ""1"""\n'
        'Simple Track,Simple Artist,Simple Album\n';
    final parsed = CsvPlaylistCodec.parse(csv);
    expect(parsed.length, 2);
    expect(parsed[0].title, 'Hello, World');
    expect(parsed[0].artist, 'Artist A, Artist B');
    expect(parsed[0].album, 'Album "1"');
    expect(parsed[1].title, 'Simple Track');
    expect(parsed[1].artist, 'Simple Artist');
  });

  test('CsvPlaylistCodec encodes and round-trips tracks', () {
    final tracks = [
      Track(
        id: '1',
        title: 'Song, One',
        artist: 'The "Band"',
        albumTitle: 'LP',
        duration: 210,
        isrc: 'US1234567890',
      ),
    ];
    final encoded = CsvPlaylistCodec.encodeTracks(tracks);
    final parsed = CsvPlaylistCodec.parse(encoded);
    expect(parsed.length, 1);
    expect(parsed[0].title, 'Song, One');
    expect(parsed[0].artist, 'The "Band"');
    expect(parsed[0].album, 'LP');
  });

  test('SpotifyService validates Spotify, Tidal, and Apple Music playlist URLs',
      () {
    final svc = SpotifyService();
    expect(svc.isValidPlaylistUrl('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M'), isTrue);
    expect(svc.isValidPlaylistUrl('https://tidal.com/browse/playlist/12345678-1234-1234-1234-1234567890ab'), isTrue);
    expect(svc.isValidPlaylistUrl('https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb'), isTrue);
    expect(svc.isValidPlaylistUrl('https://example.com/not-a-playlist'), isFalse);
  });
}

