import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

bool? _linuxKeyringUnavailable;

/// Returns true on Linux when `libsecret` cannot be used safely (Flatpak
/// sandbox, missing D-Bus session, or no `org.freedesktop.secrets` owner),
/// preventing uncaught C++ `LibsecretError` aborts in `flutter_secure_storage`.
bool isSandboxedFlatpak() {
  if (!Platform.isLinux) return false;
  if (_linuxKeyringUnavailable != null) return _linuxKeyringUnavailable!;
  if (Platform.environment.containsKey('FLATPAK_ID')) {
    return _linuxKeyringUnavailable = true;
  }
  final dbusAddr = Platform.environment['DBUS_SESSION_BUS_ADDRESS'] ?? '';
  if (dbusAddr.isEmpty) {
    return _linuxKeyringUnavailable = true;
  }
  try {
    final res = Process.runSync('dbus-send', const [
      '--session',
      '--dest=org.freedesktop.DBus',
      '--type=method_call',
      '--print-reply',
      '/org/freedesktop/DBus',
      'org.freedesktop.DBus.NameHasOwner',
      'string:org.freedesktop.secrets',
    ]);
    final out = res.stdout.toString();
    if (res.exitCode == 0 && out.contains('boolean true')) {
      return _linuxKeyringUnavailable = false;
    }
  } catch (_) {}
  return _linuxKeyringUnavailable = true;
}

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

