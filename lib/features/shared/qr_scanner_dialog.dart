import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/services/tv_sync_service.dart';

/// Opens a camera QR scanner dialog to capture a BeatBoss pairing code.
/// Prompts for camera permission while using the app if not yet granted.
Future<String?> showPairingQrScanner(BuildContext context) async {
  final status = await Permission.camera.request();
  if (!context.mounted) return null;
  if (!status.isGranted && !status.isLimited) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status.isPermanentlyDenied
              ? 'Camera permission denied. Enable it in system settings to scan QR codes.'
              : 'Camera permission is needed to scan QR codes.',
        ),
        action: status.isPermanentlyDenied
            ? SnackBarAction(
                label: 'Settings',
                onPressed: openAppSettings,
              )
            : null,
      ),
    );
    return null;
  }

  return showDialog<String>(
    context: context,
    builder: (ctx) => const _QrScannerDialog(),
  );
}

class _QrScannerDialog extends StatefulWidget {
  const _QrScannerDialog();

  @override
  State<_QrScannerDialog> createState() => _QrScannerDialogState();
}

class _QrScannerDialogState extends State<_QrScannerDialog> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _extractCode(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.queryParameters.containsKey('code')) {
      return TvSyncService.normalizeCode(uri.queryParameters['code'] ?? '');
    }
    return TvSyncService.normalizeCode(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: const Text('Scan Pairing QR'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(ctxOr(context)).pop(),
                ),
              ],
            ),
            SizedBox(
              height: 300,
              child: MobileScanner(
                controller: _controller,
                onDetect: (capture) {
                  if (_handled) return;
                  for (final barcode in capture.barcodes) {
                    final raw = barcode.rawValue;
                    if (raw == null || raw.isEmpty) continue;
                    final code = _extractCode(raw);
                    if (code.length >= 4) {
                      _handled = true;
                      Navigator.of(context).pop(code);
                      return;
                    }
                  }
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Point the camera at the QR code shown under Receive over Internet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  BuildContext ctxOr(BuildContext c) => c;
}

