import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;

import '../models/models.dart';

/// On-demand technical properties probed directly from the audio file/stream.
class AudioFileStats {
  final String title;
  final String artist;
  final String? album;
  final String? filename;
  final String sourceKind;
  final String? codec;
  final String? container;
  final int? bitrateBps;
  final int? sampleRateHz;
  final String? bitDepth;
  final String? channels;
  final Duration? duration;
  final int? fileSizeBytes;

  const AudioFileStats({
    required this.title,
    required this.artist,
    this.album,
    this.filename,
    required this.sourceKind,
    this.codec,
    this.container,
    this.bitrateBps,
    this.sampleRateHz,
    this.bitDepth,
    this.channels,
    this.duration,
    this.fileSizeBytes,
  });
}

/// Probes the active audio file/stream on demand using a muted, audio-less
/// `media_kit` (`libmpv`) instance so only file/stream headers are inspected.
class AudioFileProbeService {
  static final Map<String, AudioFileStats> _cache = {};

  static Future<AudioFileStats> probe({
    required Track track,
    required String? sourcePath,
    required String? localDownloadPath,
    required String? streamCachePath,
    Duration? fallbackDuration,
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
            ? 'Cached File'
            : (effectivePath != null && effectivePath.startsWith('http')
                ? 'Network Stream'
                : 'Local File');

    final cacheKey = '${track.id}|${effectivePath ?? ''}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final filename = _extractFilename(effectivePath);
    int? fileSizeBytes;
    if (!kIsWeb && effectivePath != null && !effectivePath.startsWith('http')) {
      try {
        final fsPath = effectivePath.startsWith('file://')
            ? Uri.parse(effectivePath).toFilePath()
            : effectivePath;
        final f = File(fsPath);
        if (await f.exists()) {
          fileSizeBytes = await f.length();
        }
      } catch (_) {}
    }

    String? codec;
    String? container;
    int? bitrateBps;
    int? sampleRateHz;
    String? bitDepth;
    String? channels;
    Duration? duration = fallbackDuration;

    if (!kIsWeb && effectivePath != null && effectivePath.isNotEmpty) {
      Player? probePlayer;
      try {
        probePlayer = Player(
          configuration: const PlayerConfiguration(
            vo: null,
            logLevel: MPVLogLevel.error,
          ),
        );
        final platform = probePlayer.platform;
        if (platform is NativePlayer) {
          await platform.setProperty('ao', 'null');
          await platform.setProperty('vid', 'no');
          await platform.setProperty('audio-display', 'no');
        }

        final mediaUri = effectivePath.startsWith('http') ||
                effectivePath.startsWith('file://')
            ? effectivePath
            : Uri.file(effectivePath).toString();

        final readyCompleter = Completer<void>();
        final sub = probePlayer.stream.audioParams.listen((params) {
          if (params.sampleRate != null && !readyCompleter.isCompleted) {
            readyCompleter.complete();
          }
        });

        await probePlayer.open(Media(mediaUri), play: false);
        await readyCompleter.future.timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
        await sub.cancel();

        final state = probePlayer.state;
        sampleRateHz = state.audioParams.sampleRate;
        channels = state.audioParams.hrChannels ??
            (state.audioParams.channelCount != null
                ? '${state.audioParams.channelCount} ch'
                : null);
        bitDepth = _formatToBitDepth(state.audioParams.format);
        if (state.audioBitrate != null && state.audioBitrate! > 0) {
          bitrateBps = state.audioBitrate!.round();
        }
        if (state.duration > Duration.zero) {
          duration = state.duration;
        }

        if (platform is NativePlayer) {
          codec = _nonEmpty(await platform.getProperty('audio-codec-name'));
          container = _nonEmpty(await platform.getProperty('file-format'));
          if (bitrateBps == null) {
            final rawBr =
                double.tryParse(await platform.getProperty('audio-bitrate'));
            if (rawBr != null && rawBr > 0) bitrateBps = rawBr.round();
          }
          if (fileSizeBytes == null) {
            final rawSize =
                int.tryParse(await platform.getProperty('file-size'));
            if (rawSize != null && rawSize > 0) fileSizeBytes = rawSize;
          }
          sampleRateHz ??= int.tryParse(
              await platform.getProperty('audio-params/samplerate'));
          bitDepth ??= _formatToBitDepth(
              _nonEmpty(await platform.getProperty('audio-params/format')));
          channels ??= _nonEmpty(
              await platform.getProperty('audio-params/hr-channels'));
        }
      } catch (e) {
        debugPrint('[AudioProbe] Failed to probe $effectivePath: $e');
      } finally {
        await probePlayer?.dispose();
      }
    }

    final stats = AudioFileStats(
      title: track.title,
      artist: track.artist,
      album: track.albumTitle,
      filename: filename,
      sourceKind: sourceKind,
      codec: codec?.toUpperCase(),
      container: container,
      bitrateBps: bitrateBps,
      sampleRateHz: sampleRateHz,
      bitDepth: bitDepth,
      channels: channels,
      duration: duration,
      fileSizeBytes: fileSizeBytes,
    );

    if (_cache.length >= 30) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = stats;
    return stats;
  }

  static String? _nonEmpty(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _formatToBitDepth(String? fmt) {
    if (fmt == null || fmt.isEmpty) return null;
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
      case 'flt':
      case 'fltp':
        return '32-bit float';
      case 'dbl':
      case 'dblp':
        return '64-bit float';
      default:
        return fmt;
    }
  }

  static String? _extractFilename(String? pathOrUrl) {
    if (pathOrUrl == null || pathOrUrl.isEmpty) return null;
    if (pathOrUrl.startsWith('http')) {
      final uri = Uri.tryParse(pathOrUrl);
      final qName = uri?.queryParameters['filename'];
      if (qName != null && qName.trim().isNotEmpty) return qName.trim();
      final seg = uri?.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
      return seg != null ? Uri.decodeComponent(seg) : null;
    }
    final normalized = pathOrUrl.startsWith('file://')
        ? Uri.parse(pathOrUrl).toFilePath()
        : pathOrUrl;
    final parts = normalized.split(RegExp(r'[/\\]'));
    return parts.isNotEmpty ? parts.last : normalized;
  }
}

