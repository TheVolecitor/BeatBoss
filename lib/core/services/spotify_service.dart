import 'package:dio/dio.dart';

/// Spotify Service - Scrapes public playlist data
class SpotifyService {
  final Dio _dio = Dio();

  SpotifyService() {
    _dio.options.headers = {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36',
      'Accept-Language': 'en-US,en;q=0.9',
    };
  }

  bool _isQobuzPlaylistUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host == 'play.qobuz.com' || host == 'open.qobuz.com') {
      // Accepts: play.qobuz.com/playlist/<id>, open.qobuz.com/playlist/<id>
      return segments.length >= 2 && segments[0].toLowerCase() == 'playlist';
    }
    if (host == 'qobuz.com' || host.endsWith('.qobuz.com')) {
      // Accepts: www.qobuz.com/<locale>/playlists/<slug>/<id>
      final idx = segments.indexWhere((s) => s.toLowerCase() == 'playlists');
      return idx != -1 && idx + 2 < segments.length;
    }
    return false;
  }

  bool isValidPlaylistUrl(String url) {
    final trimmed = url.trim().toLowerCase();
    return trimmed.contains('open.spotify.com/playlist/') ||
        (trimmed.contains('tidal.com/') && trimmed.contains('/playlist/')) ||
        (trimmed.contains('music.apple.com/') &&
            trimmed.contains('/playlist/')) ||
        _isQobuzPlaylistUrl(url);
  }

  Future<List<SpotifyPlaylistItem>> getPlaylistTracks(String url) async {
    final List<SpotifyPlaylistItem> results = [];
    try {
      final trimmed = url.trim();
      final lower = trimmed.toLowerCase();
      String? param;

      if (lower.contains('open.spotify.com/playlist/')) {
        // Handle https://open.spotify.com/playlist/ID?si=...
        final RegExp regex = RegExp(r'playlist/([a-zA-Z0-9]+)');
        final match = regex.firstMatch(trimmed);
        if (match != null) {
          param = match.group(1);
        }
      } else if ((lower.contains('tidal.com/') ||
              lower.contains('music.apple.com/')) &&
          lower.contains('/playlist/')) {
        param = Uri.encodeQueryComponent(trimmed);
      } else if (_isQobuzPlaylistUrl(trimmed)) {
        final normalized =
            trimmed.contains('://') ? trimmed : 'https://$trimmed';
        param = Uri.encodeQueryComponent(normalized);
      }

      if (param == null || param.isEmpty) {
        print('[Spotify] Could not extract playlist ID/URL');
        return [];
      }

      final workerUrl =
          'https://beatboss-spotify.thevolecitor.workers.dev/?playlist=$param';
      print('[Spotify] Fetching from: $workerUrl');

      final response = await _dio.get(workerUrl);

      final dynamic rawList = response.statusCode == 200
          ? (response.data is List
              ? response.data
              : (response.data is Map
                  ? (response.data['tracks'] ?? response.data['items'])
                  : null))
          : null;
      if (rawList is List) {
        for (var item in rawList) {
          if (item is! Map) continue;
          final name = (item['name'] ?? item['title'])?.toString();
          final artist = item['artist']?.toString();
          final album = (item['album'] ?? item['albumTitle'])?.toString();
          final artworkUrl = (item['artworkURL'] ??
                  item['artworkUrl'] ??
                  item['image'] ??
                  item['cover'])
              ?.toString();
          final rawDur = item['duration'] ?? item['durationSeconds'];
          int? durationSec;
          if (rawDur is num) {
            durationSec = rawDur.round();
          } else if (rawDur != null) {
            durationSec = int.tryParse(rawDur.toString());
          } else if (item['durationMs'] is num) {
            durationSec = ((item['durationMs'] as num) / 1000).round();
          }
          final isrc = item['isrc']?.toString().trim();

          if (name != null && artist != null) {
            results.add(SpotifyPlaylistItem(
              title: name,
              artist: artist,
              album: (album != null && album.isNotEmpty) ? album : null,
              artworkUrl: (artworkUrl != null && artworkUrl.isNotEmpty)
                  ? artworkUrl
                  : null,
              durationSeconds: durationSec,
              isrc: (isrc != null && isrc.isNotEmpty) ? isrc : null,
            ));
          }
        }
      }
    } catch (e) {
      print('[Spotify] Error: $e');
    }
    return results;
  }
}

class SpotifyPlaylistItem {
  final String title;
  final String artist;
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;
  final String? isrc;

  SpotifyPlaylistItem({
    required this.title,
    required this.artist,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.isrc,
  });
}
