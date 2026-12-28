import 'package:flutter/foundation.dart';
import 'mpv_kit_bridge.dart' show Player, PcmFrame, FftFrame;

import 'diagnostic_log_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import '../models/addon_models.dart';
import '../utils/platform_helper.dart';
import 'addon_service.dart';
import 'audio_handler.dart';
import 'history_service.dart';
import 'last_fm_service.dart';
import 'listenbrainz_service.dart';
import 'local_folder_service.dart';
import 'settings_service.dart';
import 'share_service.dart';

import 'discord_rpc_service.dart';

export 'audio_handler.dart' show LoopMode;

class AudioPlayerService with ChangeNotifier {
  final AppAudioHandler _handler;
  final AddonService _addonService;

  // Local state mirrored from Handler
  Track? _currentTrack;
  bool _isPlaying = false;
  bool _hasPlaybackStarted = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  Duration _bufferedPosition = Duration.zero; // Added

  /// True from the moment the track changes until the player reports the new
  /// track as ready. The new track's length is known immediately (from its
  /// metadata), but the player's position still belongs to the old track, so it
  /// is ignored until then. Otherwise the progress bar jumps (2:00 of the old
  /// song shows as 67% of a 3:00 song) and then falls back to zero.
  bool _loadingNewTrack = false;
  double _volume = (PlatformHelper.isAndroid || PlatformHelper.isIOS) ? 1.0 : 0.8;
  bool _isBuffering = false;

  List<Track> _queue = [];
  List<int> _queueIds = [];
  int _currentIndex = -1;

  // Autoplay / radio: where the autoplay section of the queue starts, the song
  // it follows, and whether the user started a radio from a song.
  int? _autoplayStartIndex;
  Track? _autoplaySeed;
  Track? _radioSeed;

  // Custom LoopMode mirroring AudioService RepeatMode
  LoopMode _loopMode = LoopMode.off;
  bool _shuffleEnabled = false;

  String? _qualityLabel;
  String? _qualityDetail;
  StreamQualityTier? _qualityTier;
  String? _providerAddonId;

  String? activeAudioSourceFor(String trackId) =>
      _currentTrack?.id == trackId ? _handler.activeAudioSource : null;

  String? get qualityLabel {
    if (qualityTier == StreamQualityTier.hiRes) return 'Hi-Res';
    if (_qualityLabel != null) return _qualityLabel;
    final aq = _currentTrack?.audioQuality;
    if (aq == null) return null;
    if (aq.maximumBitDepth == 16) return 'Lossless';
    return null;
  }

  String? get qualityDetail => _qualityDetail ?? _currentTrack?.audioQuality?.displayText;
  StreamQualityTier? get qualityTier {
    if (_qualityTier == StreamQualityTier.atmos) return StreamQualityTier.atmos;
    final aq = _currentTrack?.audioQuality;
    if (_qualityTier == StreamQualityTier.hiRes ||
        (aq != null &&
            (aq.isHiRes ||
                (aq.maximumBitDepth != null && aq.maximumBitDepth! > 16) ||
                (aq.maximumSamplingRate != null && aq.maximumSamplingRate! > 44.1)))) {
      return StreamQualityTier.hiRes;
    }
    if (_qualityTier != null) return _qualityTier;
    if (aq == null) return null;
    if (aq.maximumBitDepth == 16) return StreamQualityTier.lossless;
    return StreamQualityTier.standard;
  }

  String? get providerAddonName {
    final id = currentProviderAddonId;
    if (id == null || id.isEmpty) return null;
    final match =
        _addonService.installedAddons.where((a) => a.id == id).firstOrNull;
    if (match != null) return _addonService.displayNameFor(match);
    return id;
  }

  String? get currentProviderAddonId =>
      _providerAddonId ??
      _handler.resolvedProviderAddonId ??
      _currentTrack?.addonId;

  String? get currentResolvedAddonTrackId =>
      _handler.currentStreamResult?.resolvedTrack?.id ??
      _currentTrack?.addonTrackId;

  // Lyrics
  List<LyricLine> _lyrics = [];
  int _currentLyricIndex = -1;
  bool _isFetchingLyrics = false;
  int _lyricsOffsetMs = 0;

  // Getters
  List<Track> get queue => _queue;
  List<int> get queueIds => _queueIds;
  List<Track> get internalQueue => _queue;

  /// Index in [queue] of the first track autoplay added, or null if none.
  int? get autoplayStartIndex => _autoplayStartIndex;

  /// The song autoplay is following (the last one the user chose).
  Track? get autoplaySeed => _autoplaySeed;

  /// The song a radio was started from, or null when no radio is active (the
  /// handler ends a radio by itself, e.g. when the recommendation source is
  /// switched off).
  Track? get radioSeed => _handler.isRadioActive ? _radioSeed : null;
  Track? get currentTrack => _currentTrack;
  String? get currentSourcePath => _handler.currentSourcePath;
  Player? get activePlayer => _handler.activePlayer;
  Stream<PcmFrame> get pcmStream => _handler.pcmStream;
  Stream<FftFrame> get fftStream => _handler.fftStream;
  bool get isPlaying => _isPlaying;
  Duration get duration => _duration;
  Duration get position => _position;
  Duration get bufferedPosition => _bufferedPosition; // Added
  bool get isBuffering => _isBuffering;
  // Note: AudioHandler doesn't expose volume in state usually,
  // but we can manage it somewhat or just assume system volume + local override?
  // We'll trust the stored _volume and re-apply if needed, but JustAudio handles it.
  double get volume => _volume;
  int get currentIndex => _currentIndex;
  bool get shuffleEnabled => _shuffleEnabled;
  LoopMode get loopMode => _loopMode;
  List<LyricLine> get lyrics => _lyrics;
  int get currentLyricIndex => _currentLyricIndex;
  bool get isFetchingLyrics => _isFetchingLyrics;
  int get lyricsOffsetMs => _lyricsOffsetMs;
  bool get hasWordSyncLyrics => _lyrics.any((l) => l.hasWordSync);
  Duration get effectiveLyricPosition =>
      _position + Duration(milliseconds: _lyricsOffsetMs);

  /// Fires on throttled position updates so seekbars and active word-synced
  /// lyrics can update without rebuilding the rest of the player UI.
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);


  int get sliderValue {
    if (_duration.inMilliseconds > 0) {
      final val = (_position.inMilliseconds * 1000 ~/ _duration.inMilliseconds);
      return val > 1000 ? 1000 : (val < 0 ? 0 : val);
    }
    return 0;
  }

  // Added buffered value for UI
  int get bufferedSliderValue {
    if (_duration.inMilliseconds > 0) {
      final val =
          (_bufferedPosition.inMilliseconds * 1000 ~/ _duration.inMilliseconds);
      return val > 1000 ? 1000 : (val < 0 ? 0 : val);
    }
    return 0;
  }

  final HistoryService _historyService;
  final LastFmService _lastFmService;
  final ListenBrainzService? _listenBrainzService;
  final DiscordRpcService _discordRpcService; // Discord
  final SettingsService? _settingsService;
  bool _hasScrobbled = false;
  String _lastDiscordPrefsKey = '';

  AudioPlayerService({
    required AppAudioHandler handler,
    required AddonService addonService,
    required HistoryService historyService,
    required LastFmService lastFmService,
    ListenBrainzService? listenBrainzService,
    required DiscordRpcService discordRpcService,
    SettingsService? settingsService,
  })  : _handler = handler,
        _addonService = addonService,
        _historyService = historyService,
        _lastFmService = lastFmService,
        _listenBrainzService = listenBrainzService,
        _discordRpcService = discordRpcService,
        _settingsService = settingsService {
    _volume = _handler.volume;
    _lastDiscordPrefsKey = _discordPrefsSignature();
    _settingsService?.addListener(_onSettingsChanged);
    _init();
  }

  String _discordPrefsSignature() {
    final s = _settingsService;
    if (s == null) return '';
    return '${s.discordRpcEnabled}|${s.discordShowAddonName}|${s.discordTimerMode}|'
        '${s.discordShowAlbum}|${s.discordShowCoverArt}|${s.discordShowPauseState}|'
        '${s.discordClearOnPause}|${s.discordShowButtons}';
  }

  void _onSettingsChanged() {
    final sig = _discordPrefsSignature();
    if (sig != _lastDiscordPrefsKey) {
      _lastDiscordPrefsKey = sig;
      _updateDiscordPresence(debounced: false);
    }
  }

  void _init() {
    // Init Audio Effects with the underlying player
    _lastFmService.init(); // Last.fm init

    // Pass the player from handlers to effects service
    // We access AudioEffectsService via context usually, but here strict injection is better.
    // However, AudioPlayerService doesn't have AudioEffectsService injected in constructor.
    // We should probably rely on main.dart to call init(), OR add it to constructor.
    // Let's assume we need to update constructor.
    // For now, let's keep it simple: Main.dart calls audioEffectsService.init(audioHandler.player)

    // Initialize Discord RPC if enabled

    // Listen to Playback State
    _handler.playbackStream.listen((state) {
      if (!state.loading) {
        _loadingNewTrack = false;
      }
      _position = _loadingNewTrack ? Duration.zero : state.position;
      positionNotifier.value = _position;
      if (state.duration > Duration.zero) {
        _duration = state.duration;
      }
      _bufferedPosition =
          _loadingNewTrack ? Duration.zero : state.bufferedPosition;
      _isBuffering = state.buffering || state.loading;
      _updateCurrentLyric();

      _loopMode = state.loopMode;
      _shuffleEnabled = state.shuffleEnabled;

      if (state.queueIndex != null) {
        _currentIndex = state.queueIndex!;
      }

      final streamRes = _handler.currentStreamResult;
      _qualityLabel = streamRes?.qualityLabel;
      _qualityDetail = streamRes?.qualityDetail;
      _qualityTier = streamRes?.qualityTier;
      _providerAddonId = streamRes?.providerAddonId;

      if (_isPlaying != state.playing) {
        _isPlaying = state.playing;
        if (_isPlaying) _hasPlaybackStarted = true;
        _updateDiscordPresence(debounced: true);
      }

      notifyListeners();
    });

    // Listen to Current Track
    _handler.currentTrackStream.listen((event) {
      final track = event.track;
      if (track != null) {
        final previousTrack = _currentTrack;
        final previousId = previousTrack?.id;
        _currentTrack = track;
        _duration = event.duration;
        if (_currentTrack?.id != previousId) {
          DiagnosticLogService.logInfo(
            'Track changed: ${track.title} - ${track.artist} (id=${track.id}, addon=${track.addonId})',
          );
          _loadingNewTrack = true;
          _position = Duration.zero;
          positionNotifier.value = Duration.zero;
          _bufferedPosition = Duration.zero;
          _providerAddonId = null;

          _fetchLyrics(track);
          _historyService.addPlayed(track);

          _hasScrobbled = false;
          _lastFmService.updateNowPlaying(track);
          _listenBrainzService?.updateNowPlaying(track);
          _updateDiscordPresence(debounced: true);
          if (_sleepAfterCurrentTrack && previousId != null) {
            _sleepAfterCurrentTrack = false;
            unawaited(pause());
          }
        } else if (previousTrack?.albumCover != track.albumCover &&
            track.albumCover != null &&
            track.albumCover!.trim().isNotEmpty) {
          _historyService.addPlayed(track);
          _updateDiscordPresence(debounced: true);
        }
      } else {
        _currentTrack = null;
        _loadingNewTrack = false;
        _duration = Duration.zero;
        _position = Duration.zero;
        positionNotifier.value = Duration.zero;
        _bufferedPosition = Duration.zero;
      }
      notifyListeners();
    });

    // Listen to Queue
    _handler.queueStream.listen((snapshot) {
      _autoplayStartIndex = snapshot.autoplayStart;
      _queueIds = List<int>.from(snapshot.ids);
      _queue = List<Track>.from(snapshot.tracks);
      notifyListeners();
    });

    // Throttle position updates to 200ms (or 100ms for word-synced lyrics)
    // via [positionNotifier] so widgets watching AudioPlayerService don't
    // rebuild on every position tick unless the active lyric line changes.
    var lastNotify = DateTime.now();
    _handler.positionStream.listen((pos) {
      _position = _loadingNewTrack ? Duration.zero : pos;
      final lyricChanged = _updateCurrentLyric();

      if (!_hasScrobbled && _currentTrack != null && _duration.inSeconds > 30) {
        final thresholdSeconds = (_duration.inSeconds / 2).clamp(0, 240).toDouble();
        if (pos.inSeconds >= thresholdSeconds) {
          _hasScrobbled = true;
          final now = DateTime.now();
          _lastFmService.scrobble(_currentTrack!, timestamp: now);
          _listenBrainzService?.scrobble(_currentTrack!, timestamp: now);
        }
      }

      if (lyricChanged) {
        notifyListeners();
      }

      final notifyIntervalMs = hasWordSyncLyrics ? 100 : 200;
      if (DateTime.now().difference(lastNotify).inMilliseconds >=
          notifyIntervalMs) {
        lastNotify = DateTime.now();
        positionNotifier.value = _position;
        if (!kIsWeb && PlatformHelper.isWindows) {
          _maybeSaveGpuRecoverySnapshot();
        }
      }
    });

    // Optimization: Listen to shuffle/repeat changes directly or via streams.

    // Update Discord on track changes, state changes, or seeks.
  }

  // Logic refactored into stream listeners for performance.

  void _stopTicker() {
    // Ticker removed
  }

  // Controls

  Future<void> playTrack(Track track) async {
    _radioSeed = null;
    _autoplaySeed = track;
    await _handler.setRequestQueue([track]);
  }

  int _radioRequest = 0;

  /// Plays [seed] and keeps adding similar songs after it (a "song radio").
  /// Returns how many songs are queued after it; 0 means none were found.
  Future<int> startRadio(Track seed) async {
    final request = ++_radioRequest;
    _radioSeed = seed;
    _autoplaySeed = seed;
    notifyListeners();
    final queued = await _handler.startRadio(seed);
    if (request != _radioRequest) return queued; // a newer radio owns the seed
    if (queued == 0) {
      // Nothing found: don't leave the radio showing as active.
      _radioSeed = null;
      _handler.stopRadio();
      notifyListeners();
    }
    return queued;
  }

  /// Turns the radio off. What is already in the queue stays.
  void stopRadio() {
    _radioSeed = null;
    _handler.stopRadio();
    notifyListeners();
  }

  Future<void> playFromQueue(int index) async {
    // We can invoke custom action or skip
    await _handler.skipToQueueItem(index);
  }

  Future<void> playAll(List<Track> tracks, {int startIndex = 0}) async {
    _radioSeed = null;
    if (startIndex >= 0 && startIndex < tracks.length) {
      _autoplaySeed = tracks[startIndex];
    }
    await _handler.setRequestQueue(tracks, pendingIndex: startIndex);
  }

  /// Plays [tracks] in a random order and leaves shuffle switched on.
  Future<void> playAllShuffled(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    final order = List.of(tracks)..shuffle();
    await playAll(order);
    if (!_shuffleEnabled) await toggleShuffle();
  }

  Future<void> addToQueue(Track track) async {
    // On an empty queue this starts a new one.
    if (_queue.isEmpty) {
      _radioSeed = null;
      _autoplaySeed = track;
    }
    await _handler.addTrackToQueue(track);
  }

  /// "Clear queue": the song that is playing stays and keeps playing; every
  /// other track is removed.
  void clearQueueKeepCurrent() => _handler.clearQueueKeepCurrent();

  // ... (Other queue methods similarly simplified or proxied)

  /// Stops playback and empties the queue (used when the mini player is
  /// dismissed).
  void clearQueue() {
    _radioSeed = null;
    _autoplaySeed = null;
    _handler.stop();
    _handler.setRequestQueue([]);
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await _handler.pause();
    } else {
      await _handler.play();
    }
  }

  Future<void> pause() => _handler.pause();
  Future<void> resume() => _handler.play();
  Future<void> stop() => _handler.stop();

  Future<void> seekToSlider(int value) async {
    if (_duration.inMilliseconds > 0) {
      final position = Duration(
          milliseconds: (value / 1000 * _duration.inMilliseconds).round());
      await _handler.seek(position);
      _updateDiscordPresence();
    }
  }

  Future<void> seekTo(Duration position) async {
    await _handler.seek(position);
    _updateDiscordPresence();
  }

  bool get isPodcastPlaying => _currentTrack?.isPodcast ?? false;

  Future<void> skipForward(Duration delta) async {
    var target = _position + delta;
    if (_duration > Duration.zero && target > _duration) {
      target = _duration;
    }
    await seekTo(target);
  }

  Future<void> skipBackward(Duration delta) async {
    var target = _position - delta;
    if (target < Duration.zero) {
      target = Duration.zero;
    }
    await seekTo(target);
  }

  Future<void> nextTrack() => _handler.skipToNext();
  Future<void> previousTrack() => _handler.skipToPrevious();

  Future<void> toggleShuffle() async {
    await _handler.setShuffleEnabled(!_shuffleEnabled);
  }

  Future<void> setVolume(double volume) async {
    _volume = volume;
    await _handler.setVolume(volume);
    notifyListeners();
  }

  Future<void> playSingleTrack(Track track) async {
    await playTrack(track);
  }

  Future<void> playNext(Track track) async {
    // On an empty queue this starts a new one.
    if (_queue.isEmpty) {
      _radioSeed = null;
      _autoplaySeed = track;
    }
    await _handler.insertNext(track);
  }

  Future<void> removeFromQueue(int index) async {
    await _handler.removeFromQueue(index);
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    await _handler.reorderQueue(oldIndex, newIndex);
  }

  // Previous methods...
  Future<void> toggleLoop() async {
    var newMode = LoopMode.off;
    switch (_loopMode) {
      case LoopMode.off:
        newMode = LoopMode.all;
        break; // Toggle sequence: Off -> All -> One
      case LoopMode.all:
        newMode = LoopMode.one;
        break;
      case LoopMode.one:
        newMode = LoopMode.off;
        break;
    }
    await _handler.setRepeatMode(newMode);
  }

  // Lyrics Logic (Kept here as it's UI/API specific, not core player)
  String? _preferredLyricsAddonId;
  String? get preferredLyricsAddonId => _preferredLyricsAddonId;

  Future<void> reloadLyricsWithProvider(String? addonId) async {
    _preferredLyricsAddonId = addonId;
    final track = _currentTrack;
    if (track == null) {
      notifyListeners();
      return;
    }
    await _fetchLyrics(track);
  }

  Future<void> _fetchLyrics(Track track) async {
    final expectedTrackId = track.id;
    _isFetchingLyrics = true;
    _lyrics = [];
    _currentLyricIndex = -1;
    _lyricsOffsetMs = 0;
    notifyListeners();

    try {
      // Check embedded tags / sidecar .lrc for local files first.
      final localPath = _settingsService?.getLocalPath(track.id) ??
          (track.addonId == 'local_file' ? track.streamURL : null);
      if (localPath != null && localPath.isNotEmpty) {
        final embedded =
            await LocalFolderService.instance.readEmbeddedLyrics(localPath);
        if (_currentTrack?.id != expectedTrackId) return;
        if (embedded != null && embedded.trim().isNotEmpty) {
          final parsed = _parseLrc(embedded);
          if (parsed.isNotEmpty) {
            _lyrics = parsed;
          } else {
            _lyrics = embedded
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .map((l) => LyricLine(timestamp: Duration.zero, text: l))
                .toList(growable: false);
          }
          _isFetchingLyrics = false;
          notifyListeners();
          return;
        }
      }

      final overrideId = _preferredLyricsAddonId;
      final lrcText = await _addonService.getLyrics(
        track.artist,
        track.title,
        album: track.albumTitle,
        duration: track.duration,
        addonId: overrideId ?? track.addonId,
        trackId: track.addonTrackId ?? track.id,
        allowFallback: overrideId == null,
      );
      if (_currentTrack?.id != expectedTrackId) return;

      if (lrcText != null) {
        _lyrics = _parseLrc(lrcText);
      } else {
        _lyrics = [
          LyricLine(timestamp: Duration.zero, text: 'Lyrics not available.')
        ];
      }
    } catch (e) {
      if (_currentTrack?.id != expectedTrackId) return;
      print('[Player] Lyrics fetch error: $e');
      _lyrics = [
        LyricLine(timestamp: Duration.zero, text: 'Failed to load lyrics.')
      ];
    }

    if (_currentTrack?.id != expectedTrackId) return;
    _isFetchingLyrics = false;
    notifyListeners();
  }

  List<LyricLine> _parseLrc(String lrcText) {
    final List<LyricLine> result = [];
    final pattern = RegExp(r'\[(\d+):(\d+\.?\d*)\](.*)');
    final wordPattern = RegExp(r'<(\d+):(\d+\.?\d*)>([^<]*)');

    for (final line in lrcText.split('\n')) {
      final match = pattern.firstMatch(line);
      if (match != null) {
        final minutes = int.parse(match.group(1)!);
        final seconds = double.parse(match.group(2)!);
        final rawBody = match.group(3) ?? '';

        final timestamp = Duration(
          minutes: minutes,
          milliseconds: (seconds * 1000).round(),
        );

        final wordMatches = wordPattern.allMatches(rawBody).toList();
        if (wordMatches.isNotEmpty) {
          final parsedWords = <_ParsedWord>[];
          final textBuf = StringBuffer();
          for (final wm in wordMatches) {
            final wMin = int.parse(wm.group(1)!);
            final wSec = double.parse(wm.group(2)!);
            final wText = wm.group(3) ?? '';
            if (wText.isEmpty) continue;
            final wStart = Duration(
              minutes: wMin,
              milliseconds: (wSec * 1000).round(),
            );
            parsedWords.add(_ParsedWord(start: wStart, text: wText));
            textBuf.write(wText);
          }

          final words = <LyricWord>[];
          for (int i = 0; i < parsedWords.length; i++) {
            final start = parsedWords[i].start;
            final nextStart =
                (i + 1 < parsedWords.length) ? parsedWords[i + 1].start : null;
            Duration? end = nextStart;
            if (end != null && end - start > const Duration(milliseconds: 900)) {
              end = start + const Duration(milliseconds: 900);
            }
            words.add(LyricWord(
              start: start,
              end: end,
              text: parsedWords[i].text,
            ));
          }

          result.add(LyricLine(
            timestamp: timestamp,
            text: textBuf.toString().trim(),
            words: words,
          ));
        } else {
          result.add(LyricLine(timestamp: timestamp, text: rawBody.trim()));
        }
      }
    }
    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    // Fill endTimestamp on each line using the next line's start so the last
    // word of a line can smoothly sweep until the next line starts.
    for (int i = 0; i < result.length; i++) {
      final line = result[i];
      final nextTs =
          (i + 1 < result.length) ? result[i + 1].timestamp : null;
      if (nextTs != null && line.words.isNotEmpty) {
        final updatedWords = List<LyricWord>.from(line.words);
        final last = updatedWords.last;
        if (last.end == null) {
          final maxLastEnd = last.start + const Duration(milliseconds: 600);
          final clampedEnd = nextTs < maxLastEnd ? nextTs : maxLastEnd;
          updatedWords[updatedWords.length - 1] = LyricWord(
            start: last.start,
            end: clampedEnd,
            text: last.text,
          );
        }
        result[i] = LyricLine(
          timestamp: line.timestamp,
          endTimestamp: nextTs,
          text: line.text,
          words: updatedWords,
        );
      }
    }

    if (result.isEmpty && lrcText.trim().isNotEmpty) {
      for (final line in lrcText.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isNotEmpty) {
          result.add(LyricLine(timestamp: Duration.zero, text: trimmed));
        }
      }
    }
    return result;
  }

  void adjustLyricsOffset(int deltaMs) {
    _lyricsOffsetMs = (_lyricsOffsetMs + deltaMs).clamp(-15000, 15000);
    _updateCurrentLyric();
    notifyListeners();
  }

  void resetLyricsOffset() {
    if (_lyricsOffsetMs == 0) return;
    _lyricsOffsetMs = 0;
    _updateCurrentLyric();
    notifyListeners();
  }

  bool _updateCurrentLyric() {
    if (_lyrics.isEmpty) return false;
    if (_lyrics.every((l) => l.timestamp == Duration.zero)) return false;
    final effectivePos = _position + Duration(milliseconds: _lyricsOffsetMs);
    int newIndex = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (effectivePos >= _lyrics[i].timestamp) {
        newIndex = i;
      } else {
        break;
      }
    }
    if (newIndex != _currentLyricIndex) {
      _currentLyricIndex = newIndex;
      return true;
    }
    return false;
  }

  Future<void> seekToLyric(int index) async {
    if (index >= 0 && index < _lyrics.length) {
      await seekTo(_lyrics[index].timestamp);
    }
  }

  Timer? _discordDebounceTimer;
  Timer? _sleepTimer;
  Duration? _sleepTimerRemaining;
  bool _sleepAfterCurrentTrack = false;
  double? _preSleepFadeVolume;

  Duration? get sleepTimerRemaining => _sleepTimerRemaining;
  bool get sleepAfterCurrentTrack => _sleepAfterCurrentTrack;
  bool get isSleepTimerActive =>
      _sleepTimerRemaining != null || _sleepAfterCurrentTrack;

  void startSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _sleepAfterCurrentTrack = false;
    if (_preSleepFadeVolume != null) {
      unawaited(_handler.setVolume(_preSleepFadeVolume!));
      _preSleepFadeVolume = null;
    }
    if (duration <= Duration.zero) {
      _sleepTimerRemaining = null;
      notifyListeners();
      return;
    }
    _sleepTimerRemaining = duration;
    notifyListeners();
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final rem = _sleepTimerRemaining;
      if (rem == null) {
        timer.cancel();
        return;
      }
      final next = rem - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        timer.cancel();
        _sleepTimer = null;
        _sleepTimerRemaining = null;
        final restoreVol = _preSleepFadeVolume ?? _volume;
        _preSleepFadeVolume = null;
        await pause();
        await _handler.setVolume(restoreVol);
        notifyListeners();
        return;
      }
      _sleepTimerRemaining = next;
      if (next.inSeconds <= 10) {
        _preSleepFadeVolume ??= _volume;
        final faded = _preSleepFadeVolume! * (next.inSeconds / 10.0);
        unawaited(_handler.setVolume(faded.clamp(0.0, 1.0), persist: false));
      }
      notifyListeners();
    });
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerRemaining = null;
    if (_preSleepFadeVolume != null) {
      unawaited(_handler.setVolume(_preSleepFadeVolume!));
      _preSleepFadeVolume = null;
    }
    _sleepAfterCurrentTrack = enabled;
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerRemaining = null;
    _sleepAfterCurrentTrack = false;
    if (_preSleepFadeVolume != null) {
      unawaited(_handler.setVolume(_preSleepFadeVolume!));
      _preSleepFadeVolume = null;
    }
    notifyListeners();
  }

  void _updateDiscordPresence({bool debounced = false}) {
    if (debounced) {
      _discordDebounceTimer?.cancel();
      _discordDebounceTimer = Timer(const Duration(milliseconds: 500), () {
        _performDiscordUpdate();
      });
    } else {
      _performDiscordUpdate();
    }
  }

  void _performDiscordUpdate() {
    final s = _settingsService;
    if (s != null && !s.discordRpcEnabled) {
      _discordRpcService.clearPresence();
      return;
    }
    if (_currentTrack == null || !_hasPlaybackStarted) {
      _discordRpcService.clearPresence();
      return;
    }
    try {
      final t = _currentTrack!;
      final qDetail = qualityDetail?.trim() ?? '';
      final qLabel = qualityLabel?.trim() ?? '';
      final rpcQuality = qDetail.isNotEmpty && qLabel.isNotEmpty && qDetail != qLabel
          ? '$qDetail · $qLabel'
          : (qDetail.isNotEmpty ? qDetail : (qLabel.isNotEmpty ? qLabel : null));

      final addonId =
          _providerAddonId ?? t.addonId ?? _addonService.activeAddonId ?? 'com.beatboss.ytmusic';
      final addonName = providerAddonName ?? 'BeatBoss';
      var listenUrl = ShareService.buildShareUrl(
        SharePayload(
          type: ShareEntityType.track,
          id: t.id.toString(),
          addonId: addonId,
          addonName: addonName,
          title: t.title,
          artist: t.artist,
          album: t.albumTitle,
          artworkUrl: t.albumCover,
          durationSeconds: t.duration,
        ),
      );
      if (listenUrl.length > 512) {
        listenUrl = ShareService.buildShareUrl(
          SharePayload(
            type: ShareEntityType.track,
            id: t.id.toString(),
            addonId: addonId,
            addonName: addonName,
            title: t.title,
            artist: t.artist,
            album: t.albumTitle,
            durationSeconds: t.duration,
          ),
        );
      }

      final options = s == null
          ? DiscordRpcOptions(
              qualityText: rpcQuality,
              listenUrl: listenUrl,
            )
          : DiscordRpcOptions(
              enabled: s.discordRpcEnabled,
              showAddonName: s.discordShowAddonName,
              addonName: providerAddonName,
              timerMode: s.discordTimerMode,
              showAlbum: s.discordShowAlbum,
              showCoverArt: s.discordShowCoverArt,
              showPauseState: s.discordShowPauseState,
              clearOnPause: s.discordClearOnPause,
              showButtons: s.discordShowButtons,
              qualityText: rpcQuality,
              listenUrl: listenUrl,
            );
      final metaDurSec = t.duration ?? 0;
      final rpcDuration = (_loadingNewTrack && metaDurSec > 0)
          ? Duration(seconds: metaDurSec)
          : (_duration > Duration.zero
              ? _duration
              : (metaDurSec > 0 ? Duration(seconds: metaDurSec) : null));
      final rpcPosition = _loadingNewTrack ? Duration.zero : _position;

      _discordRpcService.updatePresence(
        track: t,
        isPlaying: _isPlaying,
        position: rpcPosition,
        duration: rpcDuration,
        options: options,
      );
    } catch (e) {
      print('[DiscordRPC] Update error: $e');
    }
  }

  static String get _gpuRecoveryStatePath =>
      '${Directory.systemTemp.path}${Platform.pathSeparator}beatboss_gpu_recovery_state.json';
  DateTime _lastGpuSnapshotAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _savingGpuSnapshot = false;

  void _maybeSaveGpuRecoverySnapshot() {
    if (kIsWeb || !PlatformHelper.isWindows) return;
    if (_savingGpuSnapshot || _queue.isEmpty || _currentIndex < 0) return;
    final now = DateTime.now();
    if (now.difference(_lastGpuSnapshotAt).inSeconds < 4) return;
    _lastGpuSnapshotAt = now;
    _savingGpuSnapshot = true;

    final payload = jsonEncode({
      'queue': _queue.take(50).map((t) => t.toJson()).toList(),
      'index': _currentIndex.clamp(0, _queue.length - 1),
      'positionMs': _position.inMilliseconds,
      'isPlaying': _isPlaying,
    });
    File(_gpuRecoveryStatePath)
        .writeAsString(payload)
        .catchError((_) => File(_gpuRecoveryStatePath))
        .whenComplete(() {
      _savingGpuSnapshot = false;
    });
  }

  /// Checks for a `gpu_recovery.marker` written by `windows_gpu_recovery`
  /// before engine recreation and restores the last playback queue/position.
  Future<bool> restoreWindowsGpuRecoveryState() async {
    if (kIsWeb || !PlatformHelper.isWindows) return false;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final marker = File('$exeDir/gpu_recovery.marker');
      if (!marker.existsSync()) return false;
      marker.deleteSync();

      final stateFile = File(_gpuRecoveryStatePath);
      if (!stateFile.existsSync()) return false;
      final raw = await stateFile.readAsString();
      if (raw.isEmpty) return false;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rawQueue = map['queue'] as List<dynamic>? ?? const [];
      final tracks = rawQueue
          .whereType<Map<String, dynamic>>()
          .map(Track.fromJson)
          .toList();
      if (tracks.isEmpty) return false;

      final idx = (map['index'] as num?)?.toInt() ?? 0;
      final posMs = (map['positionMs'] as num?)?.toInt() ?? 0;
      final wasPlaying = map['isPlaying'] as bool? ?? true;

      await playAll(tracks, startIndex: idx.clamp(0, tracks.length - 1));
      if (posMs > 1000) {
        await seekTo(Duration(milliseconds: posMs));
      }
      if (!wasPlaying) {
        await _handler.pause();
      }
      return true;
    } catch (e) {
      print('[GpuRecovery] Restore error: $e');
      return false;
    }
  }

  @override
  void dispose() {
    _settingsService?.removeListener(_onSettingsChanged);
    _discordDebounceTimer?.cancel();
    _sleepTimer?.cancel();
    _stopTicker();
    positionNotifier.dispose();
    _discordRpcService.dispose();
    super.dispose();
  }
}

class _ParsedWord {
  final Duration start;
  final String text;

  const _ParsedWord({required this.start, required this.text});
}
