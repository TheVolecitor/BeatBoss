import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

Future<String> getTempUpdatePath(String fileName) async {
  final dir = await getTemporaryDirectory();
  final sep = Platform.pathSeparator;
  return '${dir.path}$sep$fileName';
}

Future<String> computeFileSha256(String filePath) async {
  final file = File(filePath);
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString().toLowerCase();
}

Future<void> deleteFileIfExists(String filePath) async {
  try {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

Future<void> launchWindowsInstaller(String exePath) async {
  await Process.start(
    exePath,
    const ['/SILENT', '/SUPPRESSMSGBOXES'],
    mode: ProcessStartMode.detached,
  );
  // Allow the detached child process handle to stabilize before exiting
  // so beatboss.exe unlocks and Inno Setup can overwrite it cleanly.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  exit(0);
}

Future<bool> openExternalUrlFallback(String url) async {
  if (!Platform.isLinux) return false;

  final env = Map<String, String>.from(Platform.environment);
  final origLd = env['APPIMAGE_ORIG_LD_LIBRARY_PATH'];
  if (origLd != null) {
    if (origLd.isEmpty) {
      env.remove('LD_LIBRARY_PATH');
    } else {
      env['LD_LIBRARY_PATH'] = origLd;
    }
  } else {
    final ld = env['LD_LIBRARY_PATH'];
    if (ld != null && ld.isNotEmpty) {
      final filtered = ld
          .split(':')
          .where((p) => !p.contains('/tmp/.mount_') && !p.contains('/AppDir/'))
          .join(':');
      if (filtered.isEmpty) {
        env.remove('LD_LIBRARY_PATH');
      } else {
        env['LD_LIBRARY_PATH'] = filtered;
      }
    }
  }

  for (final cmd in const [
    ['xdg-open'],
    ['gio', 'open'],
  ]) {
    try {
      await Process.start(
        cmd.first,
        [...cmd.skip(1), url],
        mode: ProcessStartMode.detached,
        environment: env,
      );
      return true;
    } catch (_) {
      // Try next launcher
    }
  }
  return false;
}

