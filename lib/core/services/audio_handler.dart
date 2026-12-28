import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import '../utils/platform_helper.dart';
import 'package:http/http.dart' as http;
import 'mpv_kit_bridge.dart' hide Track;

import '../models/addon_models.dart';
import '../models/models.dart';
import '../recommendations/track_matching.dart';
import '../utils/device_spec.dart';
import '../utils/hive/hive_provider.dart';
import 'addon_service.dart';
import 'android_home_widget_service.dart';
import 'dash_native_parser.dart';
import 'dash_service_stub.dart'
    if (dart.library.js_interop) 'dash_service_web.dart';
import 'dash_stream_audio_source.dart';
import 'diagnostic_log_service.dart';
import 'download_manager_service.dart';
import 'hrir_service.dart';
import 'queue_model.dart';
import 'settings_service.dart';
import 'stream_cache_service.dart';
import 'youtube_music_addon_handler.dart';

enum LoopMode { off, all, one }

class PlaybackSnapshot {
  final bool playing;
  final bool buffering;
  final bool loading;
  final Duration position;
  final Duration duration;
  final Duration bufferedPosition;
  final double speed;
  final int? queueIndex;
  final LoopMode loopMode;
  final bool shuffleEnabled;

  const PlaybackSnapshot({
    this.playing = false,
    this.buffering = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.speed = 1.0,
    this.queueIndex,
    this.loopMode = LoopMode.off,
    this.shuffleEnabled = false,
  });
}

class QueueSnapshot {
  final List<Track> tracks;
  final List<int> ids;
  final int? autoplayStart;

  const QueueSnapshot({
    required this.tracks,
    required this.ids,
    this.autoplayStart,
  });
}

class CurrentTrackEvent {
  final Track? track;
  final Duration duration;

  const CurrentTrackEvent({
    required this.track,
    this.duration = Duration.zero,
  });
}

/// Callback that fetches similar songs to extend the queue.
typedef AutoplaySupplier = Future<List<Track>> Function(
  List<Track> seeds,
  List<Track> queue,
);

/// Audio playback engine powered by `mpv_audio_kit` (`libmpv` + FFmpeg DSP +
/// built-in OS media session for SMTC, MPRIS, Android Media3 & iOS Now Playing).
class AppAudioHandler {
  Player? _playerInstance;
  Player? get activePlayer => _playerInstance;
  Player get _player {
    _playerInstance ??= _createPlayer();
    return _playerInstance!;
  }

  Player _createPlayer() {
    return Player(
      configuration: const PlayerConfiguration(
        autoPlay: false,
        logLevel: LogLevel.warn,
        resumePlayback: false,
        forceSeekable: true,
      ),
    );
  }

  final DownloadManagerService _downloadManager;
  final AddonService _addonService;
  final SettingsService _settingsService;
  final StreamCacheService _streamCache;

  final _playbackController = StreamController<PlaybackSnapshot>.broadcast();
  final _currentTrackController = StreamController<CurrentTrackEvent>.broadcast();
  final _queueController = StreamController<QueueSnapshot>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();

  StreamSubscription<PcmFrame>? _pcmSub;
  late final StreamController<PcmFrame> _pcmController =
      StreamController<PcmFrame>.broadcast(
    onListen: _attachPcmTap,
    onCancel: _detachPcmTap,
  );

  void _attachPcmTap() {
    _pcmSub?.cancel();
    _pcmSub = null;
    final p = _playerInstance;
    if (p == null) return;
    _pcmSub = p.stream.pcm.listen(
      (frame) {
        if (!_pcmController.isClosed) _pcmController.add(frame);
      },
      onError: (_) {},
    );
  }

  void _detachPcmTap() {
    _pcmSub?.cancel();
    _pcmSub = null;
  }

  StreamSubscription<FftFrame>? _fftSub;
  late final StreamController<FftFrame> _fftController =
      StreamController<FftFrame>.broadcast(
    onListen: _attachFftTap,
    onCancel: _detachFftTap,
  );

  void _attachFftTap() {
    _fftSub?.cancel();
    _fftSub = null;
    final p = _playerInstance;
    if (p == null) return;
    _fftSub = p.stream.fft.listen(
      (frame) {
        if (!_fftController.isClosed) _fftController.add(frame);
      },
      onError: (_) {},
    );
  }

  void _detachFftTap() {
    _fftSub?.cancel();
    _fftSub = null;
  }

  String? get activeAudioSource {
    final srUrl = _currentStreamResult?.url.trim();
    if (srUrl != null &&
        srUrl.isNotEmpty &&
        !srUrl.startsWith('<MPD') &&
        !srUrl.startsWith('<?xml')) {
      return srUrl;
    }
    return _currentSourcePath;
  }

  Stream<PlaybackSnapshot> get playbackStream => _playbackController.stream;
  Stream<CurrentTrackEvent> get currentTrackStream =>
      _currentTrackController.stream;
  Stream<QueueSnapshot> get queueStream => _queueController.stream;
  Stream<Duration> get positionStream => _positionController.stream;
  Stream<PcmFrame> get pcmStream => _pcmController.stream;
  Stream<FftFrame> get fftStream => _fftController.stream;

  final QueueModel _q = QueueModel();
  LoopMode _loopMode = LoopMode.off;

  bool _isSwitchingTrack = false;
  bool _isAdvancing = false;
  bool _isRecoveringFatalError = false;
  int _failureStreak = 0;

  // Crossfade & Gapless state (auto-disabled when bitPerfectMode is enabled)
  Player? _crossfadePlayer;
  Timer? _crossfadeTimer;
  bool _isCrossfading = false;
  bool _isPreparingCrossfade = false;
  double _userVolume = (PlatformHelper.isAndroid || PlatformHelper.isIOS) ? 1.0 : 0.8;
  double get volume => _userVolume;

  Player? _gaplessPlayer;
  String? _gaplessTrackId;
  AddonStreamResult? _gaplessStreamResult;
  String? _gaplessSourcePath;
  bool _isPreparingGapless = false;

  // Cache / prefetch state
  static const Duration _prefetchTtl = Duration(minutes: 20);
  final Map<String, ({AddonStreamResult result, DateTime fetchedAt})>
      _prefetchCache = {};
  bool _isPrefetching = false;
  ProxyCacheHandle? _activeHandle;
  ProxyCacheHandle? _prefetchedHandle;
  String? _prefetchedHandleTrackId;

  // DASH state
  bool _isDashActive = false;
  Timer? _positionTimer;
  DashStreamProxy? _dashProxy;

  // Autoplay / radio
  Duration? _pendingRestorePosition;
  String? _pendingRestoreTrackId;
  Duration _restoredDuration = Duration.zero;
  DateTime _lastSessionSaveAt = DateTime.fromMillisecondsSinceEpoch(0);
  Box? _sessionBox;
  static const String _sessionBoxName = 'beatboss_playback_session';

  Future<Box?> _ensureSessionBox() async {
    if (_sessionBox != null && _sessionBox!.isOpen) return _sessionBox;
    try {
      _sessionBox = await Hive.openBox(_sessionBoxName);
      return _sessionBox;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession({bool force = false}) async {
    final now = DateTime.now();
    if (!force && now.difference(_lastSessionSaveAt).inSeconds < 5) return;
    _lastSessionSaveAt = now;
    try {
      final box = await _ensureSessionBox();
      if (box == null) return;
      if (_q.isEmpty || _q.currentIndex < 0) {
        await box.delete('session');
        return;
      }
      final tracksToSave = _q.tracks.take(200).map((t) => t.toJson()).toList();
      final clampedIndex = _q.currentIndex.clamp(0, tracksToSave.length - 1);
      final pos = _pendingRestorePosition ??
          (_playerInstance?.state.playback.position ?? Duration.zero);
      final dur = _restoredDuration > Duration.zero
          ? _restoredDuration
          : (_playerInstance?.state.playback.duration ?? Duration.zero);
      await box.put('session', {
        'tracks': tracksToSave,
        'index': clampedIndex,
        'positionMs': pos.inMilliseconds,
        'durationMs': dur.inMilliseconds,
      });
    } catch (_) {}
  }

  Future<void> restoreSession() async {
    if (_q.isNotEmpty || _currentSourcePath != null) return;
    try {
      final box = await _ensureSessionBox();
      final raw = box?.get('session');
      if (raw is! Map) return;
      final rawTracks = raw['tracks'];
      if (rawTracks is! List || rawTracks.isEmpty) return;

      final tracks = <Track>[];
      for (final item in rawTracks) {
        if (item is Map) {
          tracks.add(Track.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      if (tracks.isEmpty) return;

      final idx = ((raw['index'] as num?)?.toInt() ?? 0)
          .clamp(0, tracks.length - 1);
      final posMs = ((raw['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000);
      final durMs = ((raw['durationMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000);

      _pendingRestorePosition = Duration(milliseconds: posMs);
      _restoredDuration = Duration(milliseconds: durMs);
      _q.replace(tracks, index: idx);
      _broadcastQueue();
      final current = _q.current;
      _pendingRestoreTrackId = current?.id;
      if (current != null) {
        _currentTrackController.add(
          CurrentTrackEvent(track: current, duration: _restoredDuration),
        );
      }
      _broadcastState();
      _positionController.add(_pendingRestorePosition!);
    } catch (_) {}
  }
  AutoplaySupplier? autoplaySupplier;
  bool _radioActive = false;
  List<Track> _userSeeds = [];
  int _batchCount = 0;
  int _queueGeneration = 0;
  Future<void>? _pendingAutoplay;
  DateTime? _autoplayRetryAfter;
  static const _autoplayBackoff = Duration(seconds: 60);
  static const _autoplayWait = Duration(seconds: 8);

  int _lastRequestId = 0;
  AddonStreamResult? _currentStreamResult;
  AddonStreamResult? get currentStreamResult => _currentStreamResult;

  String? _resolvedProviderAddonId;
  String? get resolvedProviderAddonId =>
      _resolvedProviderAddonId ?? _currentStreamResult?.providerAddonId;

  String? _currentSourcePath;
  String? get currentSourcePath => _currentSourcePath;

  static int? _losslessBitDepthFromFormat(String? fmt, String? codec) {
    if (fmt == null || codec == null) return null;
    final c = codec.toLowerCase();
    final isLossless = c == 'flac' ||
        c == 'alac' ||
        c.startsWith('pcm') ||
        c == 'wav' ||
        c == 'aiff' ||
        c == 'dsd';
    if (!isLossless) return null;
    switch (fmt.toLowerCase()) {
      case 's16':
      case 's16p':
        return 16;
      case 's24':
      case 's24p':
        return 24;
      case 's32':
      case 's32p':
        return 32;
      default:
        return null;
    }
  }

  AddonStreamResult _buildLocalStreamResult(Track track, String localPath) {
    final dot = localPath.lastIndexOf('.');
    final ext = (dot >= 0 && dot < localPath.length - 1)
        ? localPath.substring(dot + 1).toLowerCase()
        : null;
    final aq = track.audioQuality;
    final codec = (ext == 'm4a') ? 'aac' : ext;
    return AddonStreamResult(
      url: localPath,
      format: ext,
      codec: codec,
      container: ext,
      sampleRate: aq?.maximumSamplingRate != null
          ? (aq!.maximumSamplingRate! * 1000).round()
          : null,
      bitDepth: aq?.maximumBitDepth,
      providerAddonId: track.addonId,
    );
  }

  void _updateLocalQualityFromAudioParams(AudioParams params) {
    final source = _currentSourcePath;
    if (source == null || source.startsWith('http')) return;
    final cur = _currentStreamResult;
    if (cur != null && cur.url != source) return;

    final rawCodec = (params.codecName ?? params.codec)?.trim();
    final codec = (rawCodec != null && rawCodec.isNotEmpty)
        ? rawCodec.toLowerCase()
        : cur?.codec;
    final sampleRate = (params.sampleRate != null && params.sampleRate! > 0)
        ? params.sampleRate
        : cur?.sampleRate;
    final bitDepth =
        _losslessBitDepthFromFormat(params.format?.name, codec) ??
            cur?.bitDepth;

    if (codec == cur?.codec &&
        sampleRate == cur?.sampleRate &&
        bitDepth == cur?.bitDepth) {
      return;
    }

    _currentStreamResult = AddonStreamResult(
      url: source,
      format: cur?.format ?? codec,
      quality: cur?.quality,
      codec: codec,
      container: cur?.container,
      sampleRate: sampleRate,
      bitDepth: bitDepth,
      providerAddonId: cur?.providerAddonId ?? _q.current?.addonId,
    );
    _broadcastState();
  }

  final _homeWidget = AndroidHomeWidgetService();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  AppAudioHandler({
    required DownloadManagerService downloadManager,
    required AddonService addonService,
    required SettingsService settingsService,
    required StreamCacheService streamCache,
  })  : _downloadManager = downloadManager,
        _addonService = addonService,
        _settingsService = settingsService,
        _streamCache = streamCache {
    _userVolume = _settingsService.playerVolume;
    _settingsService.addListener(_onSettingsChanged);
    _homeWidget.setCommandHandler((cmd) {
      switch (cmd) {
        case 'play_pause':
          if (_playerInstance?.state.playback.playWhenReady ?? false) {
            pause();
          } else {
            play();
          }
          break;
        case 'next':
          if (_q.current?.isPodcast ?? false) {
            seekBy(Duration(seconds: _settingsService.podcastForwardSeconds));
          } else {
            skipToNext();
          }
          break;
        case 'previous':
          if (_q.current?.isPodcast ?? false) {
            seekBy(Duration(seconds: -_settingsService.podcastBackwardSeconds));
          } else {
            skipToPrevious();
          }
          break;
      }
    });
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final p = _player;
    await _configurePlayer(p);
    _setupPlayerListeners(p);
  }

  Future<void> _configurePlayer(Player p) async {
    try {
      await p.setVolume((_userVolume * 100.0).clamp(0.0, 100.0));
      await p.setDemuxer(
        const DemuxerSettings(
          maxBytes: 20 * 1024 * 1024,
          maxBackBytes: 4 * 1024 * 1024,
        ),
      );
      await p.setCache(const CacheSettings(mode: Cache.yes, onDisk: false));
      await p.setNetworkTimeout(const Duration(seconds: 10));
      await _applyAudioOptionsTo(p);
    } catch (e) {
      print('[AudioHandler] Failed to configure player: $e');
      DiagnosticLogService.logError('[AudioHandler] Failed to configure player: $e');
    }
  }

  bool _lastHrirActive = false;
  Set<Spdif>? _cachedPassthroughCodecs;

  bool _isSpatialAudioParams(AudioParams? params) {
    if (params == null) return false;
    if ((params.channelCount ?? 0) > 2) return true;
    final codec =
        '${params.codec ?? ''} ${params.codecName ?? ''}'.toLowerCase();
    return codec.contains('eac3') ||
        codec.contains('ec-3') ||
        codec.contains('ac3') ||
        codec.contains('ac-3') ||
        codec.contains('dts') ||
        codec.contains('truehd');
  }

  bool _isCurrentTrackSpatial() {
    final sr = _currentStreamResult;
    if (sr != null) {
      if (sr.qualityTier == StreamQualityTier.atmos) return true;
      final c = sr.codec?.toLowerCase() ?? '';
      if (c.contains('eac3') ||
          c.contains('ec-3') ||
          c.contains('ac3') ||
          c.contains('ac-3') ||
          c.contains('dts') ||
          c.contains('truehd')) {
        return true;
      }
    }
    return _isSpatialAudioParams(_playerInstance?.state.file.audioParams);
  }

  Future<void> _applyAudioOptionsTo(Player p) async {
    final bitPerfect = _settingsService.bitPerfectMode;
    final driver = _settingsService.audioDriver;

    try {
      await p.setAudioDriver(driver);
    } catch (e) {
      print('[AudioHandler] setAudioDriver($driver) failed: $e');
    }

    try {
      await p.setAudioExclusive(bitPerfect);
    } catch (e) {
      print('[AudioHandler] setAudioExclusive($bitPerfect) failed: $e');
    }

    // On Android TV / Fire TV / Google TV, enable HDMI passthrough for
    // hardware-supported surround codecs (AC3, E-AC3, DTS) unless DSP/HRIR
    // is actively processing the stream.
    if (!kIsWeb && DeviceSpec.isTv && PlatformHelper.isAndroid) {
      try {
        if (bitPerfect ||
            (!_settingsService.hrirEnabled &&
                !_settingsService.equalizerEnabled)) {
          _cachedPassthroughCodecs ??= await MpvAudioKit.passthroughCodecs();
          await p.setAudioSpdif(_cachedPassthroughCodecs!);
        } else {
          await p.setAudioSpdif(const {});
        }
      } catch (e) {
        print('[AudioHandler] setAudioSpdif failed: $e');
      }
    }

    if (bitPerfect) {
      // Bypass all DSP/EQ in bit-perfect mode and cancel any active crossfade.
      if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
      _lastHrirActive = false;
      try {
        await p.setAudioEffects(const []);
      } catch (e) {
        print('[AudioHandler] Failed to clear audio effects: $e');
      }
      return;
    }

    String? hrirFilter;
    final hrirPath = _settingsService.hrirPath;
    final isSpatial = _isCurrentTrackSpatial();
    final shouldApplyHrir = _settingsService.hrirEnabled &&
        hrirPath != null &&
        hrirPath.isNotEmpty &&
        (!_settingsService.hrirSpatialOnly || isSpatial);
    final autoLoudnormForSpatial = shouldApplyHrir &&
        isSpatial &&
        _settingsService.hrirSpatialAutoLoudnorm;
    double hrirMakeupGainDb = 0.0;
    if (shouldApplyHrir) {
      // Keep headphone convolution pre-gain at 0 dB so FFmpeg's headphone
      // filter never clips; apply user makeup gain after convolution before
      // alimiter (unless auto-loudnorm is handling loudness).
      hrirMakeupGainDb = autoLoudnormForSpatial
          ? 0.0
          : _settingsService.hrirGainDb +
              (isSpatial && !_settingsService.hrirSpatialAutoLoudnorm
                  ? _settingsService.hrirSpatialBoostDb
                  : 0.0);
      hrirFilter = HrirService.instance.buildLavfiHeadphoneFilter(
        path: hrirPath,
        channels: _settingsService.hrirChannels,
        sampleRate: _settingsService.hrirSampleRate,
        gainDb: hrirMakeupGainDb,
      );
    }
    _lastHrirActive = hrirFilter != null;

    final effects = <AudioEffect>[
      if (hrirFilter != null) ...[
        RawAudioEffect(hrirFilter),
        // Subtle high-shelf air (+2.5 dB @ 6.5 kHz) to counter HRTF muffling.
        const TrebleEffect(enabled: true, frequency: 6500.0, gain: 2.5),
        if (_settingsService.hrirWidth > 1.01)
          ExtrastereoEffect(enabled: true, m: _settingsService.hrirWidth),
        if (_settingsService.hrirCrossfeed > 0.01)
          CrossfeedEffect(
            enabled: true,
            strength: _settingsService.hrirCrossfeed,
          ),
        const AlimiterEffect(enabled: true, limit: 0.95),
      ],
      if (_settingsService.loudnessNormalization || autoLoudnormForSpatial)
        const LoudnormEffect(enabled: true, i: -14.0, lra: 11.0, tp: -1.5),
      if (_settingsService.equalizerEnabled) ...[
        for (int i = 0; i < SettingsService.equalizerFrequencies.length; i++)
          if (_settingsService.equalizerBands[i].abs() > 0.05)
            EqualizerEffect(
              enabled: true,
              frequency: SettingsService.equalizerFrequencies[i],
              gain: _settingsService.equalizerBands[i],
              width: 1.4,
              widthType: EqualizerWidthType.q,
            ),
      ],
    ];
    try {
      await p.setAudioEffects(effects);
    } catch (e) {
      print('[AudioHandler] setAudioEffects failed: $e');
    }
  }

  Future<void> applyAudioSettings() async {
    final p = _playerInstance;
    if (p == null) return;
    await _applyAudioOptionsTo(p);
  }

  void _onSettingsChanged() {
    if (!kIsWeb && _playerInstance != null) {
      unawaited(applyAudioSettings());
    }
    if (_settingsService.recSourceEnabled && _autoplayAllowed) {
      _maybeTopUp();
    }
  }

  void _setupPlayerListeners(Player p) {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    if (_pcmController.hasListener) {
      _attachPcmTap();
    }
    if (_fftController.hasListener) {
      _attachFftTap();
    }

    _subscriptions.add(p.stream.playWhenReady.listen((isPlaying) {
      _broadcastState();
      if (_q.currentIndex >= 0 && _q.currentIndex < _q.length) {
        _homeWidget.update(
          track: _q.tracks[_q.currentIndex],
          isPlaying: isPlaying,
        );
      }
    }));

    _subscriptions.add(p.stream.buffering.listen((_) {
      _broadcastState();
    }));

    var lastBroadcastBufferMs = -1000;
    _subscriptions.add(p.stream.buffer.listen((buf) {
      final ms = buf.inMilliseconds;
      if ((ms - lastBroadcastBufferMs).abs() >= 1000) {
        lastBroadcastBufferMs = ms;
        _broadcastState();
      }
    }));

    _subscriptions.add(p.stream.duration.listen((dur) {
      _broadcastState();
      if (_q.currentIndex >= 0 && _q.currentIndex < _q.length && dur > Duration.zero) {
        _activeHandle?.reportDuration(dur);
        final track = _q.tracks[_q.currentIndex];
        _homeWidget.update(
          track: track,
          isPlaying: p.state.playback.playWhenReady,
        );
      }
    }));

    _subscriptions.add(p.stream.position.listen((pos) {
      if (!_isSwitchingTrack) {
        _positionController.add(pos);
        _checkPrefetch(pos);
        _maybeStartCrossfade(pos);
        if (p.state.playback.playWhenReady) {
          unawaited(saveSession());
        }
        if (_q.currentIndex >= 0 && _q.currentIndex < _q.length) {
          _homeWidget.updateProgress(
            position: pos,
            duration: p.state.playback.duration,
          );
        }
      }
    }));

    _subscriptions.add(p.stream.completed.listen((completed) {
      if (completed) {
        DiagnosticLogService.logInfo(
          '[AudioHandler] stream.completed=true switching=$_isSwitchingTrack advancing=$_isAdvancing idx=${_q.currentIndex}/${_q.length} loop=$_loopMode',
        );
      }
      if (completed && !_isSwitchingTrack) {
        _handleTrackCompletion();
      }
    }));

    _subscriptions.add(p.stream.error.listen((err) {
      final msg = err.message;
      print('[AudioHandler] Player error: $msg');
      DiagnosticLogService.logError('[AudioHandler] Player error: $msg');
      if (!_isSwitchingTrack &&
          !_isAdvancing &&
          !_isRecoveringFatalError &&
          identical(p, _playerInstance) &&
          _isFatalMpvError(msg)) {
        unawaited(_recoverFromFatalPlayerError(p, msg));
      }
    }));

    _subscriptions.add(p.stream.audioParams.listen((params) {
      _updateLocalQualityFromAudioParams(params);
      if (_settingsService.hrirEnabled &&
          _settingsService.hrirSpatialOnly &&
          !_settingsService.bitPerfectMode) {
        final shouldBeActive =
            _isSpatialAudioParams(params) || _isCurrentTrackSpatial();
        if (shouldBeActive != _lastHrirActive) {
          unawaited(_applyAudioOptionsTo(p));
        }
      }
    }));

    _subscriptions.add(p.stream.mediaSessionCommands.listen((cmd) {
      final isPodcast = _q.current?.isPodcast ?? false;
      switch (cmd) {
        case MediaSessionCommandNext():
          if (isPodcast) {
            seekBy(Duration(seconds: _settingsService.podcastForwardSeconds));
          } else {
            skipToNext();
          }
          break;
        case MediaSessionCommandPrevious():
          if (isPodcast) {
            seekBy(Duration(seconds: -_settingsService.podcastBackwardSeconds));
          } else {
            skipToPrevious();
          }
          break;
        case MediaSessionCommandStop():
          DiagnosticLogService.logInfo('[AudioHandler] MediaSessionCommandStop received');
          stop();
          break;
        case _:
          break;
      }
    }));
  }

  void _broadcastState() {
    final s = _playerInstance?.state;
    final isPlaying = s?.playback.playWhenReady ?? false;
    final isBuffering = s?.network.buffering ?? false;
    final position = _isSwitchingTrack
        ? Duration.zero
        : (_currentSourcePath == null && _pendingRestorePosition != null
            ? _pendingRestorePosition!
            : (s?.playback.position ?? Duration.zero));
    final rawDur = s?.playback.duration ?? Duration.zero;
    final duration = rawDur > Duration.zero
        ? rawDur
        : (_currentSourcePath == null ? _restoredDuration : Duration.zero);
    final buffered =
        _isSwitchingTrack ? Duration.zero : (s?.network.buffer ?? Duration.zero);

    _playbackController.add(
      PlaybackSnapshot(
        playing: isPlaying,
        buffering: isBuffering,
        loading: _isSwitchingTrack,
        position: position,
        duration: duration,
        bufferedPosition: buffered,
        speed: _isSwitchingTrack ? 0.0 : (s?.settings.rate ?? 1.0),
        queueIndex: _q.currentIndex >= 0 ? _q.currentIndex : null,
        loopMode: _loopMode,
        shuffleEnabled: _q.isShuffled,
      ),
    );
  }

  void _broadcastQueue() {
    _queueController.add(
      QueueSnapshot(
        tracks: List.unmodifiable(_q.tracks),
        ids: List.unmodifiable(_q.ids),
        autoplayStart: _q.autoplayStart,
      ),
    );
    unawaited(saveSession(force: true));
  }

  Future<void> _updateMediaSession(Track track, {Duration? duration}) async {
    if (kIsWeb) return;
    final p = _playerInstance;
    if (p == null) return;

    final cover = track.albumCover?.trim();
    final parsedCover =
        (cover != null && cover.isNotEmpty) ? Uri.tryParse(cover) : null;
    final hasValidCoverUri = parsedCover != null &&
        parsedCover.hasScheme &&
        ((parsedCover.scheme == 'http' || parsedCover.scheme == 'https')
            ? parsedCover.host.isNotEmpty
            : (parsedCover.scheme == 'file' || parsedCover.scheme == 'asset'));
    final artwork = hasValidCoverUri
        ? MediaSessionArtwork.uri(parsedCover)
        : MediaSessionArtwork.embedded;

    final resolvedDuration = (duration != null && duration > Duration.zero)
        ? duration
        : (track.duration != null && track.duration! > 0)
            ? Duration(seconds: track.duration!)
            : null;

    try {
      final isPodcast = track.isPodcast;
      await p.setMediaSession(
        MediaSession(
          // Leave title/artist/album null so mpv prefers the file's internal
          // metadata tags and falls back to Media.extras (addon track info).
          artwork: artwork,
          duration: resolvedDuration,
          actions: isPodcast
              ? const {
                  MediaAction.play,
                  MediaAction.pause,
                  MediaAction.playPause,
                  MediaAction.stop,
                  MediaAction.next,
                  MediaAction.previous,
                  MediaAction.fastForward,
                  MediaAction.rewind,
                  MediaAction.seek,
                }
              : const {
                  MediaAction.play,
                  MediaAction.pause,
                  MediaAction.playPause,
                  MediaAction.stop,
                  MediaAction.next,
                  MediaAction.previous,
                  MediaAction.seek,
                },
          fastForwardInterval:
              Duration(seconds: _settingsService.podcastForwardSeconds),
          rewindInterval:
              Duration(seconds: _settingsService.podcastBackwardSeconds),
          autoApplyPlaylistNavigation: false,
          appName: 'BeatBoss',
          desktopEntry: 'beatboss',
        ),
      );
    } catch (e) {
      print('[AudioHandler] setMediaSession failed: $e');
    }
  }

  // ========== PREFETCH & COMPLETION ==========

  void _checkPrefetch(Duration position) async {
    if (!_settingsService.enablePrefetch) return;
    final dur = _playerInstance?.state.playback.duration ?? Duration.zero;
    if (dur.inSeconds == 0) return;
    if (_q.isEmpty || _q.currentIndex < 0 || !_q.hasNext) return;
    if (_isPrefetching) return;

    final timeLeft = dur - position;
    final triggerSeconds = _settingsService.prefetchDuration > 0
        ? _settingsService.prefetchDuration
        : 5;
    if (timeLeft.inSeconds <= triggerSeconds) {
      final nextTrack = _q.tracks[_q.currentIndex + 1];
      if (_prefetchCache.containsKey(nextTrack.id)) return;
      if (_downloadManager.isDownloaded(nextTrack.id)) return;

      _isPrefetching = true;
      try {
        final streamResult = await _addonService.getStreamResult(
          nextTrack.addonTrackId ?? nextTrack.id,
          addonId: nextTrack.addonId,
          isrc: nextTrack.isrc,
          title: nextTrack.title,
          artist: nextTrack.artist,
        );
        if (streamResult != null && streamResult.url.isNotEmpty) {
          _prefetchCache[nextTrack.id] = (
            result: streamResult,
            fetchedAt: DateTime.now(),
          );
          final fmt = streamResult.format?.toLowerCase();
          final man = streamResult.manifest?.toLowerCase();
          final isDash = man == 'dash' ||
              fmt == 'dash' ||
              streamResult.url.contains('<MPD') ||
              streamResult.url.contains('.mpd');
          if (!kIsWeb && !isDash) {
            if (_streamCache.isEnabled && _streamCache.lookup(nextTrack) == null) {
              _prefetchedHandle?.cancel();
              _prefetchedHandle = null;
              _prefetchedHandleTrackId = null;
              final handle = await _streamCache.open(
                nextTrack,
                streamResult.url,
                format: fmt,
                quality: streamResult.quality,
                headers: const {'User-Agent': 'BeatBoss/1.0 (Flutter)'},
              );
              if (handle != null) {
                _prefetchedHandle = handle;
                _prefetchedHandleTrackId = nextTrack.id;
              }
            }
          }
        }
      } catch (e) {
        print('[AudioHandler] Prefetch failed: $e');
        DiagnosticLogService.logWarning('[AudioHandler] Prefetch failed: $e');
      } finally {
        _isPrefetching = false;
      }
    }
  }

  void _handleTrackCompletion() {
    if (_isSwitchingTrack || _isAdvancing) return;
    if (_loopMode == LoopMode.one) {
      if (_currentSourcePath != null && _playerInstance != null) {
        _player
            .seek(Duration.zero)
            .then((_) => _player.play())
            .catchError((_) {});
      }
      return;
    }
    _isAdvancing = true;
    _advanceAfterCompletion().whenComplete(() => _isAdvancing = false);
  }

  Future<void> _advanceAfterCompletion() async {
    final requestId = _lastRequestId;
    DiagnosticLogService.logInfo(
      '[AudioHandler] _advanceAfterCompletion idx=${_q.currentIndex}/${_q.length} hasNext=${_q.hasNext} loop=$_loopMode autoplayAllowed=$_autoplayAllowed',
    );

    if (!_q.hasNext && _loopMode != LoopMode.all) {
      await _ensureUpcoming();
      if (requestId != _lastRequestId) {
        DiagnosticLogService.logInfo('[AudioHandler] _advanceAfterCompletion cancelled (requestId changed)');
        return;
      }
    }

    if (_q.hasNext) {
      _q.currentIndex++;
      final nextTrack = _q.tracks[_q.currentIndex];
      if (await _tryPromoteGapless(nextTrack)) return;
      await _playQueueItem(_q.currentIndex);
    } else if (_loopMode == LoopMode.all && _q.isNotEmpty) {
      _q.currentIndex = 0;
      final nextTrack = _q.tracks[0];
      if (await _tryPromoteGapless(nextTrack)) return;
      await _playQueueItem(0);
    } else {
      DiagnosticLogService.logWarning(
        '[AudioHandler] Queue ended with no upcoming track (idx=${_q.currentIndex}/${_q.length}, loop=$_loopMode, autoplayAllowed=$_autoplayAllowed, seeds=${_userSeeds.length})',
      );
      await stop();
      _q.clear();
      _broadcastQueue();
      _currentTrackController.add(const CurrentTrackEvent(track: null));
      _homeWidget.update(track: null, isPlaying: false);
      _broadcastState();
    }
  }

  // ========== AUTOPLAY ==========

  bool get _autoplayAllowed =>
      autoplaySupplier != null &&
      _settingsService.recSourceEnabled &&
      (_radioActive ||
          (_settingsService.autoplaySimilar && _loopMode == LoopMode.off));

  bool get isRadioActive => _radioActive;

  void _maybeTopUp() {
    if (autoplaySupplier == null) return;
    if (!_autoplayAllowed || _pendingAutoplay != null) return;
    final retryAfter = _autoplayRetryAfter;
    if (retryAfter != null && DateTime.now().isBefore(retryAfter)) return;
    if (_q.currentIndex < 0 || _q.upcomingCount >= 2 || _userSeeds.isEmpty) {
      return;
    }

    final generation = _queueGeneration;
    late final Future<void> pending;
    pending = autoplaySupplier!(_seedsForBatch(), List.of(_q.tracks))
        .then((tracks) {
      if (generation != _queueGeneration || !_autoplayAllowed) return;
      final existing = {
        for (final t in _q.tracks) matchKey(t.artist, t.title),
      };
      final fresh = tracks
          .where((t) => existing.add(matchKey(t.artist, t.title)))
          .toList();
      if (fresh.isEmpty) {
        _autoplayRetryAfter = DateTime.now().add(_autoplayBackoff);
        DiagnosticLogService.logWarning('[Autoplay] Returned 0 fresh tracks (backoff 60s)');
        return;
      }
      _autoplayRetryAfter = null;
      _q.appendAutoplay(fresh);
      DiagnosticLogService.logInfo('[Autoplay] Appended ${fresh.length} tracks (queue len=${_q.length})');
      _broadcastQueue();
    }).catchError((Object e) {
      _autoplayRetryAfter = DateTime.now().add(_autoplayBackoff);
      print('[Autoplay] failed: $e');
      DiagnosticLogService.logError('[Autoplay] failed: $e');
    }).whenComplete(() {
      if (identical(_pendingAutoplay, pending)) _pendingAutoplay = null;
    });
    _pendingAutoplay = pending;
  }

  List<Track> _seedsForBatch() {
    final newestFirst = _userSeeds.reversed.toList();
    final shift = _batchCount++ % newestFirst.length;
    return [...newestFirst.skip(shift), ...newestFirst.take(shift)];
  }

  Future<void> _awaitPendingAutoplay() async {
    final pending = _pendingAutoplay;
    if (pending == null) return;
    try {
      await pending.timeout(_autoplayWait);
    } on TimeoutException {}
  }

  Future<void> _ensureUpcoming() async {
    if (_q.hasNext) return;
    _maybeTopUp();
    await _awaitPendingAutoplay();
  }

  // ========== ACTIONS ==========

  Future<void> play() async {
    if (_isDashActive && kIsWeb) {
      DashService.resume();
      _broadcastState();
      return;
    }
    if (_isSwitchingTrack) return;
    if (_currentSourcePath == null &&
        _q.isNotEmpty &&
        _q.currentIndex >= 0 &&
        _q.currentIndex < _q.length) {
      await _playQueueItem(_q.currentIndex);
      return;
    }
    try {
      await _player.play();
    } catch (_) {}
    _broadcastState();
  }

  Future<void> pause() async {
    if (_isDashActive && kIsWeb) {
      DashService.pause();
      _broadcastState();
      return;
    }
    if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
    try {
      await _player.pause();
    } catch (_) {}
    _broadcastState();
    unawaited(saveSession(force: true));
  }

  Future<void> stop() async {
    if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
    _currentSourcePath = null;
    await _stopDashProxy();
    _releaseCacheHandle();
    _prefetchedHandle?.cancel();
    _prefetchedHandle = null;
    _prefetchedHandleTrackId = null;

    if (_isDashActive && kIsWeb) {
      DashService.stop();
      _isDashActive = false;
      _stopPositionPolling();
    }
    if (_playerInstance != null) {
      await _player.stop();
      await _player.setMediaSession(null);
    }
    _homeWidget.update(track: null, isPlaying: false);
    _broadcastState();
  }

  Future<void> seek(Duration position) async {
    if (_isDashActive && kIsWeb) {
      DashService.seek(position.inSeconds.toDouble());
      _broadcastState();
      return;
    }
    if (_playerInstance == null ||
        _currentSourcePath == null ||
        _isSwitchingTrack) {
      return;
    }
    try {
      await _player.seek(position);
    } catch (_) {}
    _broadcastState();
  }

  Future<void> seekBy(Duration delta) async {
    final cur = _playerInstance?.state.playback.position ?? Duration.zero;
    final dur = _playerInstance?.state.playback.duration ?? Duration.zero;
    var target = cur + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (dur > Duration.zero && target > dur) target = dur;
    await seek(target);
  }

  Future<void> setVolume(double volume, {bool persist = true}) async {
    _userVolume = volume.clamp(0.0, 1.0);
    if (persist) {
      unawaited(_settingsService.setPlayerVolume(_userVolume));
    }
    if (!_isCrossfading && _playerInstance != null) {
      await _player.setVolume((_userVolume * 100.0).clamp(0.0, 100.0));
    }
  }

  Future<void> skipToNext({bool resetFailureStreak = true}) async {
    if (resetFailureStreak) _failureStreak = 0;
    if (_q.isEmpty) return;

    if (!_q.hasNext && _loopMode != LoopMode.all) {
      await _ensureUpcoming();
    }

    if (_q.hasNext) {
      _q.currentIndex++;
      await _playQueueItem(_q.currentIndex);
    } else if (_loopMode == LoopMode.all) {
      _q.currentIndex = 0;
      await _playQueueItem(0);
    }
  }

  Future<void> skipToPrevious() async {
    _failureStreak = 0;
    if (_q.isEmpty) return;

    final currentPos = _playerInstance?.state.playback.position ?? Duration.zero;
    if (!_isSwitchingTrack &&
        _currentSourcePath != null &&
        currentPos.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    if (_q.currentIndex > 0) {
      _q.currentIndex--;
      await _playQueueItem(_q.currentIndex);
    } else if (_loopMode == LoopMode.all) {
      _q.currentIndex = _q.length - 1;
      await _playQueueItem(_q.currentIndex);
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> setRepeatMode(LoopMode mode) async {
    _loopMode = mode;
    if (_loopMode == LoopMode.off) _maybeTopUp();
    _broadcastState();
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    if (enabled) {
      _q.shuffleUpcoming();
    } else {
      _q.unshuffle();
    }
    _broadcastQueue();
    _broadcastState();
  }

  Future<void> setRequestQueue(
    List<Track> tracks, {
    int pendingIndex = 0,
    bool radio = false,
    Track? seed,
  }) async {
    _failureStreak = 0;
    _pendingRestorePosition = null;
    _pendingRestoreTrackId = null;
    _restoredDuration = Duration.zero;
    _queueGeneration++;
    _pendingAutoplay = null;
    _autoplayRetryAfter = null;
    _radioActive = radio;
    _batchCount = 0;
    final picked = seed ??
        ((pendingIndex >= 0 && pendingIndex < tracks.length)
            ? tracks[pendingIndex]
            : null);
    _userSeeds = picked != null ? [picked] : [];

    _q.replace(tracks, index: pendingIndex, shuffled: _q.isShuffled);
    DiagnosticLogService.logInfo(
      '[AudioHandler] setRequestQueue count=${tracks.length} index=$pendingIndex radio=$radio shuffle=${_q.isShuffled}',
    );
    _broadcastQueue();

    if (_q.isNotEmpty) {
      await _playQueueItem(_q.currentIndex);
    } else {
      await stop();
    }
  }

  Future<int> startRadio(Track seed) async {
    final current = _q.current;
    if (current == null || current.id != seed.id) {
      await setRequestQueue([seed], radio: true, seed: seed);
    } else {
      _queueGeneration++;
      _pendingAutoplay = null;
      _autoplayRetryAfter = null;
      _batchCount = 0;
      _radioActive = true;
      _userSeeds
        ..clear()
        ..add(current);
      _q.removeUpcoming();
      _broadcastQueue();
      _maybeTopUp();
    }
    await _awaitPendingAutoplay();
    return _q.upcomingCount;
  }

  void stopRadio() {
    _radioActive = false;
    if (!_settingsService.autoplayActive && _q.removeUpcomingAutoplay() > 0) {
      _broadcastQueue();
    }
  }

  void clearQueueKeepCurrent() {
    _queueGeneration++;
    _pendingAutoplay = null;
    _q.keepOnlyCurrent();
    _broadcastQueue();
    _broadcastState();
  }

  // ========== PLAYBACK CORE ==========

  Future<void> _stopDashProxy() async {
    final p = _dashProxy;
    _dashProxy = null;
    if (p != null) {
      await p.stop();
    }
  }

  void _releaseCacheHandle() {
    _activeHandle?.release(_playerInstance?.state.playback.position ?? Duration.zero);
    _activeHandle = null;
  }

  Track _mergeStreamMetadata(Track track, AddonStreamResult? streamResult) =>
      streamResult?.enrichTrack(track) ?? track;

  bool _needsArtworkUpgrade(Track track, {String? providerAddonId}) {
    final cover = track.albumCover?.trim() ?? '';
    if (cover.isEmpty || cover.contains('i.ytimg.com')) return true;
    final effectiveProvider = providerAddonId ?? track.addonId;
    return track.addonId == 'imported' &&
        effectiveProvider == YouTubeMusicAddonHandler.addonId;
  }

  Future<void> _applyTrackMetadata(int index, Track updated) async {
    if (!_q.updateTrack(index, updated)) return;
    _broadcastQueue();
    if (index == _q.currentIndex) {
      final playerDur = _playerInstance?.state.playback.duration ?? Duration.zero;
      final trackDur = playerDur > Duration.zero
          ? playerDur
          : (updated.duration != null && updated.duration! > 0)
              ? Duration(seconds: updated.duration!)
              : Duration.zero;
      _currentTrackController
          .add(CurrentTrackEvent(track: updated, duration: trackDur));
      await _updateMediaSession(updated, duration: trackDur);
      _homeWidget.update(
        track: updated,
        isPlaying: _playerInstance?.state.playback.playWhenReady ?? true,
      );
    }
  }

  Future<void> _enrichArtworkInBackground(
    int requestId,
    int index,
    Track track, {
    String? providerAddonId,
  }) async {
    try {
      String? directArt;
      AddonTrack? resolvedMeta;
      var effectiveAddonId =
          providerAddonId ?? (track.addonId != 'imported' ? track.addonId : null);

      var knownTrackId = track.addonTrackId?.trim().isNotEmpty == true
          ? track.addonTrackId!.trim()
          : (track.addonId != null && track.addonId != 'imported'
              ? track.id
              : null);

      if (knownTrackId != null &&
          knownTrackId.isNotEmpty &&
          effectiveAddonId != null &&
          effectiveAddonId.isNotEmpty) {
        directArt = await _addonService.getTrackArtwork(
          knownTrackId,
          addonId: effectiveAddonId,
        );
      }

      final hasExistingCover =
          (track.albumCover ?? '').trim().isNotEmpty;
      if ((directArt == null || directArt.trim().isEmpty) &&
          !hasExistingCover) {
        resolvedMeta = await _addonService.resolveTrackMetadata(
          isrc: track.isrc,
          title: track.title,
          artist: track.artist,
          preferredAddonId: providerAddonId,
        );
        if (resolvedMeta != null) {
          effectiveAddonId ??= resolvedMeta.addonId;
          if ((resolvedMeta.artworkURL?.trim() ?? '').isEmpty) {
            directArt = await _addonService.getTrackArtwork(
              resolvedMeta.id,
              addonId: resolvedMeta.addonId,
            );
          }
        }
      }

      if (requestId != _lastRequestId) return;
      if (effectiveAddonId != null && effectiveAddonId.isNotEmpty) {
        _resolvedProviderAddonId ??= effectiveAddonId;
      }
      final current = _q.current;
      if (current == null || current.id != track.id) return;

      var merged = enrichTrackFromAddon(
        current,
        resolvedMeta,
        artworkOverride: directArt,
      );
      final hd = directArt?.trim();
      if (hd != null &&
          hd.isNotEmpty &&
          hd != merged.albumCover &&
          (current.addonId == 'imported' ||
              (current.albumCover ?? '').contains('i.ytimg.com') ||
              (current.albumCover ?? '').isEmpty)) {
        merged = merged.copyWith(albumCover: hd);
      }
      if (!identical(merged, current)) {
        await _applyTrackMetadata(_q.currentIndex, merged);
      }
    } catch (e) {
      print('[AudioHandler] Background artwork resolve failed: $e');
    }
  }

  Future<bool> _tryOpenDirectDash(
    int requestId,
    String mpdUrl,
    Track activeTrack,
  ) async {
    final result = Completer<bool>();
    late final StreamSubscription<dynamic> errSub;
    late final StreamSubscription<Duration> durSub;

    errSub = _player.stream.error.listen((err) {
      print('[AudioHandler] Direct MPD error: ${err.message}');
      if (!result.isCompleted) result.complete(false);
    });
    durSub = _player.stream.duration.listen((dur) {
      if (dur > Duration.zero && !result.isCompleted) {
        result.complete(true);
      }
    });

    try {
      await _player.open(
        Media(
          mpdUrl,
          httpHeaders: const {'User-Agent': 'BeatBoss/1.0 (Flutter)'},
          extras: {
            'title': activeTrack.title,
            'artist': activeTrack.artist,
            if (activeTrack.albumTitle != null &&
                activeTrack.albumTitle!.isNotEmpty)
              'album': activeTrack.albumTitle,
          },
        ),
        play: true,
      );
      if (requestId != _lastRequestId) return false;
      if (_player.state.playback.duration > Duration.zero && !result.isCompleted) {
        result.complete(true);
      }
      return await result.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () =>
            _player.state.playback.duration > Duration.zero ||
            _player.state.playback.playing,
      );
    } catch (e) {
      print('[AudioHandler] Direct MPD open threw: $e');
      return false;
    } finally {
      await errSub.cancel();
      await durSub.cancel();
    }
  }

  bool _isBenignMpvError(String message) {
    return message.contains('Option af-set') ||
        message.contains('Deprecated option');
  }

  bool _isFatalMpvError(String message) {
    if (_isBenignMpvError(message)) return false;
    return message.contains('loading failed') ||
        message.contains('Failed to open');
  }

  Future<void> _recoverFromFatalPlayerError(
    Player failedPlayer,
    String errorMessage,
  ) async {
    if (_isRecoveringFatalError ||
        _isSwitchingTrack ||
        !identical(failedPlayer, _playerInstance)) {
      return;
    }
    final idx = _q.currentIndex;
    if (idx < 0 || idx >= _q.length) return;

    _isRecoveringFatalError = true;
    try {
      if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
      final cur = _q.tracks[idx];
      final failedAddon = _resolvedProviderAddonId ?? cur.addonId;
      final isLocal = cur.addonId == 'local_file' ||
          (_currentSourcePath != null &&
              PlatformHelper.fileExists(_currentSourcePath!));

      DiagnosticLogService.logWarning(
        '[AudioHandler] Recovering fatal error on idx=$idx/${_q.length} "${cur.title}" (addon=$failedAddon, local=$isLocal): $errorMessage',
      );

      if (!isLocal && failedAddon != null && failedAddon.isNotEmpty) {
        await _playQueueItem(
          idx,
          initialExcludedAddons: {failedAddon},
          initialError: errorMessage,
        );
        return;
      }

      _failureStreak++;
      if (_failureStreak < 3 && (_q.hasNext || _loopMode == LoopMode.all)) {
        await Future.delayed(const Duration(milliseconds: 400));
        if (idx == _q.currentIndex && !_isSwitchingTrack) {
          await skipToNext(resetFailureStreak: false);
        }
      } else {
        _broadcastState();
      }
    } finally {
      _isRecoveringFatalError = false;
    }
  }

  /// Waits briefly after `target.open(...)` to detect mpv errors or streams
  /// that hang forever without starting (so we can fall back to the next addon
  /// or next track).
  Future<({bool started, String? error})> _waitForPlayerStart(
    Player target,
    int requestId, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (requestId != _lastRequestId) {
      return (started: false, error: 'cancelled');
    }
    if (target.state.playback.playing ||
        target.state.playback.duration > Duration.zero ||
        target.state.playback.position > Duration.zero) {
      return (started: true, error: null);
    }

    final completer = Completer<({bool started, String? error})>();
    late final StreamSubscription<dynamic> errSub;
    late final StreamSubscription<Duration> durSub;
    late final StreamSubscription<Duration> posSub;
    late final StreamSubscription<bool> playSub;

    void finish(bool started, [String? error]) {
      if (!completer.isCompleted) {
        completer.complete((started: started, error: error));
      }
    }

    errSub = target.stream.error.listen((err) {
      if (_isBenignMpvError(err.message)) return;
      finish(false, err.message);
    });
    playSub = target.stream.playing.listen((isPlaying) {
      if (isPlaying) finish(true);
    });
    durSub = target.stream.duration.listen((dur) {
      if (dur > Duration.zero) finish(true);
    });
    posSub = target.stream.position.listen((pos) {
      if (pos > Duration.zero) finish(true);
    });

    try {
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          final s = target.state;
          final ok = s.playback.playing ||
              s.playback.duration > Duration.zero ||
              s.playback.position > Duration.zero;
          return (
            started: ok,
            error: ok ? null : 'Playback timed out after ${timeout.inSeconds}s',
          );
        },
      );
    } finally {
      await errSub.cancel();
      await playSub.cancel();
      await durSub.cancel();
      await posSub.cancel();
    }
  }

  Future<({bool started, String? error})> _waitForPlaybackStart(
    int requestId, {
    Duration timeout = const Duration(seconds: 15),
  }) =>
      _waitForPlayerStart(_player, requestId, timeout: timeout);

  Future<void> _playQueueItem(
    int index, {
    Set<String>? initialExcludedAddons,
    String? initialError,
  }) async {
    if (index < 0 || index >= _q.length) return;
    final int requestId = ++_lastRequestId;
    if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
    _releaseCacheHandle();
    await _stopDashProxy();
    if (requestId != _lastRequestId) return;

    _q.currentIndex = index;
    final track = _q.tracks[index];
    final isAutoplayTrack =
        _q.autoplayStart != null && index >= _q.autoplayStart!;
    if (!isAutoplayTrack &&
        (_userSeeds.isEmpty || _userSeeds.last.id != track.id)) {
      _userSeeds.add(track);
      if (_userSeeds.length > 5) _userSeeds.removeAt(0);
    }

    final isRestoringThisTrack = _currentSourcePath == null &&
        _pendingRestorePosition != null &&
        _pendingRestoreTrackId == track.id;
    if (!isRestoringThisTrack) {
      _pendingRestorePosition = null;
      _pendingRestoreTrackId = null;
      _restoredDuration = Duration.zero;
    }
    _isSwitchingTrack = true;
    _currentStreamResult = null;
    _resolvedProviderAddonId = null;
    _currentSourcePath = null;
    _broadcastState();
    _maybeTopUp();

    final trackDur = (track.duration != null && track.duration! > 0)
        ? Duration(seconds: track.duration!)
        : Duration.zero;
    _currentTrackController.add(CurrentTrackEvent(track: track, duration: trackDur));
    await _updateMediaSession(track, duration: trackDur);
    _homeWidget.update(
      track: track,
      isPlaying: true,
    );
    _homeWidget.updateProgress(
      position: Duration.zero,
      duration: trackDur,
    );

    try {
      await _player.pause();
      await _player.seek(Duration.zero);
    } catch (_) {}

    try {
      String? audioUrl;
      bool isLocalFile = false;

      if (track.addonId == 'local_file' &&
          track.streamURL != null &&
          PlatformHelper.fileExists(track.streamURL!)) {
        audioUrl = track.streamURL!;
        isLocalFile = true;
      }

      if (!isLocalFile && _downloadManager.isDownloaded(track.id)) {
        final localPath = _downloadManager.getLocalPath(track.id);
        if (localPath != null && PlatformHelper.fileExists(localPath)) {
          audioUrl = localPath;
          isLocalFile = true;
        }
      }

      if (!isLocalFile && _streamCache.isEnabled) {
        final cachedPath = _streamCache.lookup(track);
        if (cachedPath != null) {
          audioUrl = cachedPath;
          isLocalFile = true;
        }
      }

      if (isLocalFile && audioUrl != null) {
        _currentStreamResult = _buildLocalStreamResult(track, audioUrl);
      }

      final excludedAddons = <String>{...?initialExcludedAddons};
      const maxAddonAttempts = 5;
      String? lastAttemptError = initialError;

      for (var attempt = 0; attempt < maxAddonAttempts; attempt++) {
        if (requestId != _lastRequestId) return;
        var usedPrefetchedUrl = false;

        if (!isLocalFile) {
          audioUrl = null;
          _currentStreamResult = null;
          _resolvedProviderAddonId = null;
          _currentSourcePath = null;
          _releaseCacheHandle();
          await _stopDashProxy();
          if (requestId != _lastRequestId) return;

          AddonStreamResult? streamResult;
          final cachedPrefetch =
              attempt == 0 ? _prefetchCache.remove(track.id) : null;
          if (cachedPrefetch != null &&
              DateTime.now().difference(cachedPrefetch.fetchedAt) <=
                  _prefetchTtl) {
            streamResult = cachedPrefetch.result;
            audioUrl = streamResult.url;
            usedPrefetchedUrl = true;
          } else {
            streamResult = await _addonService
                .getStreamResult(
                  track.addonTrackId ?? track.id,
                  addonId: track.addonId,
                  isrc: track.isrc,
                  title: track.title,
                  artist: track.artist,
                  excludeAddonIds: excludedAddons,
                )
                .timeout(const Duration(seconds: 25), onTimeout: () => null);
            audioUrl = streamResult?.url;
          }
          if (requestId != _lastRequestId) return;
          _currentStreamResult = streamResult;

          if (audioUrl == null || audioUrl.trim().isEmpty) {
            if (excludedAddons.isEmpty) {
              throw Exception('Empty audio URL returned');
            }
            break;
          }

          if (!kIsWeb && streamResult != null) {
            final fmt = streamResult.format?.toLowerCase();
            final man = streamResult.manifest?.toLowerCase();
            final isDash = man == 'dash' ||
                fmt == 'dash' ||
                audioUrl.contains('<MPD') ||
                audioUrl.contains('.mpd');
            if (!isDash && _streamCache.isEnabled) {
              ProxyCacheHandle? handle;
              if (attempt == 0 &&
                  _prefetchedHandleTrackId == track.id &&
                  _prefetchedHandle != null) {
                handle = _prefetchedHandle;
                _prefetchedHandle = null;
                _prefetchedHandleTrackId = null;
              } else {
                final streamHeaders = <String, String>{
                  'User-Agent': 'BeatBoss/1.0 (Flutter)',
                  if (streamResult.headers != null) ...streamResult.headers!,
                };
                handle = await _streamCache.open(
                  track,
                  audioUrl,
                  format: fmt,
                  quality: streamResult.quality,
                  headers: streamHeaders,
                );
              }
              if (handle != null) {
                audioUrl = handle.playbackUrl;
                _activeHandle = handle;
              }
            }
          }
        }

        if (requestId != _lastRequestId) return;
        if (audioUrl == null || audioUrl.trim().isEmpty) {
          throw Exception('Empty audio URL returned');
        }

        if (_currentStreamResult?.providerAddonId != null) {
          _resolvedProviderAddonId = _currentStreamResult!.providerAddonId;
        }
        var activeTrack = _mergeStreamMetadata(track, _currentStreamResult);
        if (!identical(activeTrack, track)) {
          await _applyTrackMetadata(index, activeTrack);
        }
        if (_needsArtworkUpgrade(
          activeTrack,
          providerAddonId: _currentStreamResult?.providerAddonId,
        )) {
          unawaited(_enrichArtworkInBackground(
            requestId,
            index,
            activeTrack,
            providerAddonId: _currentStreamResult?.providerAddonId,
          ));
        }

        _currentSourcePath = audioUrl;

        // DASH check
        final sr = _currentStreamResult;
        final isDashStream = sr != null &&
            (sr.manifest?.toLowerCase() == 'dash' ||
                sr.format?.toLowerCase() == 'dash' ||
                audioUrl.contains('<MPD') ||
                audioUrl.contains('.mpd'));

        if (isDashStream) {
          if (!kIsWeb && audioUrl.startsWith('http')) {
            final directOk =
                await _tryOpenDirectDash(requestId, audioUrl, activeTrack);
            if (requestId != _lastRequestId) return;
            if (directOk) {
              _isDashActive = false;
              _isSwitchingTrack = false;
              _failureStreak = 0;
              _broadcastState();
              return;
            }
            print('[AudioHandler] Direct MPD failed; falling back to DashStreamProxy');
          }

          String? mpdXml;
          if (audioUrl.trimLeft().startsWith('<MPD') ||
              audioUrl.trimLeft().startsWith('<?xml')) {
            mpdXml = audioUrl;
          } else if (audioUrl.startsWith('data:')) {
            final idx = audioUrl.indexOf(',');
            if (idx != -1) {
              final meta = audioUrl.substring(0, idx);
              final body = audioUrl.substring(idx + 1);
              mpdXml = meta.contains('base64')
                  ? utf8.decode(base64Decode(body))
                  : Uri.decodeComponent(body);
            }
          } else {
            final resp = await http
                .get(Uri.parse(audioUrl))
                .timeout(const Duration(seconds: 15));
            if (resp.statusCode == 200) {
              mpdXml = resp.body;
            }
          }

          if (requestId != _lastRequestId) return;

          if (mpdXml != null) {
            if (kIsWeb) {
              _isDashActive = true;
              final manifestUri =
                  await DashService.getManifestUri(audioUrl, trackId: track.id);
              DashService.init(manifestUri, '');
              _startPositionPolling();
              _isSwitchingTrack = false;
              _failureStreak = 0;
              _broadcastState();
              return;
            } else {
              final manifest = await DashNativeParser.parse(
                mpdXml,
                baseUrlHint: audioUrl.startsWith('http') ? audioUrl : null,
              );
              final proxy = DashStreamProxy(manifest);
              final localUri = await proxy.start();
              _dashProxy = proxy;
              if (requestId != _lastRequestId) {
                await proxy.stop();
                return;
              }
              _isDashActive = false;
              await _player.open(
                Media(
                  localUri.toString(),
                  extras: _mediaExtras(activeTrack),
                ),
                play: true,
              );
              final startResult = await _waitForPlaybackStart(requestId);
              if (requestId != _lastRequestId) return;
              if (!startResult.started) {
                lastAttemptError = startResult.error;
                final failedAddon =
                    _currentStreamResult?.providerAddonId ?? track.addonId;
                DiagnosticLogService.logWarning(
                  '[AudioHandler] DASH stream stalled/failed on addon=$failedAddon for "${activeTrack.title}": ${startResult.error}',
                );
                if (usedPrefetchedUrl) continue;
                if (failedAddon != null &&
                    failedAddon.isNotEmpty &&
                    excludedAddons.add(failedAddon)) {
                  continue;
                }
                break;
              }
              final restorePos = _pendingRestorePosition;
              _pendingRestorePosition = null;
              _pendingRestoreTrackId = null;
              _restoredDuration = Duration.zero;
              if (restorePos != null && restorePos > Duration.zero) {
                try {
                  await _player.seek(restorePos);
                } catch (_) {}
              }
              _isSwitchingTrack = false;
              _failureStreak = 0;
              _broadcastState();
              return;
            }
          }
        }

        _isDashActive = false;
        _stopPositionPolling();

        if (requestId != _lastRequestId) return;

        if (_settingsService.hrirEnabled && !_settingsService.bitPerfectMode) {
          await _applyAudioOptionsTo(_player);
        }

        final mediaUri = isLocalFile ? Uri.file(audioUrl).toString() : audioUrl;
        final decKey = _currentStreamResult?.decryptionKey?.trim();
        final extraHeaders = _currentStreamResult?.headers;
        final mediaHeaders = isLocalFile
            ? null
            : <String, String>{
                'User-Agent': 'BeatBoss/1.0 (Flutter)',
                if (extraHeaders != null)
                  for (final e in extraHeaders.entries)
                    e.key: e.value.replaceAll(RegExp(r'[\r\n,\x00]'), ''),
              };
        await _player.open(
          Media(
            mediaUri,
            httpHeaders: mediaHeaders,
            demuxerLavfOptions: (decKey != null && decKey.isNotEmpty)
                ? {'decryption_key': decKey}
                : null,
            extras: _mediaExtras(activeTrack),
          ),
          play: true,
        );

        if (!kIsWeb && !isLocalFile) {
          final startResult = await _waitForPlaybackStart(requestId);
          if (requestId != _lastRequestId) return;
          if (!startResult.started) {
            lastAttemptError = startResult.error;
            final failedAddon =
                _currentStreamResult?.providerAddonId ?? track.addonId;
            DiagnosticLogService.logWarning(
              '[AudioHandler] Stream stalled/failed on addon=$failedAddon for "${activeTrack.title}": ${startResult.error}',
            );
            try {
              await _player.stop();
            } catch (_) {}
            if (failedAddon != null &&
                failedAddon.isNotEmpty &&
                excludedAddons.add(failedAddon)) {
              continue;
            }
            break;
          }
        }

        final restorePos = _pendingRestorePosition;
        _pendingRestorePosition = null;
        _pendingRestoreTrackId = null;
        _restoredDuration = Duration.zero;
        if (restorePos != null && restorePos > Duration.zero) {
          try {
            await _player.seek(restorePos);
          } catch (_) {}
        }

        if (requestId != _lastRequestId) return;
        _isSwitchingTrack = false;
        _failureStreak = 0;
        DiagnosticLogService.logInfo(
          '[AudioHandler] Opened idx=$index/${_q.length} "${activeTrack.title}" (local=$isLocalFile, addon=${_currentStreamResult?.providerAddonId ?? activeTrack.addonId}, fmt=${_currentStreamResult?.format})',
        );
        _broadcastState();
        return;
      }

      throw Exception(
        lastAttemptError ??
            'All addons failed or stalled for "${track.title}"',
      );
    } catch (e) {
      if (requestId != _lastRequestId) return;
      _isSwitchingTrack = false;
      print('[AudioHandler] Failed to play ${track.title}: $e');
      DiagnosticLogService.logError(
        '[AudioHandler] Failed to play "${track.title}" (idx=$index/${_q.length}, addon=${track.addonId}, streak=${_failureStreak + 1}): $e',
      );
      _failureStreak++;
      if (_failureStreak < 3 && _q.hasNext) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (requestId == _lastRequestId) {
          await skipToNext(resetFailureStreak: false);
        }
      } else {
        _broadcastState();
      }
    }
  }

  Map<String, dynamic> _mediaExtras(Track t) => {
        'title': t.title,
        'artist': t.artist,
        if (t.albumTitle != null && t.albumTitle!.isNotEmpty)
          'album': t.albumTitle,
      };

  // ========== CROSSFADE (DISABLED IN BIT-PERFECT MODE) ==========

  void _cancelGapless() {
    _isPreparingGapless = false;
    _gaplessTrackId = null;
    _gaplessStreamResult = null;
    _gaplessSourcePath = null;
    final gp = _gaplessPlayer;
    _gaplessPlayer = null;
    if (gp != null) {
      gp.dispose().catchError((_) {});
    }
  }

  void _cancelCrossfade() {
    _cancelGapless();
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _isCrossfading = false;
    _isPreparingCrossfade = false;
    final cp = _crossfadePlayer;
    _crossfadePlayer = null;
    if (cp != null) {
      cp.dispose().catchError((_) {});
    }
    if (!kIsWeb && _playerInstance != null) {
      _playerInstance!
          .setVolume((_userVolume * 100.0).clamp(0.0, 100.0))
          .catchError((_) {});
    }
  }

  int _effectiveCrossfadeSeconds(Duration trackDuration) {
    if (_settingsService.smartCrossfade) {
      final nextIndex = _q.hasNext
          ? _q.currentIndex + 1
          : (_loopMode == LoopMode.all && _q.isNotEmpty ? 0 : -1);
      if (nextIndex < 0 || nextIndex >= _q.length) return 0;
      final cur = _q.current;
      final next = _q.tracks[nextIndex];
      final curAlbum = cur?.albumTitle?.trim() ?? '';
      final nextAlbum = next.albumTitle?.trim() ?? '';
      // Preserve gapless continuity on consecutive tracks from the same album.
      if (curAlbum.isNotEmpty && curAlbum == nextAlbum) {
        return 0;
      }
      if (trackDuration.inSeconds < 90) return 2;
      return 6;
    }
    return _settingsService.crossfadeDuration;
  }

  void _maybeStartCrossfade(Duration position) {
    if (kIsWeb) return;
    // Bit-perfect / exclusive mode owns the hardware audio device: crossfade/gapless disabled.
    if (_settingsService.bitPerfectMode) return;
    if (_isCrossfading ||
        _isPreparingCrossfade ||
        _isSwitchingTrack ||
        _isAdvancing) {
      return;
    }
    if (_loopMode == LoopMode.one) return;

    final dur = _playerInstance?.state.playback.duration;
    if (dur == null || dur.inSeconds <= 3) return;
    if (!_q.hasNext && _loopMode != LoopMode.all) return;

    final timeLeft = dur - position;
    final crossfadeSec = _effectiveCrossfadeSeconds(dur);
    if (crossfadeSec > 0 && dur.inSeconds > crossfadeSec + 3) {
      if (timeLeft <= Duration(seconds: crossfadeSec) &&
          timeLeft > const Duration(milliseconds: 200)) {
        _startCrossfade(crossfadeSec, smartMix: _settingsService.smartCrossfade);
      }
      return;
    }

    if (_settingsService.gaplessPlayback &&
        _gaplessPlayer == null &&
        !_isPreparingGapless &&
        timeLeft <= const Duration(milliseconds: 2200) &&
        timeLeft > const Duration(milliseconds: 120)) {
      unawaited(_prepareGaplessNext());
    }
  }

  Future<void> _prepareGaplessNext() async {
    if (_isPreparingGapless ||
        _gaplessPlayer != null ||
        _isCrossfading ||
        _isSwitchingTrack ||
        _settingsService.bitPerfectMode) {
      return;
    }
    final nextIndex = _q.hasNext
        ? _q.currentIndex + 1
        : (_loopMode == LoopMode.all && _q.isNotEmpty ? 0 : -1);
    if (nextIndex < 0 || nextIndex >= _q.length) return;

    final nextTrack = _q.tracks[nextIndex];
    final int sourceRequestId = _lastRequestId;
    _isPreparingGapless = true;

    Player? prewarmed;
    try {
      String? audioUrl;
      bool isLocalFile = false;
      AddonStreamResult? nextStreamResult;

      if (_downloadManager.isDownloaded(nextTrack.id)) {
        final localPath = _downloadManager.getLocalPath(nextTrack.id);
        if (localPath != null && PlatformHelper.fileExists(localPath)) {
          audioUrl = localPath;
          isLocalFile = true;
        }
      }

      if (!isLocalFile) {
        final cachedPath =
            _streamCache.isEnabled ? _streamCache.lookup(nextTrack) : null;
        if (cachedPath != null) {
          audioUrl = cachedPath;
          isLocalFile = true;
        } else {
          final cachedPrefetch = _prefetchCache.remove(nextTrack.id);
          if (cachedPrefetch != null &&
              DateTime.now().difference(cachedPrefetch.fetchedAt) <=
                  _prefetchTtl) {
            nextStreamResult = cachedPrefetch.result;
            audioUrl = nextStreamResult.url;
          } else {
            nextStreamResult = await _addonService.getStreamResult(
              nextTrack.addonTrackId ?? nextTrack.id,
              addonId: nextTrack.addonId,
              isrc: nextTrack.isrc,
              title: nextTrack.title,
              artist: nextTrack.artist,
            );
            audioUrl = nextStreamResult?.url;
          }
        }
      }

      if (sourceRequestId != _lastRequestId ||
          _isSwitchingTrack ||
          _settingsService.bitPerfectMode ||
          audioUrl == null ||
          audioUrl.trim().isEmpty) {
        return;
      }

      final fmt = nextStreamResult?.format?.toLowerCase();
      final manifest = nextStreamResult?.manifest?.toLowerCase();
      if (manifest == 'dash' || fmt == 'dash' || audioUrl.contains('.mpd')) {
        return;
      }

      prewarmed = _createPlayer();
      await _configurePlayer(prewarmed);
      await prewarmed.setVolume((_userVolume * 100.0).clamp(0.0, 100.0));

      final mediaUri = isLocalFile ? Uri.file(audioUrl).toString() : audioUrl;
      final decKey = nextStreamResult?.decryptionKey?.trim();
      final extraHeaders = nextStreamResult?.headers;
      final mediaHeaders = isLocalFile
          ? null
          : <String, String>{
              'User-Agent': 'BeatBoss/1.0 (Flutter)',
              if (extraHeaders != null)
                for (final e in extraHeaders.entries)
                  e.key: e.value.replaceAll(RegExp(r'[\r\n,\x00]'), ''),
            };
      await prewarmed.open(
        Media(
          mediaUri,
          httpHeaders: mediaHeaders,
          demuxerLavfOptions: (decKey != null && decKey.isNotEmpty)
              ? {'decryption_key': decKey}
              : null,
          extras: _mediaExtras(nextTrack),
        ),
        play: false,
      );

      if (sourceRequestId != _lastRequestId ||
          _isSwitchingTrack ||
          _settingsService.bitPerfectMode) {
        await prewarmed.dispose();
        return;
      }

      _gaplessPlayer = prewarmed;
      _gaplessTrackId = nextTrack.id;
      _gaplessStreamResult = nextStreamResult;
      _gaplessSourcePath = audioUrl;
      prewarmed.stream.error.listen((err) {
        if (_gaplessPlayer == prewarmed && _isFatalMpvError(err.message)) {
          DiagnosticLogService.logWarning(
            '[AudioHandler] Discarding failed gapless prewarm for "${nextTrack.title}": ${err.message}',
          );
          _cancelGapless();
        }
      });
      DiagnosticLogService.logInfo(
        '[AudioHandler] Gapless ready for idx=$nextIndex "${nextTrack.title}" (local=$isLocalFile)',
      );
    } catch (e) {
      print('[AudioHandler] Gapless prewarm failed: $e');
      DiagnosticLogService.logError('[AudioHandler] Gapless prewarm failed for "${nextTrack.title}": $e');
      if (prewarmed != null && _gaplessPlayer != prewarmed) {
        prewarmed.dispose().catchError((_) {});
      }
    } finally {
      _isPreparingGapless = false;
    }
  }

  Future<bool> _tryPromoteGapless(Track nextTrack) async {
    final gp = _gaplessPlayer;
    if (gp == null ||
        _gaplessTrackId != nextTrack.id ||
        _settingsService.bitPerfectMode) {
      _cancelGapless();
      return false;
    }
    final outgoing = _playerInstance;
    final nextStreamResult = _gaplessStreamResult;
    final nextPath = _gaplessSourcePath;
    _gaplessPlayer = null;
    _gaplessTrackId = null;
    _gaplessStreamResult = null;
    _gaplessSourcePath = null;

    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();

    // Release the OS media session from the outgoing player BEFORE claiming it
    // on the promoted player (mpv_audio_kit 0.8.3 enforces one owner/process
    // and throws MediaSessionException otherwise; on Android releasing and
    // re-acquiring within 2s keeps audio focus).
    if (outgoing != null) {
      try {
        await outgoing.setMediaSession(null);
      } catch (_) {}
      try {
        await outgoing.stop();
      } catch (_) {}
    }

    _playerInstance = gp;
    _lastRequestId++;
    final int promoteId = _lastRequestId;
    _currentStreamResult = nextStreamResult;
    _resolvedProviderAddonId = nextStreamResult?.providerAddonId;
    _currentSourcePath = nextPath;
    _releaseCacheHandle();

    final activeNext = _mergeStreamMetadata(nextTrack, nextStreamResult);
    if (!identical(activeNext, nextTrack)) {
      _q.updateTrack(_q.currentIndex, activeNext);
    }

    final trackDur = (activeNext.duration != null && activeNext.duration! > 0)
        ? Duration(seconds: activeNext.duration!)
        : Duration.zero;
    _setupPlayerListeners(gp);
    await _updateMediaSession(activeNext, duration: trackDur);
    await gp.play();
    DiagnosticLogService.logInfo(
      '[AudioHandler] Gapless promoted idx=${_q.currentIndex}/${_q.length} "${activeNext.title}"',
    );
    _currentTrackController
        .add(CurrentTrackEvent(track: activeNext, duration: trackDur));
    _homeWidget.update(track: activeNext, isPlaying: true);
    _homeWidget.updateProgress(position: Duration.zero, duration: trackDur);
    _broadcastQueue();
    _broadcastState();
    _maybeTopUp();
    if (_needsArtworkUpgrade(
      activeNext,
      providerAddonId: nextStreamResult?.providerAddonId,
    )) {
      unawaited(_enrichArtworkInBackground(
        promoteId,
        _q.currentIndex,
        activeNext,
        providerAddonId: nextStreamResult?.providerAddonId,
      ));
    }
    if (outgoing != null) {
      outgoing.dispose().catchError((_) {});
    }
    return true;
  }

  Future<void> _startCrossfade(int crossfadeSec, {bool smartMix = false}) async {
    if (_isCrossfading || _isPreparingCrossfade || _isSwitchingTrack) return;
    if (_settingsService.bitPerfectMode) return;
    final nextIndex = _q.hasNext
        ? _q.currentIndex + 1
        : (_loopMode == LoopMode.all && _q.isNotEmpty ? 0 : -1);
    if (nextIndex < 0 || nextIndex >= _q.length) return;

    final nextTrack = _q.tracks[nextIndex];
    final outgoing = _playerInstance;
    if (outgoing == null) return;
    final int sourceRequestId = _lastRequestId;
    _isPreparingCrossfade = true;

    Player? incoming;
    try {
      String? audioUrl;
      bool isLocalFile = false;
      AddonStreamResult? nextStreamResult;

      if (_downloadManager.isDownloaded(nextTrack.id)) {
        final localPath = _downloadManager.getLocalPath(nextTrack.id);
        if (localPath != null && PlatformHelper.fileExists(localPath)) {
          audioUrl = localPath;
          isLocalFile = true;
        }
      }

      if (!isLocalFile && _streamCache.isEnabled) {
        final cachedPath = _streamCache.lookup(nextTrack);
        if (cachedPath != null) {
          audioUrl = cachedPath;
          isLocalFile = true;
        }
      }

      final excludedAddons = <String>{};
      const maxAddonAttempts = 5;
      bool ready = false;

      for (var attempt = 0; attempt < maxAddonAttempts; attempt++) {
        if (!isLocalFile) {
          audioUrl = null;
          nextStreamResult = null;
          final cachedPrefetch =
              attempt == 0 ? _prefetchCache.remove(nextTrack.id) : null;
          if (cachedPrefetch != null &&
              DateTime.now().difference(cachedPrefetch.fetchedAt) <=
                  _prefetchTtl) {
            nextStreamResult = cachedPrefetch.result;
            audioUrl = nextStreamResult.url;
          } else {
            nextStreamResult = await _addonService
                .getStreamResult(
                  nextTrack.addonTrackId ?? nextTrack.id,
                  addonId: nextTrack.addonId,
                  isrc: nextTrack.isrc,
                  title: nextTrack.title,
                  artist: nextTrack.artist,
                  excludeAddonIds: excludedAddons,
                )
                .timeout(const Duration(seconds: 15), onTimeout: () => null);
            audioUrl = nextStreamResult?.url;
          }
        }

        if (sourceRequestId != _lastRequestId ||
            _isSwitchingTrack ||
            _settingsService.bitPerfectMode) {
          return;
        }
        if (audioUrl == null || audioUrl.trim().isEmpty) break;

        final fmt = nextStreamResult?.format?.toLowerCase();
        final manifest = nextStreamResult?.manifest?.toLowerCase();
        if (manifest == 'dash' || fmt == 'dash' || audioUrl.contains('.mpd')) {
          return;
        }

        incoming = _createPlayer();
        await _configurePlayer(incoming);
        await incoming.setVolume(0.0);

        final mediaUri = isLocalFile ? Uri.file(audioUrl).toString() : audioUrl;
        final decKey = nextStreamResult?.decryptionKey?.trim();
        final extraHeaders = nextStreamResult?.headers;
        final mediaHeaders = isLocalFile
            ? null
            : <String, String>{
                'User-Agent': 'BeatBoss/1.0 (Flutter)',
                if (extraHeaders != null)
                  for (final e in extraHeaders.entries)
                    e.key: e.value.replaceAll(RegExp(r'[\r\n,\x00]'), ''),
              };
        await incoming.open(
          Media(
            mediaUri,
            httpHeaders: mediaHeaders,
            demuxerLavfOptions: (decKey != null && decKey.isNotEmpty)
                ? {'decryption_key': decKey}
                : null,
            extras: _mediaExtras(nextTrack),
          ),
          play: true,
        );

        if (sourceRequestId != _lastRequestId ||
            _isSwitchingTrack ||
            _settingsService.bitPerfectMode) {
          await incoming.dispose();
          incoming = null;
          return;
        }

        if (!isLocalFile) {
          final startResult = await _waitForPlayerStart(
            incoming,
            sourceRequestId,
            timeout: const Duration(seconds: 5),
          );
          if (sourceRequestId != _lastRequestId ||
              _isSwitchingTrack ||
              _settingsService.bitPerfectMode) {
            await incoming.dispose();
            incoming = null;
            return;
          }
          if (!startResult.started) {
            final failedAddon =
                nextStreamResult?.providerAddonId ?? nextTrack.addonId;
            DiagnosticLogService.logWarning(
              '[AudioHandler] Crossfade incoming failed/stalled on addon=$failedAddon for "${nextTrack.title}": ${startResult.error}',
            );
            await incoming.dispose().catchError((_) {});
            incoming = null;
            if (failedAddon != null &&
                failedAddon.isNotEmpty &&
                excludedAddons.add(failedAddon)) {
              continue;
            }
            break;
          }
        }

        ready = true;
        break;
      }

      if (!ready || incoming == null || audioUrl == null) {
        return;
      }

      // Immediately detach listeners from `outgoing` and promote `incoming` to
      // `_playerInstance` so `outgoing` reaching EOF can never fire
      // `_handleTrackCompletion` and double-skip track #2 -> #3.
      for (final sub in _subscriptions) {
        sub.cancel();
      }
      _subscriptions.clear();
      try {
        await outgoing.setMediaSession(null);
      } catch (_) {}

      _isCrossfading = true;
      _crossfadePlayer = outgoing;
      _playerInstance = incoming;
      _lastRequestId++;
      final int fadeRequestId = _lastRequestId;

      _q.currentIndex = nextIndex;
      _currentStreamResult = nextStreamResult;
      _resolvedProviderAddonId = nextStreamResult?.providerAddonId;
      _currentSourcePath = audioUrl;
      _releaseCacheHandle();

      final activeNext = _mergeStreamMetadata(nextTrack, nextStreamResult);
      if (!identical(activeNext, nextTrack)) {
        _q.updateTrack(nextIndex, activeNext);
      }

      final trackDur = (activeNext.duration != null && activeNext.duration! > 0)
          ? Duration(seconds: activeNext.duration!)
          : Duration.zero;
      _setupPlayerListeners(incoming);
      await _updateMediaSession(activeNext, duration: trackDur);
      DiagnosticLogService.logInfo(
        '[AudioHandler] Crossfade promoted idx=$nextIndex/${_q.length} "${activeNext.title}" (sec=$crossfadeSec)',
      );
      _currentTrackController
          .add(CurrentTrackEvent(track: activeNext, duration: trackDur));
      _homeWidget.update(
        track: activeNext,
        isPlaying: true,
      );
      _homeWidget.updateProgress(
        position: Duration.zero,
        duration: trackDur,
      );
      _broadcastQueue();
      _broadcastState();
      _maybeTopUp();
      if (_needsArtworkUpgrade(
        activeNext,
        providerAddonId: nextStreamResult?.providerAddonId,
      )) {
        unawaited(_enrichArtworkInBackground(
          fadeRequestId,
          nextIndex,
          activeNext,
          providerAddonId: nextStreamResult?.providerAddonId,
        ));
      }

      final outDur = outgoing.state.playback.duration;
      final outRemainingMs = outDur > outgoing.state.playback.position
          ? (outDur - outgoing.state.playback.position).inMilliseconds
          : crossfadeSec * 1000;
      final totalMs = outRemainingMs.clamp(500, crossfadeSec * 1000);
      final startedAt = DateTime.now();

      _crossfadeTimer?.cancel();
      _crossfadeTimer =
          Timer.periodic(const Duration(milliseconds: 50), (timer) async {
        if (!_isCrossfading ||
            _crossfadePlayer != outgoing ||
            fadeRequestId != _lastRequestId ||
            _settingsService.bitPerfectMode) {
          timer.cancel();
          return;
        }

        final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
        final rawT = (elapsed / totalMs).clamp(0.0, 1.0);
        final t = smartMix ? (rawT * rawT * (3.0 - 2.0 * rawT)) : rawT;

        final outVol = _userVolume * 100.0 * math.cos(t * math.pi / 2);
        final inVol = _userVolume * 100.0 * math.sin(t * math.pi / 2);

        try {
          await outgoing.setVolume(outVol.clamp(0.0, 100.0));
          await incoming!.setVolume(inVol.clamp(0.0, 100.0));
        } catch (_) {}

        if (t >= 1.0) {
          timer.cancel();
          _crossfadeTimer = null;
          _isCrossfading = false;
          _crossfadePlayer = null;
          await incoming!
              .setVolume((_userVolume * 100.0).clamp(0.0, 100.0))
              .catchError((_) {});
          try {
            await outgoing.stop();
            await outgoing.dispose();
          } catch (_) {}
        }
      });
    } catch (e) {
      print('[AudioHandler] Crossfade failed: $e');
      DiagnosticLogService.logError('[AudioHandler] Crossfade failed for "${nextTrack.title}": $e');
      _isCrossfading = false;
      _crossfadeTimer?.cancel();
      _crossfadeTimer = null;
      if (_crossfadePlayer == outgoing) {
        _crossfadePlayer = null;
      }
      if (incoming != null && _playerInstance != incoming) {
        incoming.dispose().catchError((_) {});
      }
      if (_playerInstance == outgoing) {
        outgoing
            .setVolume((_userVolume * 100.0).clamp(0.0, 100.0))
            .catchError((_) {});
      }
    } finally {
      _isPreparingCrossfade = false;
    }
  }

  // ========== QUEUE OPERATIONS ==========

  Future<void> skipToQueueItem(int index) async {
    _failureStreak = 0;
    await _playQueueItem(index);
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _q.length) return;
    final wasCurrent = _q.removeAt(index);
    _broadcastQueue();
    if (wasCurrent) {
      if (_q.isEmpty) {
        await stop();
      } else {
        if (_q.currentIndex >= _q.length) _q.currentIndex = 0;
        await _playQueueItem(_q.currentIndex);
      }
    }
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    _q.reorder(oldIndex, newIndex);
    _broadcastQueue();
    _broadcastState();
  }

  Future<void> insertNext(Track track) async {
    if (_q.isEmpty) {
      await setRequestQueue([track]);
      return;
    }
    _q.insertNext(track);
    _broadcastQueue();
  }

  Future<void> addTrackToQueue(Track track) async {
    if (_q.isEmpty) {
      await setRequestQueue([track]);
      return;
    }
    _q.addToEnd(track);
    _broadcastQueue();
  }

  void _startPositionPolling() {
    if (!kIsWeb) return;
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (_isDashActive) {
        final pos = DashService.getPosition();
        final dur = DashService.getDuration();
        final posDur = Duration(seconds: pos.toInt());
        _positionController.add(posDur);
        if (dur > 0 && pos >= dur - 0.5) {
          timer.cancel();
          skipToNext();
        }
      } else {
        _broadcastState();
      }
    });
  }

  void _stopPositionPolling() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  Future<void> dispose() async {
    if (_isCrossfading || _isPreparingCrossfade || _crossfadePlayer != null) {
      _cancelCrossfade();
    }
    await _stopDashProxy();
    _settingsService.removeListener(_onSettingsChanged);
    _prefetchedHandle?.cancel();
    _prefetchedHandle = null;
    _prefetchedHandleTrackId = null;
    _releaseCacheHandle();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _detachPcmTap();
    _detachFftTap();
    if (_playerInstance != null) {
      await _playerInstance!.dispose();
      _playerInstance = null;
    }
    await _pcmController.close();
    await _fftController.close();
    await _playbackController.close();
    await _currentTrackController.close();
    await _queueController.close();
    await _positionController.close();
  }
}
