import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

bool isSandboxedFlatpak() =>
    Platform.isLinux && Platform.environment.containsKey('FLATPAK_ID');

Future<File?> _fallbackFile() async {
  try {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}secrets_fallback.json');
  } catch (_) {
    return null;
  }
}

Future<Map<String, String>> loadFallbackSecrets() async {
  try {
    final file = await _fallbackFile();
    if (file == null || !await file.exists()) return {};
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
  } catch (_) {
    return {};
  }
}

Future<void> saveFallbackSecrets(Map<String, String> values) async {
  try {
    final file = await _fallbackFile();
    if (file == null) return;
    await file.writeAsString(jsonEncode(values), flush: true);
  } catch (_) {}
}

