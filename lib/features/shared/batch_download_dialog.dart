import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';

class BatchDownloadDialog extends StatefulWidget {
  final List<Track> tracks;
  final bool attachToRunning;

  const BatchDownloadDialog({
    super.key,
    required this.tracks,
    this.attachToRunning = false,
  });

  @override
  State<BatchDownloadDialog> createState() => _BatchDownloadDialogState();
}

class _BatchDownloadDialogState extends State<BatchDownloadDialog> {
  bool _calculating = true;
  List<Track> _toDownload = [];
  int _alreadyDownloadedCount = 0;

  // User-configurable options
  int _concurrency = 5;
  String? _primaryAddonId; // null = track default / auto
  int _rateLimitWaitSeconds = 10;
  int _maxRetries = 3;

  bool _startedLocal = false;

  @override
  void initState() {
    super.initState();
    final dl = context.read<DownloadManagerService>();
    if (widget.attachToRunning || dl.isBatchDownloading) {
      _calculating = false;
      _startedLocal = true;
      dl.setBatchBackgrounded(false);
    } else {
      _calculateDownloads();
    }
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
      });
    }
  }

  void _startDownload() {
    final dlService = context.read<DownloadManagerService>();
    final addonService = context.read<AddonService>();
    setState(() => _startedLocal = true);
    dlService.startBatchDownload(
      tracks: _toDownload,
      addonService: addonService,
      concurrency: _concurrency,
      primaryAddonId: _primaryAddonId,
      rateLimitWaitSeconds: _rateLimitWaitSeconds,
      maxRetries: _maxRetries,
    );
  }

  void _runInBackground() {
    context.read<DownloadManagerService>().setBatchBackgrounded(true);
    Navigator.of(context).pop();
  }

  Widget _stepperRow({
    required String label,
    required String valueText,
    required VoidCallback onDec,
    required VoidCallback onInc,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 13.5)),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            onPressed: onDec,
          ),
          SizedBox(
            width: 48,
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_circle_outline, size: 20),
            onPressed: onInc,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final dl = context.watch<DownloadManagerService>();
    final addonService = context.watch<AddonService>();
    final isRunning = dl.isBatchDownloading;
    final showProgress = _startedLocal || isRunning;
    final isFinished = showProgress && !isRunning;

    final streamAddons = addonService.installedAddons
        .where((a) => a.supportsStream && addonService.isAddonEnabled(a.id))
        .toList();

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && isRunning) {
          dl.setBatchBackgrounded(true);
        }
      },
      child: AlertDialog(
        title: Text(s.downloadAll),
        content: SizedBox(
          width: 390,
          child: _calculating
              ? const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                )
              : !showProgress
                  ? SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.foundNSongs(widget.tracks.length)),
                          if (_alreadyDownloadedCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                s.alreadyDownloadedSkipped(
                                    _alreadyDownloadedCount),
                                style: const TextStyle(color: Colors.orange),
                              ),
                            ),
                          const SizedBox(height: 10),
                          Text(
                            _toDownload.isNotEmpty
                                ? s.readyToDownloadN(_toDownload.length)
                                : s.allSongsDownloaded,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (_toDownload.isNotEmpty) ...[
                            const Divider(height: 22),
                            // 1) Primary Addon
                            const Text(
                              'Primary Addon',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              initialValue: _primaryAddonId ?? '__auto__',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '__auto__',
                                  child: Text('Track default / Auto'),
                                ),
                                for (final addon in streamAddons)
                                  DropdownMenuItem(
                                    value: addon.id,
                                    child: Text(
                                      addonService.displayNameFor(addon),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (val) {
                                setState(() {
                                  _primaryAddonId =
                                      (val == null || val == '__auto__')
                                          ? null
                                          : val;
                                });
                              },
                            ),
                            const SizedBox(height: 6),
                            // 2) Concurrent downloads
                            _stepperRow(
                              label: 'Concurrent downloads',
                              valueText: '$_concurrency',
                              onDec: () => setState(() => _concurrency =
                                  (_concurrency - 1).clamp(1, 10)),
                              onInc: () => setState(() => _concurrency =
                                  (_concurrency + 1).clamp(1, 10)),
                            ),
                            // 3) Rate-limit wait time
                            _stepperRow(
                              label: 'Rate-limit wait',
                              valueText: '${_rateLimitWaitSeconds}s',
                              onDec: () => setState(() =>
                                  _rateLimitWaitSeconds =
                                      (_rateLimitWaitSeconds - 5).clamp(5, 120)),
                              onInc: () => setState(() =>
                                  _rateLimitWaitSeconds =
                                      (_rateLimitWaitSeconds + 5).clamp(5, 120)),
                            ),
                            // 4) Skip after X tries
                            _stepperRow(
                              label: 'Skip after tries',
                              valueText: '$_maxRetries',
                              onDec: () => setState(() =>
                                  _maxRetries = (_maxRetries - 1).clamp(1, 10)),
                              onInc: () => setState(() =>
                                  _maxRetries = (_maxRetries + 1).clamp(1, 10)),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(
                          value: dl.batchProgress,
                          backgroundColor: Colors.grey.withValues(alpha: 0.25),
                          valueColor: AlwaysStoppedAnimation(
                              AppTheme.primaryGreen),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          dl.batchStatus.isNotEmpty
                              ? dl.batchStatus
                              : s.startingBatchDownload,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Text(s.completedOfTotal(
                            dl.batchCompleted, dl.batchTotal)),
                        if (dl.batchFailed > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              s.nFailed(dl.batchFailed),
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                      ],
                    ),
        ),
        actions: [
          if (!showProgress) ...[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
            if (_toDownload.isNotEmpty)
              ElevatedButton(
                onPressed: _startDownload,
                child: Text(s.downloadNSongs(_toDownload.length)),
              ),
          ] else if (isFinished) ...[
            TextButton(
              onPressed: () {
                dl.dismissBatchStatus();
                Navigator.pop(context);
              },
              child: Text(s.closeLabel),
            ),
          ] else ...[
            TextButton(
              onPressed: _runInBackground,
              child: const Text('Run in Background'),
            ),
            TextButton(
              onPressed: dl.stopBatchDownload,
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: Text(s.stopNow),
            ),
          ],
        ],
      ),
    );
  }
}
