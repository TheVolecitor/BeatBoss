import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'dart:async';

import 'settings_service.dart';
import 'addon_service.dart';
import 'stream_cache_service.dart';
import '../models/models.dart';
import '../utils/platform_helper.dart'; // compile-time conditional

// Native-only imports (not compiled on web)
import 'download_manager_native.dart'
    if (dart.library.js_interop) 'download_manager_web.dart' as _dm;

class DownloadManagerService extends ChangeNotifier {
  static const MethodChannel _notifChannel =
      MethodChannel('com.beatboss.app/downloads');
  final SettingsService _settingsService;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  // Active downloads: trackId -> progress (0-100)
  final Map<String, double> _activeDownloads = {};
  final Map<String, int> _lastNotifPercent = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final Map<String, String> _lastErrors = {};

  void _notifyProgress(String trackId, String title, String artist, int pct) {
    if (kIsWeb || !PlatformHelper.isAndroid) return;
    final prev = _lastNotifPercent[trackId];
    if (prev != null && pct < 100 && (pct - prev).abs() < 2) return;
    _lastNotifPercent[trackId] = pct;
    _notifChannel.invokeMethod('showProgress', {
      'id': trackId,
      'title': title,
      'subtitle': artist,
      'progress': pct.clamp(0, 100),
    }).catchError((_) {});
  }

  void _notifyComplete(
    String trackId,
    String title, {
    required bool success,
    String? message,
  }) {
    _lastNotifPercent.remove(trackId);
    if (kIsWeb || !PlatformHelper.isAndroid) return;
    _notifChannel.invokeMethod('complete', {
      'id': trackId,
      'title': title,
      'success': success,
      if (message != null) 'message': message,
    }).catchError((_) {});
  }

  void _notifyCancel(String trackId) {
    _lastNotifPercent.remove(trackId);
    if (kIsWeb || !PlatformHelper.isAndroid) return;
    _notifChannel.invokeMethod('cancel', {'id': trackId}).catchError((_) {});
  }

  Map<String, double> get activeDownloads => Map.unmodifiable(_activeDownloads);
  bool get hasActiveDownloads => _activeDownloads.isNotEmpty;
  String? getError(String trackId) => _lastErrors[trackId];

  /// Cancels an active download by [trackId], if running.
  void cancelDownload(String trackId) {
    final token = _cancelTokens.remove(trackId);
    if (token != null && !token.isCancelled) {
      token.cancel('Download cancelled by user');
    }
    _notifyCancel(trackId);
    if (_activeDownloads.remove(trackId) != null) {
      notifyListeners();
    }
  }

  /// Cancels all active downloads immediately.
  void cancelAllDownloads() {
    final tokens = Map<String, CancelToken>.from(_cancelTokens);
    _cancelTokens.clear();
    for (final id in tokens.keys) {
      _notifyCancel(id);
    }
    for (final token in tokens.values) {
      if (!token.isCancelled) {
        token.cancel('All downloads stopped by user');
      }
    }
    if (_activeDownloads.isNotEmpty) {
      _activeDownloads.clear();
      notifyListeners();
    }
  }

  DownloadManagerService({required SettingsService settingsService})
      : _settingsService = settingsService;

  // Set after construction; lets a download reuse a file from the stream cache.
  StreamCacheService? _streamCache;
  void attachStreamCache(StreamCacheService cache) => _streamCache = cache;

  /// Sanitize filename for safe filesystem storage
  String _sanitizeFilename(String filename) {
    return filename
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Check if track is downloaded
  bool isDownloaded(String trackId) {
    return _settingsService.isDownloaded(trackId);
  }

  /// Check if track is currently downloading
  bool isDownloading(String trackId) {
    return _activeDownloads.containsKey(trackId);
  }

  /// Get download progress (0-100)
  double? getProgress(String trackId) {
    return _activeDownloads[trackId];
  }

  /// Get local file path for track
  String? getLocalPath(String trackId) {
    return _settingsService.getLocalPath(trackId);
  }

  /// Cleanup temporary playback files on startup
  Future<void> cleanupTemporaryFiles() async {
    if (kIsWeb) return;
    try {
      final downloadPath = await _settingsService.getDownloadLocation();
      await PlatformHelper.cleanupTempFiles(downloadPath);
    } catch (e) {
      print('[DownloadManager] Cleanup error: $e');
    }
  }

  /// Download a track
  Future<bool> downloadTrack({
    required Track track,
    required String streamUrl,
    void Function(double progress)? onProgress,
    void Function(bool success, String? error)? onComplete,
  }) async {
    final trackId = track.id;
    final title = track.title;
    final artist = track.artist;
    if (_activeDownloads.containsKey(trackId)) {
      debugPrint('[Download] Track $trackId already downloading');
      return false;
    }
    _lastErrors.remove(trackId);
    if (streamUrl.trim().isEmpty) {
      const msg = 'Empty stream URL returned by provider';
      _lastErrors[trackId] = msg;
      debugPrint('[Download] Error ($title): $msg');
      onComplete?.call(false, msg);
      return false;
    }

    final safeName = _sanitizeFilename('$artist - $title');

    // 1. DASH DETECTION (High Priority)
    final bool isDash = streamUrl.startsWith('data:application/dash+xml') ||
        streamUrl.contains('.mpd') ||
        (track.addonId?.contains('dash') ??
            false); // Hint from provider logic if applicable

    if (isDash) {
      print('[Download] DASH manifest detected. Using segmented downloader.');
      final downloadDir =
          kIsWeb ? '' : await _settingsService.getDownloadLocation();
      return await _downloadDashTrack(
        track: track,
        manifestDataUri: streamUrl,
        downloadDir: downloadDir,
        safeName: safeName,
        onProgress: onProgress,
        onComplete: onComplete,
      );
    }

    // ── WEB: standard direct download ──────────────────────────────────────
    if (kIsWeb) {
      _activeDownloads[trackId] = 0;
      notifyListeners();
      try {
        final success = await _dm.triggerWebDownload(streamUrl, '$safeName.m4a',
            track: track);
        _activeDownloads.remove(trackId);
        notifyListeners();
        onComplete?.call(success, success ? null : 'Browser download failed');
        return success;
      } catch (e) {
        _activeDownloads.remove(trackId);
        notifyListeners();
        onComplete?.call(false, e.toString());
        return false;
      }
    }

    // ── NATIVE: a cached copy is moved into the downloads folder instead ────
    final cache = _streamCache;
    if (cache != null) {
      try {
        final downloadDir = await _settingsService.getDownloadLocation();
        final workDir = PlatformHelper.isAndroid
            ? await _dm.getAndroidStagingDir()
            : downloadDir;
        final promoted = await cache.promote(track,
            destDir: workDir, safeName: safeName);
        if (promoted != null) {
          print('[Download] Reused cached file: $promoted');
          try {
            await _writeMetadata(promoted, track);
          } catch (e) {
            print('[Download] Metadata error (ignored): $e');
          }
          String finalStoredPath = promoted;
          if (PlatformHelper.isAndroid) {
            final dot = promoted.lastIndexOf('.');
            final ext = dot >= 0 ? promoted.substring(dot) : '.m4a';
            finalStoredPath = await _dm.exportAndroidDownload(
              sourcePath: promoted,
              destDir: downloadDir,
              fileName: '$safeName$ext',
              mimeType: _mimeForExtension(ext),
            );
          }
          await _settingsService.registerDownload(trackId, finalStoredPath,
              track: track);
          _notifyComplete(trackId, title,
              success: true, message: 'Downloaded · $artist');
          notifyListeners();
          onComplete?.call(true, null);
          return true;
        }
      } catch (e) {
        print('[Download] Cache reuse failed, downloading instead: $e');
      }
    }

    // ── NATIVE: standard file download ──────────────────────────────────────
    await _nativeRequestPermissions();
    _activeDownloads[trackId] = 0;
    _notifyProgress(trackId, title, artist, 0);
    notifyListeners();

    try {
      final downloadDir = await _settingsService.getDownloadLocation();
      final workDir = PlatformHelper.isAndroid
          ? await _dm.getAndroidStagingDir()
          : downloadDir;
      await PlatformHelper.ensureDir(workDir);

      final tempPath =
          '$workDir${PlatformHelper.pathSeparator}$safeName.tmp';

      print('[Download] Starting: $tempPath');

      final cancelToken = CancelToken();
      _cancelTokens[trackId] = cancelToken;

      final contentType = await _dm.downloadNativeFileWithResume(
        dio: _dio,
        url: streamUrl,
        tempPath: tempPath,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          if (total > 0) {
            final progress = (received / total) * 100;
            _activeDownloads[trackId] = progress;
            _notifyProgress(trackId, title, artist, progress.round());
            onProgress?.call(progress);
            notifyListeners();
          }
        },
      );

      // 2. Detect Format & Rename
      if (!PlatformHelper.fileExists(tempPath)) {
        throw Exception('Download failed - file not found');
      }

      // Determine extension from Content-Type
      String extension = _detectExtension(contentType);

      print(
          '[Download] Detected format: $extension (ContentType: $contentType)');

      final stagedFinalPath =
          '$workDir${PlatformHelper.pathSeparator}$safeName$extension';

      // Rename .tmp -> .extension
      await PlatformHelper.renameFile(tempPath, stagedFinalPath);

      // Write Metadata (Try-Catch Wrapper)
      print('[Download] Writing metadata to $stagedFinalPath...');
      await Future.delayed(
          const Duration(milliseconds: 500)); // Wait for file handle release

      await _writeMetadata(stagedFinalPath, track);

      String finalPath = stagedFinalPath;
      if (PlatformHelper.isAndroid) {
        finalPath = await _dm.exportAndroidDownload(
          sourcePath: stagedFinalPath,
          destDir: downloadDir,
          fileName: '$safeName$extension',
          mimeType: _mimeForExtension(extension),
        );
      }

      // Register download in settings (with metadata)
      await _settingsService.registerDownload(trackId, finalPath, track: track);

      _cancelTokens.remove(trackId);
      _activeDownloads.remove(trackId);
      _notifyComplete(trackId, title,
          success: true, message: 'Downloaded · $artist');
      notifyListeners();

      print('[Download] Complete: $finalPath');
      onComplete?.call(true, null);
      return true;
    } catch (e, st) {
      final isCancelled = e is DioException && CancelToken.isCancel(e);
      final errText = isCancelled
          ? 'Download cancelled'
          : (e is DioException
              ? '${e.type.name}${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}: ${e.message ?? e.error ?? e}'
              : e.toString());
      if (!isCancelled) {
        _lastErrors[trackId] = errText;
      }
      debugPrint('[Download] FAILED "$title" ($trackId): $errText\n$st');
      _cancelTokens.remove(trackId);
      _activeDownloads.remove(trackId);
      if (isCancelled) {
        _notifyCancel(trackId);
      } else {
        _notifyComplete(trackId, title, success: false, message: errText);
      }
      notifyListeners();
      onComplete?.call(false, errText);
      return false;
    }
  }

  /// Pick a SAF directory on Android (ACTION_OPEN_DOCUMENT_TREE).
  Future<String?> pickAndroidDownloadDirectory() => _dm.pickSafDirectory();

  String _mimeForExtension(String ext) {
    switch (ext.toLowerCase()) {
      case '.flac':
        return 'audio/flac';
      case '.mp3':
        return 'audio/mpeg';
      case '.ogg':
        return 'audio/ogg';
      case '.opus':
        return 'audio/opus';
      case '.m4a':
      default:
        return 'audio/mp4';
    }
  }

  /// Helper to detect extension from Content-Type
  String _detectExtension(String? contentType) {
    if (contentType == null) return '.m4a'; // Default

    if (contentType.contains('audio/flac') ||
        contentType.contains('application/x-flac')) {
      return '.flac';
    }
    if (contentType.contains('audio/mp4') ||
        contentType.contains('audio/x-m4a')) {
      return '.m4a';
    }
    if (contentType.contains('audio/mpeg')) {
      return '.mp3';
    }
    if (contentType.contains('audio/ogg') ||
        contentType.contains('application/ogg') ||
        contentType.contains('video/ogg')) {
      return '.ogg';
    }
    if (contentType.contains('audio/opus') ||
        contentType.contains('audio/webm')) {
      // Common for YouTube streams
      return '.opus';
    }

    return '.m4a'; // Default fallback
  }

  Future<void> _nativeRequestPermissions() async {
    if (kIsWeb) return;
    // Permission requests are native-only (permission_handler)
    // We call them via the native helper to avoid dart:html/dart:io conflicts
    await _dm.requestNativePermissions(
      isAndroid: PlatformHelper.isAndroid,
      isIOS: PlatformHelper.isIOS,
    );
  }

  Future<void> _writeMetadata(String filePath, Track track) async {
    if (kIsWeb) return;
    // Delegated to native-only helper (audiotags/FlacUtils)
    await _dm.writeNativeMetadata(filePath, track, _dio);
  }

  Future<bool> _downloadDashTrack({
    required Track track,
    required String manifestDataUri,
    required String downloadDir,
    required String safeName,
    void Function(double progress)? onProgress,
    void Function(bool success, String? error)? onComplete,
  }) async {
    if (kIsWeb) {
      return _dm.downloadDashTrack(
        track: track,
        manifestDataUri: manifestDataUri,
        downloadDir: downloadDir,
        safeName: safeName,
        settingsService: _settingsService,
        dio: _dio,
        activeDownloads: _activeDownloads,
        notifyCallback: notifyListeners,
        onProgress: onProgress,
        onComplete: onComplete,
      );
    }
    if (!kIsWeb) {
      _notifyProgress(track.id, track.title, track.artist, 0);
    }
    return _dm.downloadDashTrack(
      track: track,
      manifestDataUri: manifestDataUri,
      downloadDir: downloadDir,
      safeName: safeName,
      settingsService: _settingsService,
      dio: _dio,
      activeDownloads: _activeDownloads,
      notifyCallback: notifyListeners,
      onProgress: (p) {
        _notifyProgress(track.id, track.title, track.artist, p.round());
        onProgress?.call(p);
      },
      onComplete: (ok, err) {
        _notifyComplete(
          track.id,
          track.title,
          success: ok,
          message: ok ? 'Downloaded · ${track.artist}' : err,
        );
        onComplete?.call(ok, err);
      },
    );
  }

  /// Delete a downloaded track
  Future<bool> deleteDownload(String trackId) async {
    if (kIsWeb) return false;
    final path = _settingsService.getLocalPath(trackId);
    if (path == null) return false;
    try {
      if (path.startsWith('content://')) {
        await _dm.deleteContentUri(path);
      } else {
        PlatformHelper.deleteFile(path);
      }
      await _settingsService.unregisterDownload(trackId);
      notifyListeners();
      return true;
    } catch (e) {
      print('[Download] Delete error: $e');
      return false;
    }
  }

  // ========== Background Batch Download Runner ==========

  bool _isBatchDownloading = false;
  bool _isBatchBackgrounded = false;
  bool _batchStopRequested = false;
  int _batchCompleted = 0;
  int _batchFailed = 0;
  int _batchTotal = 0;
  String _batchStatus = '';

  bool get isBatchDownloading => _isBatchDownloading;
  bool get isBatchBackgrounded => _isBatchBackgrounded;
  bool get batchStopRequested => _batchStopRequested;
  int get batchCompleted => _batchCompleted;
  int get batchFailed => _batchFailed;
  int get batchTotal => _batchTotal;
  String get batchStatus => _batchStatus;
  double get batchProgress =>
      _batchTotal > 0 ? (_batchCompleted + _batchFailed) / _batchTotal : 0.0;

  void setBatchBackgrounded(bool value) {
    if (_isBatchBackgrounded != value) {
      _isBatchBackgrounded = value;
      notifyListeners();
    }
  }

  void stopBatchDownload() {
    _batchStopRequested = true;
    _batchStatus = 'Stopping...';
    cancelAllDownloads();
    notifyListeners();
  }

  void dismissBatchStatus() {
    if (!_isBatchDownloading) {
      _isBatchBackgrounded = false;
      _batchStopRequested = false;
      _batchCompleted = 0;
      _batchFailed = 0;
      _batchTotal = 0;
      _batchStatus = '';
      notifyListeners();
    }
  }

  bool _looksRateLimited(String message) {
    final lower = message.toLowerCase();
    return lower.contains('429') ||
        lower.contains('too many requests') ||
        lower.contains('rate limit') ||
        lower.contains('rate-limit') ||
        lower.contains('ratelimit') ||
        lower.contains('quota');
  }

  /// Runs a playlist/batch download in a worker pool managed by this service
  /// so it continues seamlessly even when the dialog is closed/backgrounded.
  Future<void> startBatchDownload({
    required List<Track> tracks,
    required AddonService addonService,
    int concurrency = 5,
    String? primaryAddonId,
    int rateLimitWaitSeconds = 10,
    int maxRetries = 3,
  }) async {
    if (_isBatchDownloading || tracks.isEmpty) return;

    final workers = concurrency.clamp(1, 10);
    final retries = maxRetries.clamp(1, 10);
    final waitSec = rateLimitWaitSeconds.clamp(1, 120);

    _isBatchDownloading = true;
    _isBatchBackgrounded = false;
    _batchStopRequested = false;
    _batchCompleted = 0;
    _batchFailed = 0;
    _batchTotal = tracks.length;
    _batchStatus = 'Starting batch download...';
    notifyListeners();

    int nextIndex = 0;

    Future<void> runWorker() async {
      while (!_batchStopRequested) {
        final idx = nextIndex++;
        if (idx >= tracks.length) return;
        final track = tracks[idx];
        final addonToUse = primaryAddonId ?? track.addonId;

        bool succeeded = false;
        for (int attempt = 1;
            attempt <= retries && !_batchStopRequested;
            attempt++) {
          try {
            _batchStatus = attempt == 1
                ? 'Downloading ${track.title}'
                : 'Retrying ${track.title} ($attempt/$retries)';
            notifyListeners();

            final streamResult = await addonService.getStreamResult(
              track.addonTrackId ?? track.id,
              addonId: addonToUse,
              isrc: track.isrc,
              title: track.title,
              artist: track.artist,
            );
            final streamUrl = streamResult?.url;
            if (streamUrl == null || streamUrl.isEmpty) {
              throw Exception('Empty stream URL returned');
            }

            final ok = await downloadTrack(
              track: streamResult!.enrichTrack(track),
              streamUrl: streamUrl,
            );
            if (ok) {
              succeeded = true;
              break;
            }
            final errText = _lastErrors[track.id] ?? 'Download failed';
            if (_looksRateLimited(errText) &&
                attempt < retries &&
                !_batchStopRequested) {
              _batchStatus =
                  'Rate limited - waiting ${waitSec}s (${track.title})';
              notifyListeners();
              await Future<void>.delayed(Duration(seconds: waitSec));
              continue;
            }
          } catch (e) {
            final msg = e.toString();
            if (_looksRateLimited(msg) &&
                attempt < retries &&
                !_batchStopRequested) {
              _batchStatus =
                  'Rate limited - waiting ${waitSec}s (${track.title})';
              notifyListeners();
              await Future<void>.delayed(Duration(seconds: waitSec));
              continue;
            }
          }
          if (!succeeded && attempt < retries && !_batchStopRequested) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }

        if (_batchStopRequested) return;
        if (succeeded) {
          _batchCompleted++;
        } else {
          _batchFailed++;
        }
        notifyListeners();
      }
    }

    await Future.wait(List.generate(
      workers < tracks.length ? workers : tracks.length,
      (_) => runWorker(),
    ));

    _isBatchDownloading = false;
    _batchStatus = _batchStopRequested
        ? 'Stopped ($_batchCompleted done, $_batchFailed failed)'
        : 'Done: $_batchCompleted downloaded, $_batchFailed skipped/failed';
    notifyListeners();
  }
}
