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

