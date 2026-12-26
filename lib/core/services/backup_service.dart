import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../utils/hive/hive_provider.dart';
import 'addon_service.dart';
import 'history_service.dart';
import 'js_plugin_service.dart';
import 'local_library_service.dart';
import 'settings_service.dart';

class BbdatBackupPreview {
  final DateTime? exportedAt;
  final bool hasLibraries;
  final bool hasAddons;
  final bool hasUserData;
  final Map<String, dynamic> sections;

  const BbdatBackupPreview({
    required this.exportedAt,
    required this.hasLibraries,
    required this.hasAddons,
    required this.hasUserData,
    required this.sections,
  });
}

/// Exports and imports BeatBoss `.bbdat` backup archives (GZip-compressed JSON)
/// containing selectable Libraries, Addons/Plugins, and Saved User Data.
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  static const String _formatTag = 'beatboss_backup';
  static const int _formatVersion = 1;

  static const _settingsBoxName = 'beatboss_settings';
  static const _libMetaBoxName = 'local_libraries_meta';
  static const _libTracksBoxName = 'local_library_tracks';
  static const _libFavsBoxName = 'local_favorites';
  static const _libAlbumsBoxName = 'local_saved_albums';
  static const _jsPluginsBoxName = 'js_plugins_box';
  static const _jsStorageBoxName = 'js_plugin_storage_box';

  static const Set<String> _addonSettingsExactKeys = {
    'addons_list',
    'installed_addons',
    'active_addon_id',
    'removed_builtins',
    'removed_builtin_addons',
    'addon_display_names',
    'addon_notifications_enabled',
    'disabled_addons',
    'disabled_addon_catalog_shelves',
  };

  /// Device/OS-specific download & cache path keys that must not be exported
  /// or overwritten across devices.
  static const Set<String> _excludedDeviceKeys = {
    'download_location',
    'downloaded_tracks',
    'downloaded_tracks_meta',
    'stream_cache_index',
    'custom_fonts',
  };

  static bool _isAddonSettingsKey(String k) =>
      _addonSettingsExactKeys.contains(k) ||
      k.startsWith('addon_') ||
      k.startsWith('addonSettings_');

  static bool _isUserDataSettingsKey(String k) =>
      !_isAddonSettingsKey(k) && !_excludedDeviceKeys.contains(k);

  Future<Box> _openBox(String name) async {
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Map<String, dynamic> _dumpBox(
    Box box, {
    bool Function(String key)? filter,
  }) {
    final out = <String, dynamic>{};
    for (final key in box.keys) {
      final k = key.toString();
      if (filter != null && !filter(k)) continue;
      final val = box.get(key);
      out[k] = _jsonSafe(val);
    }
    return out;
  }

  dynamic _jsonSafe(dynamic v) {
    if (v == null || v is bool || v is num || v is String) return v;
    if (v is List) return v.map(_jsonSafe).toList();
    if (v is Map) {
      return v.map((k, val) => MapEntry(k.toString(), _jsonSafe(val)));
    }
    return v.toString();
  }

  Future<Uint8List> exportToBytes({
    required bool includeLibraries,
    required bool includeAddons,
    required bool includeUserData,
    HistoryService? historyService,
  }) async {
    final sections = <String, dynamic>{};

    if (includeLibraries) {
      final metaBox = await _openBox(_libMetaBoxName);
      final tracksBox = await _openBox(_libTracksBoxName);
      final favsBox = await _openBox(_libFavsBoxName);
      final albumsBox = await _openBox(_libAlbumsBoxName);
      sections['libraries'] = {
        'meta': _dumpBox(metaBox),
        'tracks': _dumpBox(tracksBox),
        'favorites': _dumpBox(favsBox),
        'albums': _dumpBox(albumsBox),
      };
    }

    if (includeAddons) {
      final settingsBox = await _openBox(_settingsBoxName);
      final jsPluginsBox = await _openBox(_jsPluginsBoxName);
      final jsStorageBox = await _openBox(_jsStorageBoxName);
      final addonSecrets = await SettingsService.readExportableAddonSecrets();
      sections['addons'] = {
        'settings': _dumpBox(settingsBox, filter: _isAddonSettingsKey),
        if (addonSecrets.isNotEmpty) 'addonSecrets': addonSecrets,
        'jsPlugins': _dumpBox(jsPluginsBox),
        'jsPluginStorage': _dumpBox(jsStorageBox),
      };
    }

    if (includeUserData) {
      final settingsBox = await _openBox(_settingsBoxName);
      sections['userData'] = {
        'settings': _dumpBox(
          settingsBox,
          filter: _isUserDataSettingsKey,
        ),
        if (historyService != null) ...{
          'recentlyPlayed':
              historyService.recentlyPlayed.map((t) => t.toJson()).toList(),
          'recentSearches': List<String>.from(historyService.recentSearches),
        },
      };
    }

    final payload = <String, dynamic>{
      'format': _formatTag,
      'version': _formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'sections': sections,
    };

    final jsonBytes = utf8.encode(jsonEncode(payload));
    final gz = GZipEncoder().encode(jsonBytes);
    if (gz == null) {
      throw Exception('Failed to compress backup data');
    }
    return Uint8List.fromList(gz);
  }

  BbdatBackupPreview parseBytes(Uint8List bytes) {
    List<int> raw;
    try {
      raw = GZipDecoder().decodeBytes(bytes);
    } catch (_) {
      // Allow plain JSON .bbdat as fallback
      raw = bytes;
    }
    final decoded = jsonDecode(utf8.decode(raw));
    if (decoded is! Map || decoded['format'] != _formatTag) {
      throw Exception('Invalid .bbdat backup file');
    }
    final sections = decoded['sections'] is Map
        ? Map<String, dynamic>.from(decoded['sections'] as Map)
        : const <String, dynamic>{};

    return BbdatBackupPreview(
      exportedAt: DateTime.tryParse(decoded['exportedAt']?.toString() ?? ''),
      hasLibraries: sections['libraries'] is Map,
      hasAddons: sections['addons'] is Map,
      hasUserData: sections['userData'] is Map,
      sections: sections,
    );
  }

  Future<void> restoreFromPreview(
    BbdatBackupPreview preview, {
    required bool restoreLibraries,
    required bool restoreAddons,
    required bool restoreUserData,
    required SettingsService settingsService,
    required LocalLibraryService localLibraryService,
    required AddonService addonService,
    HistoryService? historyService,
  }) async {
    if (restoreLibraries && preview.sections['libraries'] is Map) {
      final lib = Map<String, dynamic>.from(
          preview.sections['libraries'] as Map);
      await _restoreBox(_libMetaBoxName, lib['meta']);
      await _restoreBox(_libTracksBoxName, lib['tracks']);
      await _restoreBox(_libFavsBoxName, lib['favorites']);
      await _restoreBox(_libAlbumsBoxName, lib['albums']);
      localLibraryService.reloadFromStorage();
    }

    if (restoreAddons && preview.sections['addons'] is Map) {
      final addons =
          Map<String, dynamic>.from(preview.sections['addons'] as Map);
      final settingsBox = await _openBox(_settingsBoxName);
      final oldAddonKeys = settingsBox.keys
          .where((k) => _isAddonSettingsKey(k.toString()))
          .toList(growable: false);
      await settingsBox.deleteAll(oldAddonKeys);
      if (addons['settings'] is Map) {
        final map = Map<String, dynamic>.from(addons['settings'] as Map);
        for (final entry in map.entries) {
          await settingsBox.put(entry.key, entry.value);
        }
      }
      if (addons['addonSecrets'] is Map) {
        await settingsService.restoreAddonSecrets(
          Map<String, dynamic>.from(addons['addonSecrets'] as Map),
        );
      }
      await _restoreBox(_jsPluginsBoxName, addons['jsPlugins']);
      await _restoreBox(_jsStorageBoxName, addons['jsPluginStorage']);
      await JsPluginService.instance.init(
        settingsService: settingsService,
        addonService: addonService,
      );
      await addonService.initAddons();
    }

    if (restoreUserData && preview.sections['userData'] is Map) {
      final userData =
          Map<String, dynamic>.from(preview.sections['userData'] as Map);
      final settingsBox = await _openBox(_settingsBoxName);
      final incomingSettings = userData['settings'] is Map
          ? Map<String, dynamic>.from(userData['settings'] as Map)
          : const <String, dynamic>{};

      // Preserve onboarding-configured feature toggles if an older backup
      // doesn't explicitly include them.
      const preserveIfMissingKeys = {
        'onboarding_completed',
        'discovery_page_enabled',
        'discovery_provider',
        'undock_search_button',
        'hide_dock_on_scroll',
        'hrir_enabled',
        'hrir_path',
        'hrir_name',
        'hrir_channels',
        'hrir_sample_rate',
      };

      final oldUserKeys = settingsBox.keys
          .where((k) {
            final key = k.toString();
            if (!_isUserDataSettingsKey(key)) return false;
            if (preserveIfMissingKeys.contains(key) &&
                !incomingSettings.containsKey(key)) {
              return false;
            }
            return true;
          })
          .toList(growable: false);
      await settingsBox.deleteAll(oldUserKeys);
      for (final entry in incomingSettings.entries) {
        if (_excludedDeviceKeys.contains(entry.key)) continue;
        await settingsBox.put(entry.key, entry.value);
      }
      if (historyService != null) {
        await historyService.restoreFromBackup(
          recentlyPlayed: userData['recentlyPlayed'] as List?,
          recentSearches: userData['recentSearches'] as List?,
        );
      }
      await settingsService.reloadFromStorage();
    }
  }

  Future<void> _restoreBox(String boxName, dynamic rawMap) async {
    final box = await _openBox(boxName);
    await box.clear();
    if (rawMap is Map) {
      for (final entry in rawMap.entries) {
        await box.put(entry.key.toString(), entry.value);
      }
    }
  }
}

