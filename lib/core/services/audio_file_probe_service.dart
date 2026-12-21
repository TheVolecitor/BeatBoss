import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../utils/platform_helper.dart';
import 'mpv_kit_bridge.dart' hide Track;

import '../models/models.dart';

/// On-demand technical properties probed directly from the audio file/stream
/// and live `mpv_audio_kit` decoder + hardware output pipeline.
class AudioFileStats {
  final String title;
  final String artist;
  final String? album;
  final String? filename;
  final String sourceKind;
  final String? codec;
  final String? decoder;
  final String? container;
  final int? bitrateBps;
  final int? sampleRateHz;
  final String? bitDepth;
  final String? channels;
  final Duration? duration;
  final int? fileSizeBytes;

  // Live output / DAC / audio path fields (from activePlayer.state)
  final String? outputDriver;
  final String? outputDevice;
  final int? outputSampleRateHz;
  final String? outputBitDepth;
  final String? outputChannels;
  final bool? exclusiveMode;
  final String? passthrough;
  final String? dspSummary;
  final bool isBitPerfectPath;

  const AudioFileStats({
    required this.title,
    required this.artist,
    this.album,
    this.filename,
    required this.sourceKind,
    this.codec,
    this.decoder,
    this.container,
    this.bitrateBps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels,
    this.duration,
    this.fileSizeBytes,
    this.outputDriver,
    this.outputDevice,
    this.outputSampleRateHz,
    this.outputBitDepth,
    this.outputChannels,
    this.exclusiveMode,
    this.passthrough,
    this.dspSummary,
    this.isBitPerfectPath = false,
  });
}

/// Inspects the live `mpv_audio_kit` player (for source + decoder + output/DAC
/// path) or probes an inactive file/stream with a muted `Player`.
class AudioFileProbeService {
  static final Map<String, AudioFileStats> _cache = {};

  static Future<AudioFileStats> probe({
    required Track track,
    required String? sourcePath,
    required String? localDownloadPath,
    required String? streamCachePath,
    Duration? fallbackDuration,
    Player? activePlayer,
  }) async {
    final effectivePath = (localDownloadPath != null &&
            localDownloadPath.isNotEmpty)
        ? localDownloadPath
        : (streamCachePath != null && streamCachePath.isNotEmpty)
            ? streamCachePath
            : sourcePath;

    final sourceKind = (localDownloadPath != null &&
            localDownloadPath.isNotEmpty)
        ? 'Downloaded File'
        : (streamCachePath != null && streamCachePath.isNotEmpty)
            ? 'Cached Stream'
            : (effectivePath != null && effectivePath.startsWith('http'))
                ? 'Remote Stream'
                : (effectivePath != null && effectivePath.isNotEmpty)
                    ? 'Local File'
                    : 'Unknown';

    if (activePlayer == null && effectivePath != null) {
      final cached = _cache[effectivePath];
      if (cached != null) return cached;
    }

    int? fileSizeBytes;
    if (!kIsWeb && effectivePath != null && !effectivePath.startsWith('http')) {
      try {
        if (PlatformHelper.fileExists(effectivePath)) {
          fileSizeBytes = PlatformHelper.fileSize(effectivePath);
        }
      } catch (_) {}
    }

    String? filename = _extractFilename(effectivePath);
    if (!kIsWeb &&
        effectivePath != null &&
        effectivePath.startsWith('http') &&
        filename == null) {
      final remoteMeta = await _probeRemoteHeaders(effectivePath);
      filename = remoteMeta.$1;
      fileSizeBytes ??= remoteMeta.$2;
    }

    String? metaTitle;
    String? metaArtist;
    String? metaAlbum;

    String? codec;
    String? decoder;
    String? container;
    int? bitrateBps;
    int? sampleRateHz;
    String? bitDepth;
    String? channels;
    Duration? duration = fallbackDuration;

    String? outputDriver;
    String? outputDevice;
    int? outputSampleRateHz;
    String? outputBitDepth;
    String? outputChannels;
    bool? exclusiveMode;
    String? passthrough;
    String? dspSummary;
    bool isBitPerfectPath = false;

    if (!kIsWeb && activePlayer != null) {
      try {
        final state = activePlayer.state;
        final src = state.file.audioParams;
        final out = state.output.audioOutParams;
        final meta = state.file.metadata;

        metaTitle = _nonEmpty(meta['title'] ?? meta['TITLE']);
        metaArtist = _nonEmpty(
          meta['artist'] ??
              meta['ARTIST'] ??
              meta['album_artist'] ??
              meta['ALBUM_ARTIST'],
        );
        metaAlbum = _nonEmpty(meta['album'] ?? meta['ALBUM']);

        if (state.playback.duration > Duration.zero) {
          duration = state.playback.duration;
        }
        if (state.file.audioBitrate != null && state.file.audioBitrate! > 0) {
          bitrateBps = state.file.audioBitrate!.round();
        }

        codec = _nonEmpty(src.codecName)?.toUpperCase() ??
            _nonEmpty(src.codec)?.toUpperCase();
        decoder = _nonEmpty(src.codec) ?? _nonEmpty(src.codecName);
        sampleRateHz = (src.sampleRate != null && src.sampleRate! > 0)
            ? src.sampleRate
            : null;
        bitDepth = _formatToBitDepth(src.format?.name);
        channels = _nonEmpty(src.hrChannels);
        container = _nonEmpty(state.file.fileFormat)?.toUpperCase();

        codec ??= _nonEmpty(
                await activePlayer.getRawProperty('audio-codec-name'))
            ?.toUpperCase();
        decoder ??=
            _nonEmpty(await activePlayer.getRawProperty('audio-codec'));
        container ??= _nonEmpty(
                await activePlayer.getRawProperty('file-format'))
            ?.toUpperCase();
        if (fileSizeBytes == null) {
          final rawSize = int.tryParse(
              await activePlayer.getRawProperty('file-size') ?? '');
          if (rawSize != null && rawSize > 0) fileSizeBytes = rawSize;
        }

        // Hardware output / DAC / passthrough path
        outputDriver = _nonEmpty(
              await activePlayer.getRawProperty('current-ao'),
            ) ??
            _nonEmpty(state.settings.audioDriver);
        final devDesc = state.output.audioDevice.description.trim();
        final devName = state.output.audioDevice.name.trim();
        outputDevice = devDesc.isNotEmpty
            ? devDesc
            : (devName.isNotEmpty ? devName : 'System Default');

        outputSampleRateHz = (out.sampleRate != null && out.sampleRate! > 0)
            ? out.sampleRate
            : null;
        outputBitDepth = _formatToBitDepth(out.format?.name);
        outputChannels = _nonEmpty(out.hrChannels);

        exclusiveMode = state.settings.audioExclusive;
        passthrough = state.settings.audioSpdif.isNotEmpty
            ? 'S/PDIF Bitstream (${state.settings.audioSpdif.map((e) => e.name.toUpperCase()).join(', ')})'
            : 'PCM (Decoded)';

        final activeEffects =
            state.settings.audioEffects.where((e) => e.enabled).toList();
        dspSummary = activeEffects.isEmpty
            ? 'Bypassed (Direct)'
            : '${activeEffects.length} filter(s) active';

        isBitPerfectPath = state.settings.audioExclusive &&
            activeEffects.isEmpty &&
            sampleRateHz != null &&
            outputSampleRateHz != null &&
            sampleRateHz == outputSampleRateHz &&
            (bitDepth == null ||
                outputBitDepth == null ||
                bitDepth == outputBitDepth);
      } catch (e) {
        debugPrint('[AudioProbe] Live player inspection error: $e');
      }
    } else if (!kIsWeb && effectivePath != null && effectivePath.isNotEmpty) {
      Player? probePlayer;
      try {
        probePlayer = Player(
          configuration: const PlayerConfiguration(
            autoPlay: false,
            logLevel: LogLevel.error,
            resumePlayback: false,
          ),
        );

        await probePlayer.setAudioDriver('null');
        await probePlayer.setAudioNullUntimed(true);
        await probePlayer.open(Media(effectivePath), play: false);

        final deadline = DateTime.now().add(const Duration(seconds: 6));
        while (DateTime.now().isBefore(deadline)) {
          final state = probePlayer.state;
          if (state.playback.duration > Duration.zero) {
            duration = state.playback.duration;
          }
          if (state.file.audioBitrate != null && state.file.audioBitrate! > 0) {
            bitrateBps = state.file.audioBitrate!.round();
          }
          if (state.file.audioParams.sampleRate != null &&
              state.file.audioParams.sampleRate! > 0) {
            sampleRateHz = state.file.audioParams.sampleRate;
          }
          bitDepth ??= _formatToBitDepth(state.file.audioParams.format?.name);
          channels ??= _nonEmpty(state.file.audioParams.hrChannels);
          decoder ??= _nonEmpty(state.file.audioParams.codec);

          final c =
              _nonEmpty(await probePlayer.getRawProperty('audio-codec-name'));
          if (c != null) codec = c.toUpperCase();

          if (codec != null && sampleRateHz != null) {
            break;
          }
          await Future.delayed(const Duration(milliseconds: 120));
        }

        codec ??= _nonEmpty(
                await probePlayer.getRawProperty('audio-codec-name'))
            ?.toUpperCase();
        decoder ??=
            _nonEmpty(await probePlayer.getRawProperty('audio-codec'));
        container ??= _nonEmpty(
                await probePlayer.getRawProperty('file-format'))
            ?.toUpperCase();
        if (bitrateBps == null) {
          final rawBr = double.tryParse(
              await probePlayer.getRawProperty('audio-bitrate') ?? '');
          if (rawBr != null && rawBr > 0) bitrateBps = rawBr.round();
        }
        if (fileSizeBytes == null) {
          final rawSize = int.tryParse(
              await probePlayer.getRawProperty('file-size') ?? '');
          if (rawSize != null && rawSize > 0) fileSizeBytes = rawSize;
        }
        sampleRateHz ??= int.tryParse(
            await probePlayer.getRawProperty('audio-params/samplerate') ?? '');
        bitDepth ??= _formatToBitDepth(
            _nonEmpty(await probePlayer.getRawProperty('audio-params/format')));
        channels ??= _nonEmpty(
            await probePlayer.getRawProperty('audio-params/hr-channels'));
        final finalMeta = probePlayer.state.file.metadata;
        metaTitle ??= _nonEmpty(finalMeta['title'] ?? finalMeta['TITLE']);
        metaArtist ??= _nonEmpty(
          finalMeta['artist'] ??
              finalMeta['ARTIST'] ??
              finalMeta['album_artist'] ??
              finalMeta['ALBUM_ARTIST'],
        );
        metaAlbum ??= _nonEmpty(finalMeta['album'] ?? finalMeta['ALBUM']);
      } catch (e) {
        debugPrint('[AudioProbe] Failed to probe $effectivePath: $e');
      } finally {
        await probePlayer?.dispose();
      }
    }

    container ??= _inferContainerFromFilename(filename);

    if (fileSizeBytes != null &&
        fileSizeBytes > 0 &&
        duration != null &&
        duration.inMilliseconds > 0) {
      bitrateBps =
          ((fileSizeBytes * 8 * 1000) / duration.inMilliseconds).round();
    }

    final resolvedTitle = metaTitle ?? track.title;
    final resolvedArtist = metaArtist ?? track.artist;
    final resolvedAlbum = metaAlbum ??
        ((track.albumTitle != null && track.albumTitle!.isNotEmpty)
            ? track.albumTitle
            : null);

    final stats = AudioFileStats(
      title: resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      filename: filename,
      sourceKind: sourceKind,
      codec: codec,
      decoder: decoder,
      container: container,
      bitrateBps: bitrateBps,
      sampleRateHz: sampleRateHz,
      bitDepth: bitDepth,
      channels: channels,
      duration: duration,
      fileSizeBytes: fileSizeBytes,
      outputDriver: outputDriver,
      outputDevice: outputDevice,
      outputSampleRateHz: outputSampleRateHz,
      outputBitDepth: outputBitDepth,
      outputChannels: outputChannels,
      exclusiveMode: exclusiveMode,
      passthrough: passthrough,
      dspSummary: dspSummary,
      isBitPerfectPath: isBitPerfectPath,
    );

    if (activePlayer == null &&
        effectivePath != null &&
        (codec != null || sampleRateHz != null)) {
      if (_cache.length >= 30) {
        _cache.remove(_cache.keys.first);
      }
      _cache[effectivePath] = stats;
    }

    return stats;
  }

  static String? _nonEmpty(String? v) {
    if (v == null) return null;
    final trimmed = v.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static const _audioExtensions = {
    'flac', 'mp3', 'm4a', 'aac', 'opus', 'ogg', 'wav',
    'alac', 'aiff', 'aif', 'wv', 'dsf', 'dff', 'mp4', 'webm',
  };

  static bool _hasAudioExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return false;
    return _audioExtensions.contains(name.substring(dot + 1).toLowerCase());
  }

  static Future<(String?, int?)> _probeRemoteHeaders(String url) async {
    if (kIsWeb) return (null, null);
    try {
      final resp = await http.get(
        Uri.parse(url),
        headers: const {
          'User-Agent': 'BeatBoss/1.0 (Flutter)',
          'Range': 'bytes=0-0',
        },
      ).timeout(const Duration(seconds: 4));

      String? name;
      final cd = resp.headers['content-disposition'];
      if (cd != null) {
        final starMatch = RegExp(
          r"filename\*\s*=\s*(?:UTF-8''|utf-8'')?([^;\r\n]+)",
        ).firstMatch(cd);
        if (starMatch != null) {
          name = Uri.decodeComponent(starMatch.group(1)!.trim().replaceAll('"', ''));
        } else {
          final plainMatch = RegExp(
            r'filename\s*=\s*"?([^";\r\n]+)"?',
            caseSensitive: false,
          ).firstMatch(cd);
          if (plainMatch != null) {
            name = Uri.decodeComponent(plainMatch.group(1)!.trim());
          }
        }
      }

      if ((name == null || name.isEmpty) && resp.request?.url != null) {
        name = _extractFilename(resp.request!.url.toString());
      }

      int? size;
      final cr = resp.headers['content-range'];
      if (cr != null) {
        final slash = cr.lastIndexOf('/');
        if (slash >= 0) {
          size = int.tryParse(cr.substring(slash + 1).trim());
        }
      }
      final cl = int.tryParse(resp.headers['content-length'] ?? '');
      if (size == null && cl != null && cl > 1) {
        size = cl;
      }

      return (name != null && name.isNotEmpty ? name : null, size);
    } catch (_) {
      return (null, null);
    }
  }

  static String? _extractFilename(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http')) {
      final uri = Uri.tryParse(path);
      if (uri != null) {
        final qName = uri.queryParameters['filename'];
        if (qName != null && qName.trim().isNotEmpty) {
          return Uri.decodeComponent(qName.trim());
        }
        if (uri.pathSegments.isNotEmpty) {
          final last = Uri.decodeComponent(uri.pathSegments.last.trim());
          if (last.isNotEmpty && _hasAudioExtension(last)) return last;
        }
      }
      return null;
    }
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  static String? _inferContainerFromFilename(String? filename) {
    if (filename == null) return null;
    final dot = filename.lastIndexOf('.');
    if (dot < 0 || dot == filename.length - 1) return null;
    return filename.substring(dot + 1).toUpperCase();
  }

  static String? _formatToBitDepth(String? fmt) {
    if (fmt == null) return null;
    switch (fmt.toLowerCase()) {
      case 'u8':
      case 'u8p':
        return '8-bit';
      case 's16':
      case 's16p':
        return '16-bit';
      case 's24':
      case 's24p':
        return '24-bit';
      case 's32':
      case 's32p':
        return '32-bit';
      case 'float':
      case 'floatp':
      case 'flt':
      case 'fltp':
        return '32-bit float';
      case 'double':
      case 'doublep':
      case 'dbl':
      case 'dblp':
        return '64-bit float';
      default:
        return fmt;
    }
  }
}
