import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/audio_file_probe_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/stream_cache_service.dart';
import '../../core/theme/app_theme.dart';

/// Opens an on-demand file stats dialog probing the active audio file/stream.
void showAudioStatsDialog(BuildContext context) {
  final player = context.read<AudioPlayerService>();
  final track = player.currentTrack;
  if (track == null) return;

  final downloads = context.read<DownloadManagerService>();
  final streamCache = context.read<StreamCacheService>();

  final localDownloadPath = downloads.isDownloaded(track.id)
      ? downloads.getLocalPath(track.id)
      : null;
  final streamCachePath = streamCache.lookup(track);
  final sourcePath = player.currentSourcePath;
  final fallbackDuration = player.duration > Duration.zero
      ? player.duration
      : (track.duration != null ? Duration(seconds: track.duration!) : null);

  final future = AudioFileProbeService.probe(
    track: track,
    sourcePath: sourcePath,
    localDownloadPath: localDownloadPath,
    streamCachePath: streamCachePath,
    fallbackDuration: fallbackDuration,
    activePlayer: player.activePlayer,
  );

  showDialog<void>(
    context: context,
    builder: (dialogContext) => _AudioStatsDialog(future: future),
  );
}

class _AudioStatsDialog extends StatelessWidget {
  final Future<AudioFileStats> future;

  const _AudioStatsDialog({required this.future});

  String _formatDuration(Duration? d) {
    if (d == null || d <= Duration.zero) return '-';
    final minutes = d.inMinutes;
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _formatSampleRate(int? hz) {
    if (hz == null || hz <= 0) return '-';
    final khz = hz / 1000.0;
    final formatted = khz == khz.roundToDouble()
        ? khz.toStringAsFixed(0)
        : khz.toStringAsFixed(1);
    return '$formatted kHz ($hz Hz)';
  }

  String _formatBitrate(int? bps) {
    if (bps == null || bps <= 0) return '-';
    final kbps = (bps / 1000).round();
    return '$kbps kbps';
  }

  String _formatSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '-';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : Colors.black87;
    final labelColor = isDark ? Colors.white60 : Colors.black54;
    final screenH = MediaQuery.sizeOf(context).height;

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      titlePadding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
      contentPadding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Row(
        children: [
          Icon(Icons.graphic_eq_rounded,
              color: AppTheme.primaryGreen, size: 22),
          const SizedBox(width: 10),
          const Text('File & Stream Stats'),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 500,
          maxHeight: (screenH * 0.62).clamp(220.0, 560.0),
        ),
        child: SizedBox(
          width: 460,
          child: FutureBuilder<AudioFileStats>(
            future: future,
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Inspecting audio file...'),
                    ],
                  ),
                );
              }

              final stats = snapshot.data!;
              final rows = <(String, String)>[
                ('Title', stats.title),
                ('Artist', stats.artist),
                if (stats.album != null && stats.album!.isNotEmpty)
                  ('Album', stats.album!),
                if (stats.filename != null && stats.filename!.isNotEmpty)
                  ('Filename', stats.filename!),
                ('Source', stats.sourceKind),
                ('Duration', _formatDuration(stats.duration)),
                ('Codec', stats.codec ?? '-'),
                if (stats.decoder != null && stats.decoder!.isNotEmpty)
                  ('Decoder', stats.decoder!),
                if (stats.container != null && stats.container!.isNotEmpty)
                  ('Container', stats.container!),
                ('Bitrate', _formatBitrate(stats.bitrateBps)),
                ('Bit Depth', stats.bitDepth ?? '-'),
                ('Sample Rate', _formatSampleRate(stats.sampleRateHz)),
                if (stats.channels != null && stats.channels!.isNotEmpty)
                  ('Channels', stats.channels!),
                if (stats.fileSizeBytes != null)
                  ('File Size', _formatSize(stats.fileSizeBytes)),
              ];

              final hasOutputPath = stats.outputDriver != null ||
                  stats.outputDevice != null ||
                  stats.outputSampleRateHz != null;

              final outputFormatParts = <String>[
                if (stats.outputBitDepth != null) stats.outputBitDepth!,
                if (stats.outputSampleRateHz != null)
                  _formatSampleRate(stats.outputSampleRateHz),
                if (stats.outputChannels != null &&
                    stats.outputChannels!.isNotEmpty)
                  stats.outputChannels!,
              ];

              final pathRows = <(String, String)>[
                if (stats.passthrough != null)
                  ('Passthrough', stats.passthrough!),
                if (stats.dspSummary != null) ('DSP / EQ', stats.dspSummary!),
                if (stats.outputDriver != null)
                  (
                    'Audio Driver',
                    '${stats.outputDriver}'
                        '${stats.exclusiveMode == true ? ' (Exclusive)' : ' (Shared)'}',
                  ),
                if (stats.outputDevice != null)
                  ('Output / DAC', stats.outputDevice!),
                if (outputFormatParts.isNotEmpty)
                  ('Output Format', outputFormatParts.join(' · ')),
              ];

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasOutputPath) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (stats.isBitPerfectPath
                                  ? AppTheme.primaryGreen
                                  : (isDark ? Colors.white : Colors.black))
                              .withValues(
                                  alpha: stats.isBitPerfectPath ? 0.12 : 0.05),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: stats.isBitPerfectPath
                                ? AppTheme.primaryGreen.withValues(alpha: 0.45)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.black.withValues(alpha: 0.08)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  stats.isBitPerfectPath
                                      ? Icons.verified_rounded
                                      : Icons.route_rounded,
                                  size: 16,
                                  color: stats.isBitPerfectPath
                                      ? AppTheme.primaryGreen
                                      : labelColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  stats.isBitPerfectPath
                                      ? 'Audio Path · Bit-Perfect'
                                      : 'Audio Signal Path',
                                  style: TextStyle(
                                    color: stats.isBitPerfectPath
                                        ? AppTheme.primaryGreen
                                        : titleColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (final (label, value) in pathRows)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 100,
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          color: labelColor,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: SelectableText(
                                        value,
                                        style: TextStyle(
                                          color: titleColor,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    for (final (label, value) in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 104,
                              child: Text(
                                label,
                                style: TextStyle(
                                  color: labelColor,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Expanded(
                              child: SelectableText(
                                value,
                                style: TextStyle(
                                  color: titleColor,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
