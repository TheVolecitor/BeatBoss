import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'platform_helper.dart';
import 'safe_secret_fallback_web.dart'
    if (dart.library.io) 'safe_secret_fallback_io.dart';

/// Wraps [FlutterSecureStorage] so missing/locked Linux keyrings (e.g. inside
/// an AppImage without an active `libsecret` daemon) fall back cleanly to a
/// local support-directory store instead of crashing the process.
class SafeSecretStore {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final Map<String, String> _fallbackCache = {};
  static bool _fallbackLoaded = false;

  static Future<void> _ensureFallbackLoaded() async {
    if (_fallbackLoaded) return;
    _fallbackLoaded = true;
    final loaded = await loadFallbackSecrets();
    _fallbackCache.addAll(loaded);
  }

  static Future<void> write({
    required String key,
    required String value,
  }) async {
    if (isSandboxedFlatpak()) {
      await _ensureFallbackLoaded();
      _fallbackCache[key] = value;
      await saveFallbackSecrets(_fallbackCache);
      return;
    }
    try {
      await _storage.write(key: key, value: value);
      return;
    } catch (e) {
      if (!kIsWeb && PlatformHelper.isLinux) {
        await _ensureFallbackLoaded();
        _fallbackCache[key] = value;
        await saveFallbackSecrets(_fallbackCache);
        return;
      }
      rethrow;
    }
  }

  static Future<String?> read({required String key}) async {
    if (isSandboxedFlatpak()) {
      await _ensureFallbackLoaded();
      return _fallbackCache[key];
    }
    try {
      final val = await _storage.read(key: key);
      if (val != null) return val;
      if (!kIsWeb && PlatformHelper.isLinux) {
        await _ensureFallbackLoaded();
        return _fallbackCache[key];
      }
      return null;
    } catch (e) {
      if (!kIsWeb && PlatformHelper.isLinux) {
        await _ensureFallbackLoaded();
        return _fallbackCache[key];
      }
      rethrow;
    }
  }

  static Future<void> delete({required String key}) async {
    if (!isSandboxedFlatpak()) {
      try {
        await _storage.delete(key: key);
      } catch (e) {
        if (kIsWeb || !PlatformHelper.isLinux) {
          rethrow;
        }
      }
    }
    if (!kIsWeb && PlatformHelper.isLinux) {
      await _ensureFallbackLoaded();
      if (_fallbackCache.remove(key) != null) {
        await saveFallbackSecrets(_fallbackCache);
      }
    }
  }
}

