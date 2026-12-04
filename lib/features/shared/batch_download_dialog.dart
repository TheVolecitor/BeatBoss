import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/settings_service.dart';

class BatchDownloadDialog extends StatefulWidget {
  final List<Track> tracks;

  const BatchDownloadDialog({super.key, required this.tracks});

  @override
  State<BatchDownloadDialog> createState() => _BatchDownloadDialogState();
}

class _BatchDownloadDialogState extends State<BatchDownloadDialog> {
  bool _calculating = true;
  List<Track> _toDownload = [];
  int _alreadyDownloadedCount = 0;

  // Progress
  bool _started = false;
  int _completed = 0;
  int _failed = 0;
  int _total = 0;
  String? _statusMessage;
  bool _stopRequested = false;

  // Concurrency
  final int _batchSize = 5;

  @override
  void initState() {
    super.initState();
    _calculateDownloads();
  }

  Future<void> _calculateDownloads() async {
    final settings = context.read<SettingsService>();
    final List<Track> pending = [];
    int exists = 0;

    for (final track in widget.tracks) {
      if (settings.isDownloaded(track.id)) {
        exists++;
      } else {
        pending.add(track);
      }
    }

    if (mounted) {
      setState(() {
        _toDownload = pending;
        _alreadyDownloadedCount = exists;
        _calculating = false;
        _total = pending.length;
      });
    }
  }

  void _startDownload() async {
    final s = AppStrings.of(context);
    setState(() {
      _started = true;
      _statusMessage = s.startingBatchDownload;
    });

    final dlService = context.read<DownloadManagerService>();
    final addonService = context.read<AddonService>();

    // Process in batches
    for (int i = 0; i < _toDownload.length; i += _batchSize) {
      if (!mounted) {
        break;
      }

      final end = (i + _batchSize < _toDownload.length)
          ? i + _batchSize
          : _toDownload.length;
      final batch = _toDownload.sublist(i, end);

      setState(() {
        _statusMessage = s.downloadingRange(i + 1, end, _total);
      });

      if (_stopRequested) break;

      // Execute batch concurrently
      await Future.wait(batch.map((track) async {
        try {
          // Fetch stream URL from the corresponding addon
          final streamResult = await addonService.getStreamResult(
            track.addonTrackId ?? track.id,
            addonId: track.addonId,
            isrc: track.isrc,
            title: track.title,
            artist: track.artist,
          );
          final streamUrl = streamResult?.url;

          if (streamUrl != null && streamUrl.isNotEmpty) {
            await dlService.downloadTrack(
              track: streamResult!.enrichTrack(track),
              streamUrl: streamUrl,
            );
            if (mounted) setState(() => _completed++);
          } else {
            if (mounted) setState(() => _failed++);
          }
        } catch (e) {
          print('Error downloading ${track.title}: $e');
          if (mounted) setState(() => _failed++);
        }
      }));
    }

    if (mounted) {
      setState(() {
        _statusMessage = s.batchFinished(_completed, _failed);
      });
      // Delay to let user see result
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) Navigator.pop(context);
    }
  }

  // Flag to control the loop

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    // Prevent back button unless finished or stopped
    // If _stopRequested is true, we allow popping.
    // If !_started is true (initial state), we allow popping.
    // If completed+failed == total, we allow popping.
    bool canPop =
        !_started || _stopRequested || (_completed + _failed == _total);

    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.stopDownloadsBeforeClosing)),
        );
      },
      child: AlertDialog(
        title: Text(s.downloadAll),
        content: _calculating
            ? const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              )
            : !_started && !_stopRequested
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.foundNSongs(widget.tracks.length)),
                      if (_alreadyDownloadedCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                              s.alreadyDownloadedSkipped(
                                  _alreadyDownloadedCount),
                              style: const TextStyle(color: Colors.orange)),
                        ),
                      const SizedBox(height: 15),
                      Text(
                        _toDownload.isNotEmpty
                            ? s.readyToDownloadN(_toDownload.length)
                            : s.allSongsDownloaded,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (_toDownload.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: Text(
                            s.stayOnScreenHint,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey),
                          ),
                        ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LinearProgressIndicator(
                        value: _total > 0 ? (_completed + _failed) / _total : 0,
                        backgroundColor: Colors.grey[200],
                        valueColor: const AlwaysStoppedAnimation(Colors.green),
                      ),
                      const SizedBox(height: 15),
                      Text(_stopRequested
                          ? s.downloadStopped
                          : '$_statusMessage'),
                      const SizedBox(height: 5),
                      Text(s.completedOfTotal(_completed, _total)),
                      if (_failed > 0)
                        Text(s.nFailed(_failed),
                            style: const TextStyle(color: Colors.red)),
                    ],
                  ),
        actions: [
          if (!_started && !_stopRequested) ...[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
            if (_toDownload.isNotEmpty)
              ElevatedButton(
                onPressed: _startDownload,
                child: Text(s.downloadNSongs(_toDownload.length)),
              ),
          ] else if (_stopRequested || (_completed + _failed == _total)) ...[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.closeLabel),
            ),
          ] else ...[
            // Running state
            TextButton(
              onPressed: () {
                context.read<DownloadManagerService>().cancelAllDownloads();
                setState(() => _stopRequested = true);
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(s.stopNow),
            ),
          ],
        ],
      ),
    );
  }
}
