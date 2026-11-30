import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../utils/platform_helper.dart';
import 'audio_player_service.dart';
import 'local_library_service.dart';
import 'settings_service.dart';

/// Bridges Flutter playback & library state to [BeatBossAutoMediaService] on
/// Android so BeatBoss appears as a browsable media source in Android Auto.
class AndroidAutoService {
  static const MethodChannel _channel =
      MethodChannel('com.beatboss.app/android_auto');

  final AudioPlayerService _player;
  final LocalLibraryService _library;
  final SettingsService _settings;

  String? _lastQueueSig;
  String? _lastPlaybackSig;
  DateTime? _lastPosSync;
  int _lastDownloadedCount = -1;
  bool _initialized = false;

  AndroidAutoService({
    required AudioPlayerService player,
    required LocalLibraryService library,
    required SettingsService settings,
  })  : _player = player,
        _library = library,
        _settings = settings;

  Future<void> init() async {
    if (_initialized || kIsWeb || !PlatformHelper.isAndroid) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAutoCommand') {
        final args = call.arguments;
        if (args is Map) {
          final cmd = args['command']?.toString();
          final arg = args['arg']?.toString();
          if (cmd != null && cmd.isNotEmpty) {
            await _handleCommand(cmd, arg);
          }
        }
      }
    });

    _player.addListener(_onPlayerChanged);
    _library.addListener(_syncLibrary);
    _settings.addListener(_onSettingsChanged);

    await _syncLibrary();
    _syncQueue();
    _syncPlaybackState(force: true);

    try {
      final pending =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('setReady');
      if (pending != null) {
        final cmd = pending['command']?.toString();
        final arg = pending['arg']?.toString();
        if (cmd != null && cmd.isNotEmpty) {
          await _handleCommand(cmd, arg);
        }
      }
    } catch (_) {
      // Ignore in tests or non-Android-activity contexts.
    }
  }

  void _onSettingsChanged() {
    final count = _settings.downloadedCount;
    if (count != _lastDownloadedCount) {
      _lastDownloadedCount = count;
      _syncLibrary();
    }
  }

  void _onPlayerChanged() {
    _syncQueue();
    _syncPlaybackState();
  }

  List<Map<String, String>> _encodeTracks(List<Track> tracks) {
    return [
      for (final t in tracks)
        {
          'id': t.id.toString(),
          'title': t.title,
          'artist': t.artist,
          'art': t.albumCover ?? '',
        },
    ];
  }

  void _syncQueue() {
    final queue = _player.internalQueue;
    final ids = _player.queueIds;
    final sig = '${queue.length}|${ids.isEmpty ? '' : ids.first}|${ids.isEmpty ? '' : ids.last}';
    if (sig == _lastQueueSig) return;
    _lastQueueSig = sig;

    _channel.invokeMethod<bool>('syncQueue', {
      'json': jsonEncode(_encodeTracks(queue)),
    }).catchError((_) => false);
  }

  Future<void> _syncLibrary() async {
    final favs = _library.getFavourites();
    final libs = _library.getLibraries();
    final playlists = [
      for (final lib in libs)
        {
          'id': lib.id,
          'name': lib.name,
          'tracks': _encodeTracks(_library.getLibraryTracks(lib.id)),
        },
    ];
    final downloads = _settings.getDownloadedTracksList();
    _lastDownloadedCount = downloads.length;

    try {
      await _channel.invokeMethod<bool>('syncLibrary', {
        'favourites': jsonEncode(_encodeTracks(favs)),
        'playlists': jsonEncode(playlists),
        'downloads': jsonEncode(_encodeTracks(downloads)),
      });
    } catch (_) {}
  }

  void _syncPlaybackState({bool force = false}) {
    final track = _player.currentTrack;
    final title = track?.title ?? '';
    final artist = track?.artist ?? '';
    final album = track?.albumTitle ?? '';
    final artUrl = track?.albumCover ?? '';
    final isPlaying = _player.isPlaying;
    final posMs = _player.position.inMilliseconds;
    final durMs = _player.duration.inMilliseconds;

    final sig = '$title|$artist|$album|$artUrl|$isPlaying|$durMs';
    final now = DateTime.now();
    final posDue = _lastPosSync == null ||
        now.difference(_lastPosSync!).inSeconds >= 2;
    if (!force && sig == _lastPlaybackSig && !posDue) return;

    _lastPlaybackSig = sig;
    _lastPosSync = now;

    _channel.invokeMethod<bool>('syncPlaybackState', {
      'title': title,
      'artist': artist,
      'album': album,
      'artUrl': artUrl,
      'isPlaying': isPlaying,
      'positionMs': posMs,
      'durationMs': durMs,
    }).catchError((_) => false);
  }

  Future<void> _handleCommand(String command, String? arg) async {
    switch (command) {
      case 'play':
        if (!_player.isPlaying) {
          await _player.togglePlayPause();
        }
        break;
      case 'pause':
        if (_player.isPlaying) {
          await _player.pause();
        }
        break;
      case 'next':
        await _player.nextTrack();
        break;
      case 'previous':
        await _player.previousTrack();
        break;
      case 'seekTo':
        final ms = int.tryParse(arg ?? '');
        if (ms != null) {
          await _player.seekTo(Duration(milliseconds: ms));
        }
        break;
      case 'playMediaId':
        if (arg != null) {
          await _playMediaId(arg);
        }
        break;
      case 'playFromSearch':
        if (arg != null && arg.trim().isNotEmpty) {
          await _playFromSearch(arg.trim());
        }
        break;
    }
  }

  Future<void> _playMediaId(String mediaId) async {
    if (mediaId.startsWith('queue:')) {
      final idx = int.tryParse(mediaId.substring('queue:'.length));
      if (idx != null && idx >= 0 && idx < _player.internalQueue.length) {
        await _player.playFromQueue(idx);
      }
      return;
    }
    if (mediaId.startsWith('fav:')) {
      final idx = int.tryParse(mediaId.substring('fav:'.length));
      final favs = _library.getFavourites();
      if (idx != null && idx >= 0 && idx < favs.length) {
        await _player.playAll(favs, startIndex: idx);
      }
      return;
    }
    if (mediaId.startsWith('dl:')) {
      final idx = int.tryParse(mediaId.substring('dl:'.length));
      final dls = _settings.getDownloadedTracksList();
      if (idx != null && idx >= 0 && idx < dls.length) {
        await _player.playAll(dls, startIndex: idx);
      }
      return;
    }
    if (mediaId.startsWith('pltrack:')) {
      final rest = mediaId.substring('pltrack:'.length);
      final sep = rest.lastIndexOf(':');
      if (sep <= 0) return;
      final libId = rest.substring(0, sep);
      final idx = int.tryParse(rest.substring(sep + 1));
      final tracks = _library.getLibraryTracks(libId);
      if (idx != null && idx >= 0 && idx < tracks.length) {
        await _player.playAll(tracks, startIndex: idx);
      }
    }
  }

  Future<void> _playFromSearch(String query) async {
    final q = query.toLowerCase();
    final pool = <Track>[
      ..._library.getFavourites(),
      ..._settings.getDownloadedTracksList(),
      for (final lib in _library.getLibraries())
        ..._library.getLibraryTracks(lib.id),
    ];
    for (final track in pool) {
      if (track.title.toLowerCase().contains(q) ||
          track.artist.toLowerCase().contains(q)) {
        await _player.playSingleTrack(track);
        return;
      }
    }
  }
}

