import 'package:flutter/foundation.dart';
import 'package:flutter_log_handler/flutter_log_handler.dart';

import 'update_service.dart';

/// On-demand wrapper around [LogServiceHive] and [CrashWrapper].
/// Stays completely idle (no Hive log box opened, no crash hooks installed)
/// until the user enables diagnostic logging.
class DiagnosticLogService {
  static bool _initialized = false;
  static bool _enabled = false;

  static bool get isInitialized => _initialized;
  static bool get isEnabled => _enabled;

  static Future<void> initIfEnabled(bool enabled) async {
    _enabled = enabled;
    if (!enabled || _initialized) return;

    try {
      SessionManager.startSession();
      LogContext.setEnvironment(
        flavor: kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug'),
        appVersion: UpdateService.currentVersion,
        platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
      );
      await LogServiceHive.init(
        LogConfig(
          retentionDays: 7,
          enableConsoleLog: !kReleaseMode,
          sensitiveKeys: [
            'password',
            'token',
            'apiKey',
            'cookie',
            'authorization',
          ],
          ignoreInfoLogs: false,
        ),
      );
      CrashWrapper.initialize(logService: LogServiceHive.to);
      _initialized = true;
      logInfo('Diagnostic logging enabled (v${UpdateService.currentVersion})');
    } catch (e) {
      debugPrint('DiagnosticLogService init error: $e');
    }
  }

  static void setEnabled(bool enabled) {
    _enabled = enabled;
    if (enabled && !_initialized) {
      initIfEnabled(true);
    }
  }

  static void logInfo(String message) {
    if (!_enabled || !_initialized) return;
    try {
      LogServiceHive.to.logEvent(
        message: message,
        level: LogLevelHive.info,
      );
    } catch (_) {}
  }

  static void logWarning(String message) {
    if (!_enabled || !_initialized) return;
    try {
      LogServiceHive.to.logEvent(
        message: message,
        level: LogLevelHive.warning,
      );
    } catch (_) {}
  }

  static void logError(String message, [Object? stackTrace]) {
    if (!_enabled || !_initialized) return;
    try {
      LogServiceHive.to.logEvent(
        message: message,
        stackTrace: stackTrace?.toString(),
        level: LogLevelHive.error,
      );
    } catch (_) {}
  }

  static Future<List<AppLogHive>> fetchLogs({
    int limit = 500,
    LogLevelHive? level,
  }) async {
    if (!_initialized) return const [];
    try {
      return await LogServiceHive.to
          .streamLogsPaginated(offset: 0, limit: limit, level: level)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearLogs() async {
    if (!_initialized) return;
    try {
      await LogServiceHive.to.clearLogs();
    } catch (_) {}
  }
}

