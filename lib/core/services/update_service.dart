import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/platform_helper.dart';
import 'settings_service.dart';
import 'update_installer.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  installing,
  needsPermission,
  error,
}

class UpdateTarget {
  final String platform;
  final String label;
  final String url;
  final String? sha256;
  final bool autoInstall;

  const UpdateTarget({
    required this.platform,
    required this.label,
    required this.url,
    this.sha256,
    required this.autoInstall,
  });
}

class AppUpdateInfo {
  final String version;
  final String? minSupportedVersion;
  final String? notes;
  final String? publishedAt;
  final List<UpdateTarget> targets;

  const AppUpdateInfo({
    required this.version,
    this.minSupportedVersion,
    this.notes,
    this.publishedAt,
    required this.targets,
  });
}

class UpdateService extends ChangeNotifier {
  static const bool isFdroid =
      bool.fromEnvironment('FDROID', defaultValue: false);
  static const String currentVersion = '2.1.0';
  static const String manifestUrl =
      'https://beatboss.thevolecitor.qzz.io/version.js';

  static const MethodChannel _androidUpdaterChannel =
      MethodChannel('com.beatboss.app/updater');

  final SettingsService _settings;
  final Dio _dio;

  UpdateStatus _status = UpdateStatus.idle;
  AppUpdateInfo? _availableUpdate;
  double _downloadProgress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  String? _downloadedFilePath;
  CancelToken? _downloadCancelToken;
  bool _startupChecked = false;
  List<String> _supportedAbis = const [];

  Future<void> _loadSupportedAbis() async {
    if (kIsWeb || !PlatformHelper.isAndroid || _supportedAbis.isNotEmpty)
      return;
    try {
      final list = await _androidUpdaterChannel
          .invokeListMethod<String>('getSupportedAbis');
      if (list != null && list.isNotEmpty) {
        _supportedAbis = list.map((e) => e.toLowerCase()).toList();
      }
    } catch (_) {}
  }

  UpdateService(this._settings)
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );

  UpdateStatus get status => _status;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get errorMessage => _errorMessage;
  bool get hasPendingApk =>
      _downloadedFilePath != null && PlatformHelper.isAndroid;

  bool get isMandatoryUpdate {
    final minVer = _availableUpdate?.minSupportedVersion;
    if (minVer == null || minVer.isEmpty) return false;
    return compareSemver(currentVersion, minVer) < 0;
  }

  List<UpdateTarget> get targetsForCurrentPlatform {
    final info = _availableUpdate;
    if (info == null) return const [];
    return _filterTargetsForCurrentPlatform(info.targets);
  }

  /// Compares two semver strings like `2.0.1` vs `2.0.0`.
  /// Returns > 0 if [a] > [b], < 0 if [a] < [b], 0 if equal.
  static int compareSemver(String a, String b) {
    final pa = _parseSemver(a);
    final pb = _parseSemver(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return 0;
  }

  static List<int> _parseSemver(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx != -1) clean = clean.substring(0, plusIdx);
    final dashIdx = clean.indexOf('-');
    if (dashIdx != -1) clean = clean.substring(0, dashIdx);

    final parts = clean.split('.');
    int partAt(int idx) {
      if (idx >= parts.length) return 0;
      return int.tryParse(parts[idx].trim()) ?? 0;
    }

    return [partAt(0), partAt(1), partAt(2)];
  }

  /// Checks for an update. When [force] is false (startup check), skips if
  /// the user previously chose to skip that version (unless mandatory) and
  /// stays quiet on network failures.
  Future<AppUpdateInfo?> checkForUpdates({
    bool force = false,
    bool silent = true,
  }) async {
    if (kIsWeb) return null;
    if (!force && _startupChecked) return _availableUpdate;
    if (!force) _startupChecked = true;

    await _loadSupportedAbis();

    _status = UpdateStatus.checking;
    _errorMessage = null;
    if (!silent) notifyListeners();

    try {
      final response = await _dio.get<String>(
        manifestUrl,
        queryParameters: const {'nocache': 1},
        options: Options(responseType: ResponseType.plain),
      );

      final rawBody = response.data?.trim();
      if (rawBody == null || rawBody.isEmpty) {
        throw const FormatException('Empty update manifest response.');
      }

      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid update manifest JSON.');
      }

      final info = _parseManifest(decoded);
      if (info == null) {
        throw const FormatException('Missing version in update manifest.');
      }

      if (compareSemver(info.version, currentVersion) <= 0) {
        _availableUpdate = null;
        _status = UpdateStatus.upToDate;
        notifyListeners();
        return null;
      }

      final matchingTargets = _filterTargetsForCurrentPlatform(info.targets);
      if (matchingTargets.isEmpty) {
        _availableUpdate = null;
        _status = UpdateStatus.upToDate;
        notifyListeners();
        return null;
      }

      _availableUpdate = info;

      final mandatory = info.minSupportedVersion != null &&
          info.minSupportedVersion!.isNotEmpty &&
          compareSemver(currentVersion, info.minSupportedVersion!) < 0;

      if (!force &&
          !mandatory &&
          _settings.skippedUpdateVersion == info.version) {
        _status = UpdateStatus.idle;
        notifyListeners();
        return null;
      }

      _status = UpdateStatus.available;
      notifyListeners();
      return info;
    } catch (e) {
      debugPrint('UpdateService: check failed: $e');
      if (silent) {
        _status = UpdateStatus.idle;
        _errorMessage = null;
      } else {
        _status = UpdateStatus.error;
        _errorMessage = e.toString();
      }
      notifyListeners();
      return null;
    }
  }

  Future<void> skipAvailableVersion() async {
    final ver = _availableUpdate?.version;
    if (ver != null && ver.isNotEmpty) {
      await _settings.setSkippedUpdateVersion(ver);
    }
    _status = UpdateStatus.idle;
    notifyListeners();
  }

  Future<void> downloadOrOpenTarget(UpdateTarget target) async {
    if (isFdroid) return;
    if (!target.autoInstall) {
      _errorMessage = null;
      final uri = Uri.tryParse(target.url);
      if (uri == null) {
        _status = UpdateStatus.error;
        _errorMessage = 'Invalid download URL.';
        notifyListeners();
        return;
      }

      var launched = false;
      try {
        launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        launched = false;
      }

      if (!launched) {
        launched = await openExternalUrlFallback(target.url);
      }

      if (!launched) {
        _status = UpdateStatus.error;
        _errorMessage = 'Could not open browser for ${target.url}';
        notifyListeners();
      } else if (_status == UpdateStatus.error) {
        _status = UpdateStatus.available;
        notifyListeners();
      }
      return;
    }

    final version = _availableUpdate?.version ?? 'latest';
    final fileName = PlatformHelper.isAndroid
        ? 'beatboss_update_$version.apk'
        : 'beatboss_setup_$version.exe';

    _downloadCancelToken?.cancel();
    _downloadCancelToken = CancelToken();

    _status = UpdateStatus.downloading;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _errorMessage = null;
    notifyListeners();

    String? savePath;
    try {
      savePath = await getTempUpdatePath(fileName);
      await deleteFileIfExists(savePath);

      await _dio.download(
        target.url,
        savePath,
        cancelToken: _downloadCancelToken,
        onReceiveProgress: (received, total) {
          _downloadedBytes = received;
          _totalBytes = total;
          _downloadProgress =
              total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          notifyListeners();
        },
      );

      final expectedSha = target.sha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        _status = UpdateStatus.verifying;
        notifyListeners();
        final actualSha = await computeFileSha256(savePath);
        if (actualSha != expectedSha) {
          await deleteFileIfExists(savePath);
          _status = UpdateStatus.error;
          _errorMessage = 'Update integrity check failed (SHA-256 mismatch).';
          notifyListeners();
          return;
        }
      }

      _downloadedFilePath = savePath;
      await _installDownloadedFile(savePath);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        if (savePath != null) await deleteFileIfExists(savePath);
        _status = UpdateStatus.available;
        _downloadProgress = 0.0;
        notifyListeners();
        return;
      }
      _status = UpdateStatus.error;
      _errorMessage = e.message ?? 'Download failed.';
      notifyListeners();
    } catch (e) {
      _status = UpdateStatus.error;
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> retryAndroidInstall() async {
    if (isFdroid) return;
    final path = _downloadedFilePath;
    if (path == null) return;
    await _installDownloadedFile(path);
  }

  void cancelDownload() {
    _downloadCancelToken?.cancel();
  }

  Future<void> _installDownloadedFile(String filePath) async {
    _status = UpdateStatus.installing;
    _errorMessage = null;
    notifyListeners();

    if (PlatformHelper.isAndroid) {
      try {
        final result = await _androidUpdaterChannel.invokeMethod<String>(
          'installApk',
          {'path': filePath},
        );
        if (result == 'needs_permission') {
          _status = UpdateStatus.needsPermission;
          notifyListeners();
        } else {
          _status = UpdateStatus.available;
          notifyListeners();
        }
      } on PlatformException catch (e) {
        _status = UpdateStatus.error;
        _errorMessage = e.message ?? 'Failed to launch Android installer.';
        notifyListeners();
      }
      return;
    }

    if (PlatformHelper.isWindows) {
      await launchWindowsInstaller(filePath);
      return;
    }
  }

  AppUpdateInfo? _parseManifest(Map<String, dynamic> json) {
    final version = (json['version'] as String?)?.trim();
    if (version == null || version.isEmpty) return null;

    final minSupported = (json['minSupportedVersion'] as String? ??
            json['min_supported_version'] as String?)
        ?.trim();
    final notes = (json['notes'] as String? ??
            json['changelog'] as String? ??
            json['releaseNotes'] as String?)
        ?.trim();
    final publishedAt =
        (json['publishedAt'] as String? ?? json['published_at'] as String?)
            ?.trim();

    final parsedTargets = <UpdateTarget>[];
    final rawDownloads = json['downloads'];

    if (rawDownloads is List) {
      for (final item in rawDownloads) {
        if (item is Map) {
          final target = _parseTargetEntry(
            (item['platform'] ?? item['os'] ?? item['type'] ?? '').toString(),
            item.cast<String, dynamic>(),
          );
          if (target != null) parsedTargets.add(target);
        }
      }
    } else if (rawDownloads is Map) {
      for (final entry in rawDownloads.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        if (val is String) {
          final target = _parseTargetEntry(key, {'url': val});
          if (target != null) parsedTargets.add(target);
        } else if (val is Map) {
          final target = _parseTargetEntry(key, val.cast<String, dynamic>());
          if (target != null) parsedTargets.add(target);
        }
      }
    }

    return AppUpdateInfo(
      version: version,
      minSupportedVersion: minSupported,
      notes: notes,
      publishedAt: publishedAt,
      targets: parsedTargets,
    );
  }

  UpdateTarget? _parseTargetEntry(
    String rawPlatform,
    Map<String, dynamic> map,
  ) {
    final url = (map['url'] as String?)?.trim();
    if (url == null || url.isEmpty) return null;
    final sha256 = (map['sha256'] as String?)?.trim();
    final norm = rawPlatform.trim().toLowerCase();

    switch (norm) {
      case 'android-arm64-v8a':
      case 'android_arm64_v8a':
      case 'android-arm64':
      case 'arm64-v8a':
      case 'arm64':
        return UpdateTarget(
          platform: 'android-arm64-v8a',
          label: 'Android APK (arm64-v8a)',
          url: url,
          sha256: sha256,
          autoInstall: true,
        );
      case 'android-armeabi-v7a':
      case 'android_armeabi_v7a':
      case 'android-armabi-v7a':
      case 'android-armv7':
      case 'armeabi-v7a':
      case 'armabi-v7a':
      case 'armv7':
        return UpdateTarget(
          platform: 'android-armeabi-v7a',
          label: 'Android APK (armeabi-v7a)',
          url: url,
          sha256: sha256,
          autoInstall: true,
        );
      case 'android-universal':
      case 'android_universal':
      case 'universal':
        return UpdateTarget(
          platform: 'android-universal',
          label: 'Android APK (Universal)',
          url: url,
          sha256: sha256,
          autoInstall: true,
        );
      case 'android':
      case 'apk':
        final lowerUrl = url.toLowerCase();
        if (lowerUrl.contains('arm64-v8a') || lowerUrl.contains('arm64')) {
          return UpdateTarget(
            platform: 'android-arm64-v8a',
            label: 'Android APK (arm64-v8a)',
            url: url,
            sha256: sha256,
            autoInstall: true,
          );
        }
        if (lowerUrl.contains('armeabi-v7a') ||
            lowerUrl.contains('armabi-v7a') ||
            lowerUrl.contains('armv7')) {
          return UpdateTarget(
            platform: 'android-armeabi-v7a',
            label: 'Android APK (armeabi-v7a)',
            url: url,
            sha256: sha256,
            autoInstall: true,
          );
        }
        if (lowerUrl.contains('universal')) {
          return UpdateTarget(
            platform: 'android-universal',
            label: 'Android APK (Universal)',
            url: url,
            sha256: sha256,
            autoInstall: true,
          );
        }
        return UpdateTarget(
          platform: 'android',
          label: 'Android APK',
          url: url,
          sha256: sha256,
          autoInstall: true,
        );
      case 'windows':
      case 'win':
      case 'win32':
      case 'exe':
        return UpdateTarget(
          platform: 'windows',
          label: 'Windows Installer (.exe)',
          url: url,
          sha256: sha256,
          autoInstall: true,
        );
      case 'appimage':
      case 'linux_appimage':
      case 'linux-appimage':
        return UpdateTarget(
          platform: 'appimage',
          label: 'Linux AppImage',
          url: url,
          sha256: sha256,
          autoInstall: false,
        );
      case 'deb':
      case 'linux_deb':
      case 'linux-deb':
        return UpdateTarget(
          platform: 'deb',
          label: 'Linux (.deb)',
          url: url,
          sha256: sha256,
          autoInstall: false,
        );
      case 'linux':
        return UpdateTarget(
          platform: 'linux',
          label: 'Linux Download',
          url: url,
          sha256: sha256,
          autoInstall: false,
        );
      case 'macos':
      case 'mac':
      case 'darwin':
        return UpdateTarget(
          platform: 'macos',
          label: 'macOS Download',
          url: url,
          sha256: sha256,
          autoInstall: false,
        );
      case 'ios':
        return UpdateTarget(
          platform: 'ios',
          label: 'iOS Download',
          url: url,
          sha256: sha256,
          autoInstall: false,
        );
      default:
        return null;
    }
  }

  List<UpdateTarget> _filterTargetsForCurrentPlatform(
    List<UpdateTarget> all,
  ) {
    if (PlatformHelper.isAndroid) {
      final androidTargets =
          all.where((t) => t.platform.startsWith('android')).toList();
      if (androidTargets.isEmpty) return const [];

      // Prefer the device's highest-priority supported ABI (e.g. arm64-v8a on
      // 64-bit phones, armeabi-v7a on 32-bit Android TV boxes).
      for (final abi in _supportedAbis) {
        final key = 'android-$abi';
        final match = androidTargets.where((t) => t.platform == key).toList();
        if (match.isNotEmpty) return [match.first];
      }

      // Fallback: universal APK, then generic android target, then first.
      final universal = androidTargets
          .where((t) => t.platform == 'android-universal')
          .toList();
      if (universal.isNotEmpty) return [universal.first];
      final generic =
          androidTargets.where((t) => t.platform == 'android').toList();
      if (generic.isNotEmpty) return [generic.first];
      return [androidTargets.first];
    }
    if (PlatformHelper.isWindows) {
      return all.where((t) => t.platform == 'windows').toList();
    }
    if (PlatformHelper.isLinux) {
      return all
          .where((t) =>
              t.platform == 'appimage' ||
              t.platform == 'deb' ||
              t.platform == 'linux')
          .toList();
    }
    if (PlatformHelper.isMacOS) {
      return all.where((t) => t.platform == 'macos').toList();
    }
    if (PlatformHelper.isIOS) {
      return all.where((t) => t.platform == 'ios').toList();
    }
    return const [];
  }
}
