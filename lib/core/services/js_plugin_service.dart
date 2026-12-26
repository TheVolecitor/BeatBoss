import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';

import '../models/addon_models.dart';
import '../utils/hive/hive_provider.dart';
import 'addon_service.dart';
import 'js_plugin_handler.dart';
import 'settings_service.dart';

class JsRepoPluginEntry {
  final String id;
  final String name;
  final String version;
  final String? description;
  final String? icon;
  final List<String> resources;
  final String? manifestUrl;
  final String? scriptUrl;
  final String? bundleUrl;

  const JsRepoPluginEntry({
    required this.id,
    required this.name,
    required this.version,
    this.description,
    this.icon,
    this.resources = const ['search', 'stream'],
    this.manifestUrl,
    this.scriptUrl,
    this.bundleUrl,
  });

  factory JsRepoPluginEntry.fromJson(
    Map<String, dynamic> json, {
    required String repoBaseUrl,
  }) {
    String? resolveRel(dynamic raw) {
      final s = raw?.toString().trim();
      if (s == null || s.isEmpty) return null;
      final uri = Uri.tryParse(s);
      if (uri != null && uri.hasScheme) return s;
      return Uri.parse(repoBaseUrl).resolve(s).toString();
    }

    return JsRepoPluginEntry(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? json['id']?.toString() ?? 'Plugin',
      version: json['version']?.toString() ?? '1.0.0',
      description: json['description']?.toString(),
      icon: resolveRel(json['icon']),
      resources: (json['resources'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['search', 'stream'],
      manifestUrl: resolveRel(json['manifestUrl'] ?? json['manifest']),
      scriptUrl: resolveRel(json['scriptUrl'] ?? json['script'] ?? json['main']),
      bundleUrl: resolveRel(json['bundleUrl'] ?? json['bundle'] ?? json['zip']),
    );
  }
}

class JsPluginRepo {
  final String url;
  final String name;
  final List<JsRepoPluginEntry> plugins;

  const JsPluginRepo({
    required this.url,
    required this.name,
    required this.plugins,
  });
}

class _StoredJsPlugin {
  final AddonManifest manifest;
  final String code;
  final String? sourceUrl;

  const _StoredJsPlugin({
    required this.manifest,
    required this.code,
    this.sourceUrl,
  });

  Map<String, dynamic> toJson() => {
        'manifest': manifest.toJson(),
        'code': code,
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
      };

  factory _StoredJsPlugin.fromJson(Map<String, dynamic> json) =>
      _StoredJsPlugin(
        manifest: AddonManifest.fromJson(
            Map<String, dynamic>.from(json['manifest'] as Map)),
        code: json['code']?.toString() ?? '',
        sourceUrl: json['sourceUrl']?.toString(),
      );
}

/// Manages sandboxed JS plugins (8spine-style modules) installed from
/// repositories, direct URLs, or local `.bbplugin`/`.zip`/`.js` files.
class JsPluginService {
  JsPluginService._();
  static final JsPluginService instance = JsPluginService._();

  static const _pluginsBoxName = 'js_plugins_box';
  static const _storageBoxName = 'js_plugin_storage_box';
  static const _reposKey = '__saved_repos__';

  Box? _pluginsBox;
  Box? _storageBox;
  SettingsService? _settings;
  AddonService? _addons;

  final Map<String, JsPluginHandler> _handlers = {};
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ));

  Future<void> init({
    required SettingsService settingsService,
    required AddonService addonService,
  }) async {
    _settings = settingsService;
    _addons = addonService;
    _pluginsBox ??= await Hive.openBox(_pluginsBoxName);
    _storageBox ??= await Hive.openBox(_storageBoxName);

    for (final key in _pluginsBox!.keys) {
      if (key == _reposKey) continue;
      final raw = _pluginsBox!.get(key);
      if (raw is! String || raw.isEmpty) continue;
      try {
        final stored = _StoredJsPlugin.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map));
        if (stored.manifest.id.isEmpty ||
            stored.code.isEmpty ||
            AddonService.reservedBuiltinIds.contains(stored.manifest.id)) {
          continue;
        }
        final handler = _createHandler(stored.manifest, stored.code);
        _handlers[stored.manifest.id] = handler;
        addonService.registerUserHandler(stored.manifest.id, handler);
      } catch (e) {
        print('[JsPluginService] Failed to load plugin $key: $e');
      }
    }
  }

  JsPluginHandler _createHandler(AddonManifest manifest, String code) {
    final id = manifest.id;
    return JsPluginHandler(
      manifest: manifest,
      code: code,
      settingsService: _settings!,
      dio: _dio,
      storageGet: (k) async => _storageBox?.get('$id::$k')?.toString(),
      storageSet: (k, v) async => await _storageBox?.put('$id::$k', v),
      storageRemove: (k) async => await _storageBox?.delete('$id::$k'),
      storageClear: () async {
        final box = _storageBox;
        if (box == null) return;
        final prefix = '$id::';
        final keys = box.keys
            .where((k) => k.toString().startsWith(prefix))
            .toList(growable: false);
        await box.deleteAll(keys);
      },
    );
  }

  bool isJsPlugin(String addonId) => _handlers.containsKey(addonId);

  List<String> getSavedRepos() {
    final raw = _pluginsBox?.get(_reposKey);
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  Future<void> addSavedRepo(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    final list = getSavedRepos();
    if (!list.contains(clean)) {
      list.add(clean);
      await _pluginsBox?.put(_reposKey, list);
    }
  }

  Future<void> removeSavedRepo(String url) async {
    final list = getSavedRepos()..remove(url);
    await _pluginsBox?.put(_reposKey, list);
  }

  Future<JsPluginRepo> fetchRepo(String repoUrl) async {
    final cleanUrl = repoUrl.trim();
    final res = await _dio.get<dynamic>(
      cleanUrl,
      options: Options(responseType: ResponseType.plain),
    );
    if (res.statusCode != 200 || res.data == null) {
      throw Exception('Failed to fetch repo (${res.statusCode})');
    }
    final decoded = jsonDecode(res.data.toString());
    String name = Uri.tryParse(cleanUrl)?.host ?? 'Plugin Repo';
    List<dynamic> rawPlugins;
    if (decoded is List) {
      rawPlugins = decoded;
    } else if (decoded is Map) {
      name = decoded['name']?.toString() ?? name;
      rawPlugins = (decoded['plugins'] as List?) ??
          (decoded['modules'] as List?) ??
          (decoded['addons'] as List?) ??
          const [];
    } else {
      throw Exception('Invalid repository JSON format');
    }

    final entries = rawPlugins
        .whereType<Map>()
        .map((m) => JsRepoPluginEntry.fromJson(
              Map<String, dynamic>.from(m),
              repoBaseUrl: cleanUrl,
            ))
        .where((e) => e.id.isNotEmpty)
        .toList();
    await addSavedRepo(cleanUrl);
    return JsPluginRepo(url: cleanUrl, name: name, plugins: entries);
  }

  Future<AddonManifest> installRepoEntry(JsRepoPluginEntry entry) async {
    if (entry.bundleUrl != null && entry.bundleUrl!.isNotEmpty) {
      return installFromUrl(entry.bundleUrl!);
    }
    if (entry.manifestUrl != null && entry.manifestUrl!.isNotEmpty) {
      return installFromUrl(entry.manifestUrl!, scriptUrlOverride: entry.scriptUrl);
    }
    if (entry.scriptUrl != null && entry.scriptUrl!.isNotEmpty) {
      return installFromUrl(entry.scriptUrl!);
    }
    throw Exception('Repo entry "${entry.name}" has no manifest, script, or bundle URL');
  }

  Future<AddonManifest> installFromUrl(
    String url, {
    String? scriptUrlOverride,
  }) async {
    final clean = url.trim();
    final lower = clean.toLowerCase();
    if (lower.endsWith('.zip') || lower.endsWith('.bbplugin')) {
      final res = await _dio.get<List<int>>(
        clean,
        options: Options(responseType: ResponseType.bytes),
      );
      if (res.statusCode != 200 || res.data == null) {
        throw Exception('Failed to download plugin bundle');
      }
      return installFromBytes(
        Uint8List.fromList(res.data!),
        fileName: Uri.parse(clean).pathSegments.lastOrNull ?? 'plugin.bbplugin',
        sourceUrl: clean,
      );
    }

    final res = await _dio.get<String>(
      clean,
      options: Options(responseType: ResponseType.plain),
    );
    if (res.statusCode != 200 || res.data == null) {
      throw Exception('Failed to fetch plugin from $clean');
    }
    final text = res.data!;

    // Single .js file with //@manifest {...}
    if (lower.endsWith('.js') || !text.trimLeft().startsWith('{')) {
      return _installFromSingleJs(text, sourceUrl: clean);
    }

    // manifest.json URL
    final rawMap = Map<String, dynamic>.from(jsonDecode(text) as Map);
    final baseUri = Uri.parse(clean);
    final scriptRef = scriptUrlOverride ??
        rawMap['scriptUrl']?.toString() ??
        rawMap['main']?.toString() ??
        'index.js';
    final scriptUri = baseUri.resolve(scriptRef).toString();
    final scriptRes = await _dio.get<String>(
      scriptUri,
      options: Options(responseType: ResponseType.plain),
    );
    if (scriptRes.statusCode != 200 || scriptRes.data == null) {
      throw Exception('Failed to fetch plugin script from $scriptUri');
    }
    return _installParsed(rawMap, scriptRes.data!, sourceUrl: clean);
  }

  Future<AddonManifest> installFromBytes(
    Uint8List bytes, {
    required String fileName,
    String? sourceUrl,
  }) async {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.js')) {
      return _installFromSingleJs(utf8.decode(bytes), sourceUrl: sourceUrl);
    }

    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? manifestFile;
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = f.name.split('/').last.toLowerCase();
      if (name == 'manifest.json') {
        manifestFile = f;
        break;
      }
    }
    if (manifestFile == null) {
      throw Exception('Plugin archive is missing manifest.json');
    }
    final manifestMap = Map<String, dynamic>.from(
      jsonDecode(utf8.decode(manifestFile.content as List<int>)) as Map,
    );
    final entryName = (manifestMap['main']?.toString() ?? 'index.js').split('/').last;
    ArchiveFile? scriptFile;
    for (final f in archive) {
      if (!f.isFile) continue;
      final base = f.name.split('/').last;
      if (base == entryName || base == 'index.js') {
        scriptFile = f;
        if (base == entryName) break;
      }
    }
    if (scriptFile == null) {
      throw Exception('Plugin archive is missing "$entryName"');
    }
    final code = utf8.decode(scriptFile.content as List<int>);
    return _installParsed(manifestMap, code, sourceUrl: sourceUrl);
  }

  Future<AddonManifest> _installFromSingleJs(
    String code, {
    String? sourceUrl,
  }) async {
    final lineMatch = RegExp(r'^\s*//@manifest\s+(\{.*\})', multiLine: true)
        .firstMatch(code);
    final blockMatch = RegExp(r'/\*\s*@manifest\s*(\{[\s\S]*?\})\s*\*/')
        .firstMatch(code);
    final rawJson = lineMatch?.group(1) ?? blockMatch?.group(1);
    if (rawJson == null) {
      throw Exception(
        'Single .js plugin must start with //@manifest {...} or /* @manifest {...} */',
      );
    }
    final manifestMap = Map<String, dynamic>.from(jsonDecode(rawJson) as Map);
    return _installParsed(manifestMap, code, sourceUrl: sourceUrl);
  }

  Future<AddonManifest> _installParsed(
    Map<String, dynamic> rawManifest,
    String code, {
    String? sourceUrl,
  }) async {
    final id = rawManifest['id']?.toString().trim() ?? '';
    final name = rawManifest['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) {
      throw Exception('Plugin manifest must include "id" and "name"');
    }
    if (AddonService.reservedBuiltinIds.contains(id)) {
      throw Exception('Plugin ID "$id" is reserved for a built-in service');
    }
    final resources = (rawManifest['resources'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const ['search', 'stream'];
    final manifest = AddonManifest.fromEclipseJson(
      {
        ...rawManifest,
        'resources': resources,
      },
      baseUrl: sourceUrl ?? 'js-plugin://$id',
      addonType: AddonType.user,
    );

    final addons = _addons;
    if (addons == null || _settings == null) {
      throw StateError('JsPluginService not initialized');
    }

    _handlers[id]?.dispose();
    final handler = _createHandler(manifest, code);
    _handlers[id] = handler;

    await _pluginsBox?.put(
      id,
      jsonEncode(_StoredJsPlugin(
        manifest: manifest,
        code: code,
        sourceUrl: sourceUrl,
      ).toJson()),
    );
    await addons.installUserAddon(handler);
    return manifest;
  }

  Future<void> onAddonUninstalled(String addonId) async {
    final existing = _handlers.remove(addonId);
    existing?.dispose();
    await _pluginsBox?.delete(addonId);
    final box = _storageBox;
    if (box != null) {
      final prefix = '$addonId::';
      final keys = box.keys
          .where((k) => k.toString().startsWith(prefix))
          .toList(growable: false);
      await box.deleteAll(keys);
    }
  }
}

