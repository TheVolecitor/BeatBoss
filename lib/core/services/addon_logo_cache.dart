import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../utils/hive/hive_provider.dart';

/// Persistent cache for installed addon logos.
///
/// Logos stay cached in both RAM and a dedicated Hive box across restarts so
/// they are not re-fetched every time Addons or Search opens. Only explicit
/// [invalidate] calls (when an addon is reloaded or uninstalled) remove them.
class AddonLogoCache {
  AddonLogoCache._();

  static final AddonLogoCache instance = AddonLogoCache._();

  static const String _boxName = 'addon_logos_cache';

  final Map<String, Uint8List> _mem = {};
  final Map<String, Future<Uint8List?>> _inFlight = {};
  Box<dynamic>? _box;
  Future<Box<dynamic>?>? _boxOpening;

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
  ));

  String _memKey(String addonId, String url) => '$addonId|$url';

  Future<Box<dynamic>?> _ensureBox() async {
    if (_box != null && _box!.isOpen) return _box;
    return _boxOpening ??= () async {
      try {
        final box = await Hive.openBox<dynamic>(_boxName);
        _box = box;
        // Warm in-memory map on first open so subsequent frames render sync.
        for (final key in box.keys) {
          if (key is String && key.startsWith('url:')) {
            final addonId = key.substring(4);
            final url = box.get(key);
            final rawBytes = box.get('bytes:$addonId');
            if (url is String && rawBytes is List<int> && rawBytes.isNotEmpty) {
              final bytes = rawBytes is Uint8List
                  ? rawBytes
                  : Uint8List.fromList(rawBytes);
              _mem[_memKey(addonId, url)] = bytes;
            }
          }
        }
        return box;
      } catch (_) {
        return null;
      } finally {
        _boxOpening = null;
      }
    }();
  }

  /// Synchronous RAM lookup (no async flash when already cached this session).
  Uint8List? getCachedSync(String addonId, String url) =>
      _mem[_memKey(addonId, url)];

  /// Returns cached logo bytes from RAM or persistent Hive cache, fetching over
  /// the network only if missing or if the addon's icon URL changed.
  Future<Uint8List?> getOrFetch(String addonId, String url) async {
    if (url.isEmpty) return null;
    final key = _memKey(addonId, url);
    final memHit = _mem[key];
    if (memHit != null) return memHit;

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = () async {
      try {
        final box = await _ensureBox();
        if (box != null) {
          final storedUrl = box.get('url:$addonId');
          final rawBytes = box.get('bytes:$addonId');
          if (storedUrl == url &&
              rawBytes is List<int> &&
              rawBytes.isNotEmpty) {
            final bytes = rawBytes is Uint8List
                ? rawBytes
                : Uint8List.fromList(rawBytes);
            _mem[key] = bytes;
            return bytes;
          }
        }

        final resp = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final data = resp.data;
        if (resp.statusCode == 200 && data != null && data.isNotEmpty) {
          final bytes =
              data is Uint8List ? data : Uint8List.fromList(data);
          _mem[key] = bytes;
          if (box != null && box.isOpen) {
            await box.put('url:$addonId', url);
            await box.put('bytes:$addonId', bytes);
          }
          return bytes;
        }
      } catch (_) {
        // Ignore transient network failures; caller renders fallback icon.
      } finally {
        _inFlight.remove(key);
      }
      return null;
    }();

    _inFlight[key] = future;
    return future;
  }

  /// Warms RAM from Hive and prefetches any missing remote logos in background.
  Future<void> prewarm(Iterable<({String id, String? icon})> entries) async {
    await _ensureBox();
    final tasks = <Future<void>>[];
    for (final e in entries) {
      final url = e.icon;
      if (url != null && url.isNotEmpty && !url.startsWith('assets/')) {
        tasks.add(getOrFetch(e.id, url).then((_) {}));
      }
    }
    if (tasks.isNotEmpty) {
      await Future.wait(tasks);
    }
  }

  /// Drops cached logo bytes for [addonId] (called on reload / uninstall).
  Future<void> invalidate(String addonId) async {
    final prefix = '$addonId|';
    _mem.removeWhere((k, _) => k.startsWith(prefix));
    final box = await _ensureBox();
    if (box != null && box.isOpen) {
      await box.delete('url:$addonId');
      await box.delete('bytes:$addonId');
    }
  }
}
