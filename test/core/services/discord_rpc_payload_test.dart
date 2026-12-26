import 'package:beatboss/core/models/models.dart';
import 'package:beatboss/core/services/discord_rpc_payload.dart';
import 'package:beatboss/core/services/discord_rpc_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final track = Track(
    id: '123',
    title: 'Champion',
    artist: 'Kanye West',
    albumTitle: 'Graduation',
    albumCover: 'https://example.com/cover.jpg',
    duration: 167,
  );

  test('playing state uses BeatBoss with addon header, song name sidebar, album large_text, and logo/quality small image', () {
    final activity = buildDiscordActivity(
      track: track,
      isPlaying: true,
      position: const Duration(seconds: 30),
      duration: const Duration(seconds: 167),
      options: const DiscordRpcOptions(
        showAddonName: true,
        addonName: 'Tidal',
        showAlbum: true,
        showCoverArt: true,
        qualityText: 'FLAC 16-bit/44.1kHz',
      ),
    )!;

    expect(activity['type'], 2);
    expect(activity['status_display_type'], 2);
    expect(activity['name'], 'BeatBoss with Tidal');
    expect(activity['details'], 'Champion');
    expect(activity['state'], 'Kanye West');

    final assets = activity['assets'] as Map<String, dynamic>;
    expect(assets['large_image'], 'https://example.com/cover.jpg');
    expect(assets['large_text'], 'Graduation');
    expect(assets['small_image'], 'logo');
    expect(assets['small_text'], 'FLAC 16-bit/44.1kHz');
  });

  test('paused state uses pause small_image and keeps album large_text', () {
    final activity = buildDiscordActivity(
      track: track,
      isPlaying: false,
      options: const DiscordRpcOptions(
        showAddonName: false,
        addonName: 'Tidal',
        showAlbum: true,
        showCoverArt: true,
        showPauseState: true,
        qualityText: 'FLAC 16-bit/44.1kHz',
      ),
    )!;

    expect(activity['name'], 'BeatBoss');
    expect(activity['status_display_type'], 2);
    final assets = activity['assets'] as Map<String, dynamic>;
    expect(assets['large_text'], 'Graduation');
    expect(assets['small_image'], 'pause');
    expect(assets['small_text'], 'Paused');
  });
}

