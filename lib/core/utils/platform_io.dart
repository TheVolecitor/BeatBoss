import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'linux_file_picker.dart';

/// Native (dart:io) platform helpers - only compiled on native targets.
class PlatformHelper {
  static bool get isAndroid => Platform.isAndroid;
  static bool get isWindows => Platform.isWindows;
  static bool get isLinux => Platform.isLinux;
  static bool get isIOS => Platform.isIOS;
  static bool get isMacOS => Platform.isMacOS;

  static bool fileExists(String path) =>
      path.startsWith('content://') || File(path).existsSync();

  static List<int> zlibDecode(List<int> bytes) => zlib.decode(bytes);

  static Future<void> writeTextFile(String path, String contents) =>
      File(path).writeAsString(contents);

  static Widget buildLocalFileImage(
    String path, {
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
    int? cacheWidth,
    Widget Function(BuildContext, Object, StackTrace?)? errorBuilder,
  }) =>
      Image.file(
        File(path),
        fit: fit,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        errorBuilder: errorBuilder,
      );

  static String get pathSeparator => Platform.pathSeparator;

  static Future<void> cleanupTempFiles(String dirPath) async {
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) return;
      final tempFiles = dir.listSync().where((f) =>
          f is File &&
          f.path.contains('playback_safe_') &&
          f.path.endsWith('.flac'));
      for (final file in tempFiles) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Read an environment variable, returns [fallback] if not set
  static String getEnv(String key, {String fallback = ''}) =>
      Platform.environment[key] ?? fallback;

  static void registerLinuxFilePicker() {
    if (Platform.isLinux) {
      FilePicker.platform = LinuxFileSelectorPicker();
    }
  }

  /// Fallback Linux file picker using `zenity` or `kdialog` with
  /// `APPIMAGE_ORIG_LD_LIBRARY_PATH` restored so AppImage libs don't break
  /// system dialogs. Returns empty string if user cancelled, null if unavailable.
  static Future<String?> pickLinuxFile(String title) async {
    if (!Platform.isLinux) return null;
    final env = Map<String, String>.from(Platform.environment);
    final origLd = env['APPIMAGE_ORIG_LD_LIBRARY_PATH'];
    if (origLd != null) {
      if (origLd.isEmpty) {
        env.remove('LD_LIBRARY_PATH');
      } else {
        env['LD_LIBRARY_PATH'] = origLd;
      }
    }
    for (final cmd in [
      ['zenity', '--file-selection', '--title=$title'],
      ['kdialog', '--getopenfilename', '.', '*.bbdat|BeatBoss Backup'],
    ]) {
      try {
        final proc = await Process.run(
          cmd.first,
          cmd.sublist(1),
          environment: env,
        );
        if (proc.exitCode == 0) {
          final out = proc.stdout.toString().trim();
          if (out.isNotEmpty) return out;
        }
        if (proc.exitCode == 1) return ''; // cancelled
      } catch (_) {}
    }
    return null;
  }

  /// Returns file size in bytes, 0 if not found
  static int fileSize(String path) {
    try {
      return File(path).lengthSync();
    } catch (_) {
      return 0;
    }
  }

  /// Deletes a file, ignores errors
  static void deleteFile(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  /// Creates a directory recursively if it doesn't exist
  static Future<void> ensureDir(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
  }

  /// Rename a file
  static Future<void> renameFile(String from, String to) async {
    await File(from).rename(to);
  }

  /// Get the path for storing history file
  static Future<String?> getHistoryFilePath(String fileName) async {
    try {
      final dir = await getApplicationSupportDirectory();
      return '${dir.path}${Platform.pathSeparator}$fileName';
    } catch (_) {
      return null;
    }
  }

  /// Write a string to a file
  static Future<void> writeFile(String path, String content) async {
    await File(path).writeAsString(content);
  }

  /// Read a file as string, returns null if not found
  static Future<String?> readFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) return await f.readAsString();
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Write raw bytes to a file
  static Future<void> writeBytesFile(String path, List<int> bytes) async {
    await File(path).writeAsBytes(bytes, flush: true);
  }

  /// Read raw bytes from a file
  static Future<List<int>> readBytesFile(String path) async {
    return await File(path).readAsBytes();
  }

  /// Create global mpv.conf to override TLS backend and probing sizes on Windows
  static void ensureMpvConfig() {
    if (!Platform.isWindows) return;
    try {
      final appData = Platform.environment['APPDATA'];
      if (appData != null) {
        final mpvDir = Directory('$appData\\mpv');
        if (!mpvDir.existsSync()) {
          mpvDir.createSync(recursive: true);
        }
        final mpvConf = File('${mpvDir.path}\\mpv.conf');
        mpvConf.writeAsStringSync('''
# MPV configuration generated by BeatBoss
# TLS: use openssl - mbedtls has reconnect issues with Tidal CDN
tls-backend=openssl

# Probing: give lavf time to analyze DASH manifests
demuxer-lavf-probesize=5000000
demuxer-lavf-analyzeduration=5

# Cache: RAM-ONLY. DASH needs cache to stitch segments, but disk caching
# causes file-lock collisions between consecutive streams on Windows.
cache=yes
cache-on-disk=no
demuxer-max-bytes=20MiB
demuxer-max-back-bytes=4MiB

# Keep mpv alive but dormant between tracks (prevents zombie threads)
idle=yes

# Audio-only playback: never open GPU video output or hardware decoding
vid=no
vo=null
hwdec=no

# Audio output: explicit WASAPI
ao=wasapi

# Network
network-timeout=30
''');
        print(
            '[PlatformHelper] Successfully created global mpv.conf at: ${mpvConf.path}');
      }
    } catch (e) {
      print('[PlatformHelper] Failed to create mpv.conf: $e');
    }
  }

  /// Prepares the Windows Hive directory under `ApplicationSupport` (`%APPDATA%`)
  /// and performs a best-effort one-time copy of existing `.hive` files from
  /// `Documents` (which may live under OneDrive and trigger Controlled Folder Access).
  static Future<String> prepareWindowsHiveDir() async {
    final supportDir = await getApplicationSupportDirectory();
    final hiveDir = Directory('${supportDir.path}${Platform.pathSeparator}hive');
    if (!hiveDir.existsSync()) {
      hiveDir.createSync(recursive: true);
    }

    final hasMigrated = hiveDir
        .listSync()
        .any((e) => e.path.toLowerCase().endsWith('.hive'));
    if (!hasMigrated) {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        if (docsDir.existsSync()) {
          for (final entity in docsDir.listSync()) {
            if (entity is File && entity.path.toLowerCase().endsWith('.hive')) {
              final name = entity.uri.pathSegments.last;
              final dest = File('${hiveDir.path}${Platform.pathSeparator}$name');
              if (!dest.existsSync()) {
                try {
                  entity.copySync(dest.path);
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {
        // Documents folder may be blocked by Controlled Folder Access; start fresh.
      }
    }
    return hiveDir.path;
  }
}
