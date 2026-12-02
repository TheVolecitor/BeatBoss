import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../utils/platform_helper.dart';
import 'addon_service.dart';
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
  final AddonService _addons;

  String? _lastQueueSig;
  String? _lastPlaybackSig;
  DateTime? _lastPosSync;
  int _lastDownloadedCount = -1;
  String? _lastAddonId;
  bool _initialized = false;

  List<Track> _mergedFavourites = const [];
  final Map<String, List<Track>> _playlistTracksCache = {};

  AndroidAutoService({
    required AudioPlayerService player,
    required LocalLibraryService library,
    required SettingsService settings,
    required AddonService addons,
  })  : _player = player,
        _library = library,
        _settings = settings,
        _addons = addons;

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
    _addons.addListener(_onAddonsChanged);
    _lastAddonId = _addons.activeAddonId;

    await _syncLibrary();
    _syncQueue();
    _syncPlaybackState(force: true);

    try {
      final pending =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('setReady');
      if (pending != null) {
        final cmd = pending['command']?.toString();
        final arg = argsStr(pending['arg']);
        if (cmd != null && cmd.isNotEmpty) {
          await _handleCommand(cmd, arg);
        }
      }
    } catch (_) {
      // Ignore in tests or non-Android-activity contexts.
    }
  }

  String? argsStr(dynamic v) => v?.toString();

  void _onSettingsChanged() {
    final count = _settings.downloadedCount;
    if (count != _lastDownloadedCount) {
      _lastDownloadedCount = count;
      _syncLibrary();
    }
  }

  void _onAddonsChanged() {
    if (_addons.activeAddonId != _lastAddonId) {
      _lastAddonId = _addons.activeAddonId;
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
    final curIdx = _player.currentIndex;
    final sig =
        '${queue.length}|$curIdx|${ids.isEmpty ? '' : ids.first}|${ids.isEmpty ? '' : ids.last}';
    if (sig == _lastQueueSig) return;
    _lastQueueSig = sig;

    _channel.invokeMethod<bool>('syncQueue', {
      'json': jsonEncode(_encodeTracks(queue)),
      'currentIndex': curIdx,
    }).catchError((_) => false);
  }

  Future<void> _syncLibrary() async {
    final localFavs = _library.getFavourites();
    final mergedFavs = <Track>[...localFavs];
    final seenFavIds = <String>{for (final t in localFavs) t.id};

    final libs = _library.getLibraries();
    final playlists = <Map<String, dynamic>>[];
    _playlistTracksCache.clear();

    for (final lib in libs) {
      final tracks = _library.getLibraryTracks(lib.id);
      final plId = 'local:${lib.id}';
      _playlistTracksCache[plId] = tracks;
      playlists.add({
        'id': plId,
        'name': lib.name,
        'tracks': _encodeTracks(tracks),
      });
    }

    if (_addons.supportsLibrary) {
      try {
        final cloudLibs = await _addons.getLibraries();
        for (final lib in cloudLibs) {
          final rawTracks = await _addons.getLibraryTracks(lib.id);
          final tracks = [
            for (final t in rawTracks)
              Track(
                id: t.id,
                title: t.title,
                artist: t.artist,
                albumTitle: t.albumTitle,
                albumCover: t.albumCover,
                duration: t.duration,
                addonId: t.addonId ?? _addons.activeAddonId,
                addonTrackId: t.addonTrackId ?? t.id,
                streamURL: t.streamURL,
                isrc: t.isrc,
                isPodcast: t.isPodcast,
              ),
          ];
          if (_addons.isSystemLibrary(lib.name)) {
            for (final t in tracks) {
              if (seenFavIds.add(t.id)) {
                mergedFavs.add(t);
              }
            }
          }
          final plId = 'cloud:${lib.id}';
          _playlistTracksCache[plId] = tracks;
          playlists.add({
            'id': plId,
            'name': '${lib.name} (Cloud)',
            'tracks': _encodeTracks(tracks),
          });
        }
      } catch (e) {
        print('[AndroidAuto] Cloud library sync error: $e');
      }
    }

    _mergedFavourites = mergedFavs;
    final downloads = _settings.getDownloadedTracksList();
    _lastDownloadedCount = downloads.length;

    try {
      await _channel.invokeMethod<bool>('syncLibrary', {
        'favourites': jsonEncode(_encodeTracks(mergedFavs)),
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
    final posDue =
        _lastPosSync == null || now.difference(_lastPosSync!).inSeconds >= 2;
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
      final favs = _mergedFavourites.isNotEmpty
          ? _mergedFavourites
          : _library.getFavourites();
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
      final tracks = _playlistTracksCache[libId] ??
          _library.getLibraryTracks(libId.replaceFirst('local:', ''));
      if (idx != null && idx >= 0 && idx < tracks.length) {
        await _player.playAll(tracks, startIndex: idx);
      }
    }
  }

  Future<void> _playFromSearch(String query) async {
    final q = query.toLowerCase();
    final pool = <Track>[
      ...(_mergedFavourites.isNotEmpty
          ? _mergedFavourites
          : _library.getFavourites()),
      ..._settings.getDownloadedTracksList(),
      for (final tracks in _playlistTracksCache.values) ...tracks,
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
