import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/update_service.dart';

Future<void> showUpdateDialog(BuildContext context) async {
  final updateService = context.read<UpdateService>();
  if (updateService.availableUpdate == null) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: !updateService.isMandatoryUpdate,
    builder: (ctx) => const _UpdateDialog(),
  );
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog();

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const mb = 1024 * 1024;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final updateService = context.watch<UpdateService>();
    final info = updateService.availableUpdate;
    if (info == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final targets = updateService.targetsForCurrentPlatform;
    final status = updateService.status;
    final mandatory = updateService.isMandatoryUpdate;

    final isBusy = status == UpdateStatus.downloading ||
        status == UpdateStatus.verifying ||
        status == UpdateStatus.installing;

    return PopScope(
      canPop: !mandatory && !isBusy,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.system_update_rounded, color: cs.primary),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('Update Available'),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'v${UpdateService.currentVersion}  →  v${info.version}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (info.notes != null && info.notes!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'What\'s new',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    info.notes!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurface.withValues(alpha: 0.82),
                      height: 1.4,
                    ),
                  ),
                ],
                if (status == UpdateStatus.downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: updateService.totalBytes > 0
                        ? updateService.downloadProgress
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    updateService.totalBytes > 0
                        ? 'Downloading ${(updateService.downloadProgress * 100).toStringAsFixed(0)}% '
                            '(${_formatBytes(updateService.downloadedBytes)} / ${_formatBytes(updateService.totalBytes)})'
                        : 'Downloading ${_formatBytes(updateService.downloadedBytes)}...',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else if (status == UpdateStatus.verifying) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    'Verifying package integrity...',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else if (status == UpdateStatus.installing) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    'Launching installer...',
                    style: theme.textTheme.bodySmall,
                  ),
                ] else if (status == UpdateStatus.needsPermission) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Enable "Install unknown apps" for BeatBoss in the Settings screen that opened, then tap Install Now.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.primary,
                    ),
                  ),
                ] else if (status == UpdateStatus.error &&
                    updateService.errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    updateService.errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: _buildActions(
          context: context,
          updateService: updateService,
          targets: targets,
          status: status,
          mandatory: mandatory,
          isBusy: isBusy,
        ),
      ),
    );
  }

  List<Widget> _buildActions({
    required BuildContext context,
    required UpdateService updateService,
    required List<UpdateTarget> targets,
    required UpdateStatus status,
    required bool mandatory,
    required bool isBusy,
  }) {
    if (status == UpdateStatus.downloading) {
      return [
        TextButton(
          onPressed: updateService.cancelDownload,
          child: const Text('Cancel'),
        ),
      ];
    }

    if (isBusy) {
      return const [];
    }

    if (status == UpdateStatus.needsPermission && updateService.hasPendingApk) {
      return [
        if (!mandatory)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later'),
          ),
        FilledButton(
          onPressed: updateService.retryAndroidInstall,
          child: const Text('Install Now'),
        ),
      ];
    }

    return [
      if (!mandatory)
        TextButton(
          onPressed: () async {
            await updateService.skipAvailableVersion();
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Skip'),
        ),
      if (!mandatory)
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Later'),
        ),
      for (final target in targets)
        FilledButton(
          onPressed: () => updateService.downloadOrOpenTarget(target),
          child: Text(
            target.autoInstall
                ? 'Download & Install'
                : targets.length > 1
                    ? target.label
                    : 'Download in Browser',
          ),
        ),
    ];
  }
}
