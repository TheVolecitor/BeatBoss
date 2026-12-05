Future<String> getTempUpdatePath(String fileName) async {
  throw UnsupportedError('File downloads are not supported on web.');
}

Future<String> computeFileSha256(String filePath) async {
  throw UnsupportedError('SHA-256 file verification is not supported on web.');
}

Future<void> deleteFileIfExists(String filePath) async {}

Future<void> launchWindowsInstaller(String exePath) async {
  throw UnsupportedError('Windows installer is not supported on web.');
}

Future<bool> openExternalUrlFallback(String url) async => false;

