import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Web implementation / stub of `mpv_audio_kit` backed by HTML5 `<audio>`
/// so `flutter build web` / `flutter run -d chrome` compiles without `dart:ffi`.
class MpvAudioKit {
  static void ensureInitialized() {}
  static Future<Set<Spdif>> passthroughCodecs() async => const {};
}

enum LogLevel { none, fatal, error, warn, info, v, debug, trace }

enum Cache { auto, yes, no }

enum EqualizerWidthType { h, o, q, s, k }

enum MpvEndFileReason { eof, stop, quit, error, redirect, unknown }

enum MediaAction {
  play,
  pause,
  playPause,
  stop,
  next,
  previous,
  fastForward,
  rewind,
  seek,
}

class DemuxerSettings {
  final int? maxBytes;
  final int? maxBackBytes;
  const DemuxerSettings({this.maxBytes, this.maxBackBytes});
}

class PlayerError {
  final String message;
  const PlayerError([this.message = '']);
}

class CacheSettings {
  final Cache mode;
  final bool onDisk;
  const CacheSettings({this.mode = Cache.auto, this.onDisk = false});
}

class PlayerConfiguration {
  final bool autoPlay;
  final LogLevel logLevel;
  final bool resumePlayback;
  final bool forceSeekable;
  const PlayerConfiguration({
    this.autoPlay = true,
    this.logLevel = LogLevel.warn,
    this.resumePlayback = false,
    this.forceSeekable = false,
  });
}

class Media {
  final String uri;
  final Map<String, String>? httpHeaders;
  final Map<String, dynamic>? extras;
  final Map<String, String>? demuxerLavfOptions;
  const Media(
    this.uri, {
    this.httpHeaders,
    this.extras,
    this.demuxerLavfOptions,
  });
}

class Track {
  const Track();
}

class SampleFormat {
  final String name;
  const SampleFormat(this.name);
}

enum SpdifMode { none, auto }

enum Spdif { ac3, eac3, dts, dtsHd, trueHd }

class AudioEffect {
  final bool enabled;
  const AudioEffect({this.enabled = true});
}

class EqualizerEffect extends AudioEffect {
  final double frequency;
  final double gain;
  final double width;
  final EqualizerWidthType widthType;
  const EqualizerEffect({
    super.enabled = true,
    required this.frequency,
    required this.gain,
    this.width = 1.4,
    this.widthType = EqualizerWidthType.q,
  });
}

class LoudnormEffect extends AudioEffect {
  final double i;
  final double lra;
  final double tp;
  const LoudnormEffect({
    super.enabled = true,
    this.i = -24.0,
    this.lra = 7.0,
    this.tp = -2.0,
  });
}

class RawAudioEffect extends AudioEffect {
  final String entry;
  const RawAudioEffect(this.entry, {super.enabled = true});
}

class AlimiterEffect extends AudioEffect {
  final double limit;
  const AlimiterEffect({super.enabled = true, this.limit = 1.0});
}

class ExtrastereoEffect extends AudioEffect {
  final double m;
  final bool c;
  const ExtrastereoEffect({super.enabled = true, this.m = 2.5, this.c = true});
}

class CrossfeedEffect extends AudioEffect {
  final double strength;
  const CrossfeedEffect({super.enabled = true, this.strength = 0.2});
}

class TrebleEffect extends AudioEffect {
  final double frequency;
  final double gain;
  const TrebleEffect({
    super.enabled = true,
    this.frequency = 3000.0,
    this.gain = 0.0,
  });
}

sealed class MediaSessionArtwork {
  const MediaSessionArtwork();
  static const MediaSessionArtwork embedded = _EmbeddedArtwork();
  static MediaSessionArtwork uri(Uri uri) => _UriArtwork(uri);
}

class _EmbeddedArtwork extends MediaSessionArtwork {
  const _EmbeddedArtwork();
}

class _UriArtwork extends MediaSessionArtwork {
  final Uri uri;
  const _UriArtwork(this.uri);
}

class MediaSession {
  final String? title;
  final String? artist;
  final String? album;
  final MediaSessionArtwork? artwork;
  final Duration? duration;
  final Set<MediaAction>? actions;
  final Duration? fastForwardInterval;
  final Duration? rewindInterval;
  final bool? autoApplyPlaylistNavigation;
  final String? appName;
  final String? desktopEntry;
  const MediaSession({
    this.title,
    this.artist,
    this.album,
    this.artwork,
    this.duration,
    this.actions,
    this.fastForwardInterval,
    this.rewindInterval,
    this.autoApplyPlaylistNavigation,
    this.appName,
    this.desktopEntry,
  });
}

sealed class MediaSessionCommand {
  const MediaSessionCommand();
}

class MediaSessionCommandNext extends MediaSessionCommand {
  const MediaSessionCommandNext();
}

class MediaSessionCommandPrevious extends MediaSessionCommand {
  const MediaSessionCommandPrevious();
}

class MediaSessionCommandStop extends MediaSessionCommand {
  const MediaSessionCommandStop();
}

class PcmFrame {
  final Float32List samples;
  final Duration timestamp;
  final int sampleRate;
  final int channels;
  const PcmFrame({
    required this.samples,
    required this.timestamp,
    required this.sampleRate,
    required this.channels,
  });
}

class FftFrame {
  final Float32List bins;
  final Float32List bands;
  final Duration timestamp;
  final int sampleRate;
  final double bandLowHz;
  final double bandHighHz;
  const FftFrame({
    required this.bins,
    required this.bands,
    required this.timestamp,
    required this.sampleRate,
    required this.bandLowHz,
    required this.bandHighHz,
  });
}

class AudioParams {
  final SampleFormat? format;
  final int? sampleRate;
  final int? channelCount;
  final String? channels;
  final String? hrChannels;
  final String? codec;
  final String? codecName;
  const AudioParams({
    this.format,
    this.sampleRate,
    this.channelCount,
    this.channels,
    this.hrChannels,
    this.codec,
    this.codecName,
  });
}

class MpvTrack {
  final String? id;
  final String? codec;
  final String? title;
  const MpvTrack({this.id, this.codec, this.title});
}

class Device {
  final String name;
  final String description;
  const Device({required this.name, required this.description});
}

class MpvFileEndedEvent {
  final MpvEndFileReason reason;
  final String? error;
  const MpvFileEndedEvent({this.reason = MpvEndFileReason.eof, this.error});
}

class MpvLogEntry {
  final String prefix;
  final String level;
  final String text;
  const MpvLogEntry({this.prefix = '', this.level = '', this.text = ''});
}

class PlayerState {
  bool playing = false;
  bool playWhenReady = false;
  bool buffering = false;
  bool completed = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Duration buffer = Duration.zero;
  double volume = 100.0;
  double rate = 1.0;
  AudioParams audioParams = const AudioParams();
  AudioParams audioOutParams = const AudioParams();
  double? audioBitrate;
  String? audioDriver;
  Device audioDevice = const Device(name: 'auto', description: 'Auto');
  List<Device> audioDevices = const [];
  MpvTrack? track;
  String? fileFormat;
  bool audioExclusive = false;
  List<SpdifMode> audioSpdif = const [];
  Map<String, String> metadata = const {};
  List<AudioEffect> audioEffects = const [];
  bool? bitPerfect;

  PlayerState get playback => this;
  PlayerState get network => this;
  PlayerState get file => this;
  PlayerState get output => this;
  PlayerState get settings => this;
}

class PlayerStream {
  final _playing = StreamController<bool>.broadcast();
  final _playWhenReady = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _buffer = StreamController<Duration>.broadcast();
  final _error = StreamController<PlayerError>.broadcast();
  final _endFile = StreamController<MpvFileEndedEvent>.broadcast();
  final _pcm = StreamController<PcmFrame>.broadcast();
  final _fft = StreamController<FftFrame>.broadcast();
  final _audioParams = StreamController<AudioParams>.broadcast();
  final _audioDevices = StreamController<List<Device>>.broadcast();
  final _mediaSessionCommands =
      StreamController<MediaSessionCommand>.broadcast();

  Stream<bool> get playing => _playing.stream;
  Stream<bool> get playWhenReady => _playWhenReady.stream;
  Stream<bool> get buffering => _buffering.stream;
  Stream<bool> get completed => _completed.stream;
  Stream<Duration> get position => _position.stream;
  Stream<Duration> get duration => _duration.stream;
  Stream<Duration> get buffer => _buffer.stream;
  Stream<PlayerError> get error => _error.stream;
  Stream<MpvFileEndedEvent> get endFile => _endFile.stream;
  Stream<PcmFrame> get pcm => _pcm.stream;
  Stream<FftFrame> get fft => _fft.stream;
  Stream<AudioParams> get audioParams => _audioParams.stream;
  Stream<List<Device>> get audioDevices => _audioDevices.stream;
  Stream<MediaSessionCommand> get mediaSessionCommands =>
      _mediaSessionCommands.stream;

  Future<void> close() async {
    await Future.wait([
      _playing.close(),
      _playWhenReady.close(),
      _buffering.close(),
      _completed.close(),
      _position.close(),
      _duration.close(),
      _buffer.close(),
      _error.close(),
      _endFile.close(),
      _pcm.close(),
      _audioParams.close(),
      _audioDevices.close(),
      _mediaSessionCommands.close(),
    ]);
  }
}

class Player {
  final PlayerConfiguration configuration;
  final PlayerState state = PlayerState();
  final PlayerStream stream = PlayerStream();
  web.HTMLAudioElement? _audio;

  Player({this.configuration = const PlayerConfiguration()}) {
    final el = web.HTMLAudioElement();
    el.preload = 'auto';
    el.onPlay.listen((_) {
      state.playing = true;
      state.playWhenReady = true;
      state.completed = false;
      stream._playing.add(true);
      stream._playWhenReady.add(true);
    });
    el.onPause.listen((_) {
      state.playing = false;
      state.playWhenReady = false;
      stream._playing.add(false);
      stream._playWhenReady.add(false);
    });
    el.onTimeUpdate.listen((_) {
      final secs = el.currentTime;
      if (secs.isFinite) {
        final pos = Duration(milliseconds: (secs * 1000).round());
        state.position = pos;
        stream._position.add(pos);
      }
    });
    el.onDurationChange.listen((_) {
      final secs = el.duration;
      if (secs.isFinite && secs > 0) {
        final dur = Duration(milliseconds: (secs * 1000).round());
        state.duration = dur;
        stream._duration.add(dur);
      }
    });
    el.onWaiting.listen((_) {
      state.buffering = true;
      stream._buffering.add(true);
    });
    el.onCanPlay.listen((_) {
      state.buffering = false;
      stream._buffering.add(false);
    });
    el.onEnded.listen((_) {
      state.playing = false;
      state.playWhenReady = false;
      state.completed = true;
      stream._playing.add(false);
      stream._completed.add(true);
      stream._endFile.add(const MpvFileEndedEvent(reason: MpvEndFileReason.eof));
    });
    el.onError.listen((_) {
      stream._error.add(const PlayerError('Web audio playback error'));
    });
    _audio = el;
  }

  Future<void> open(Media media, {bool play = true}) async {
    final el = _audio;
    if (el == null) return;
    state.position = Duration.zero;
    state.duration = Duration.zero;
    state.completed = false;
    el.src = media.uri;
    el.load();
    if (play) {
      await this.play();
    }
  }

  Future<void> play() async {
    try {
      await _audio?.play().toDart;
    } catch (e) {
      stream._error.add(PlayerError(e.toString()));
    }
  }

  Future<void> pause() async {
    _audio?.pause();
  }

  Future<void> stop() async {
    final el = _audio;
    if (el == null) return;
    el.pause();
    el.currentTime = 0;
    state.playing = false;
    state.playWhenReady = false;
    stream._playing.add(false);
    stream._playWhenReady.add(false);
  }

  Future<void> seek(Duration position) async {
    final el = _audio;
    if (el == null) return;
    el.currentTime = position.inMilliseconds / 1000.0;
    state.position = position;
    stream._position.add(position);
  }

  Future<void> setVolume(double volume) async {
    state.volume = volume;
    final el = _audio;
    if (el != null) {
      el.volume = (volume / 100.0).clamp(0.0, 1.0);
    }
  }

  Future<void> setRate(double rate) async {
    state.rate = rate;
    final el = _audio;
    if (el != null) {
      el.playbackRate = rate;
    }
  }

  Future<void> setAudioEffects(List<AudioEffect> effects) async {
    state.audioEffects = effects;
  }

  Future<void> setMediaSession(MediaSession? session) async {}

  Future<void> setCache(CacheSettings settings) async {}

  Future<void> setDemuxer(DemuxerSettings settings) async {}

  Future<void> setNetworkTimeout(Duration timeout) async {}

  Future<void> setAudioExclusive(bool exclusive) async {}

  Future<void> setAudioSpdif(Set<Spdif> codecs) async {}

  Future<void> setProperty(String name, String value) async {}

  Future<String?> getRawProperty(String name) async => null;

  Future<void> setAudioDevice(Device device) async {}

  Future<void> setAudioDriver(String driver) async {}

  Future<void> setAudioNullUntimed(bool untimed) async {}

  Future<void> setLogHandler(void Function(MpvLogEntry)? handler) async {}

  Future<void> dispose() async {
    _audio?.pause();
    _audio?.src = '';
    _audio = null;
    await stream.close();
  }
}
