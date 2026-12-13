import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:beatboss/core/models/addon_models.dart';
import 'package:beatboss/core/services/js_plugin_engine.dart';
import 'package:beatboss/core/services/js_plugin_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JS Plugin System', () {
    test('AddonStreamResult parses headers and decryptionKey', () {
      final res = AddonStreamResult.fromJson({
        'url': 'https://cdn.example.com/stream.mpd',
        'manifest': 'dash',
        'encrypted': true,
        'headers': {'Referer': 'https://example.com', 'X-Token': 'abc'},
        'decryptionKey': '00112233445566778899aabbccddeeff',
      });
      expect(res.url, 'https://cdn.example.com/stream.mpd');
      expect(res.encrypted, isTrue);
      expect(res.headers?['Referer'], 'https://example.com');
      expect(res.headers?['X-Token'], 'abc');
      expect(res.decryptionKey, '00112233445566778899aabbccddeeff');
    });

    test(
        'JsRepoPluginEntry resolves relative manifest, script, and bundle URLs',
        () {
      final entry = JsRepoPluginEntry.fromJson(
        {
          'id': 'org.archive.music',
          'name': 'Internet Archive Music',
          'version': '1.0.0',
          'description': 'Open-source live concerts & CC audio',
          'manifestUrl': 'plugins/archive/manifest.json',
          'scriptUrl': 'plugins/archive/index.js',
          'icon': 'icons/archive.png',
        },
        repoBaseUrl: 'https://example.com/repo/plugins.json',
      );
      expect(entry.id, 'org.archive.music');
      expect(entry.manifestUrl,
          'https://example.com/repo/plugins/archive/manifest.json');
      expect(
          entry.scriptUrl, 'https://example.com/repo/plugins/archive/index.js');
      expect(entry.icon, 'https://example.com/repo/icons/archive.png');
    });

    test('Zip .bbplugin archive contains valid manifest.json and index.js', () {
      final manifestJson = jsonEncode({
        'id': 'org.archive.openmusic',
        'name': 'Archive Open Music',
        'version': '1.0.0',
        'resources': ['search', 'stream'],
      });
      const indexJs = '''
module.exports = {
  async search(query) {
    const res = await beatboss.http.get("https://archive.org/advancedsearch.php?q=" + encodeURIComponent(query) + "&output=json");
    return { tracks: [] };
  },
  async getStream(trackId) {
    return { url: "https://archive.org/download/" + trackId + "/audio.mp3" };
  }
};
''';

      final archive = Archive()
        ..addFile(ArchiveFile(
            'manifest.json', manifestJson.length, utf8.encode(manifestJson)))
        ..addFile(
            ArchiveFile('index.js', indexJs.length, utf8.encode(indexJs)));
      final zipped = ZipEncoder().encode(archive)!;
      final decoded = ZipDecoder().decodeBytes(zipped);
      expect(
        decoded.files.map((f) => f.name),
        containsAll(['manifest.json', 'index.js']),
      );
    });

    test('sample_js_plugin_repo is valid and resolves repo + manifest + script',
        () {
      final repoFile = File('sample_js_plugin_repo/plugins.json');
      if (!repoFile.existsSync()) return; // Gitignored local sample folder
      final manifestFile =
          File('sample_js_plugin_repo/archive-music/manifest.json');
      final scriptFile = File('sample_js_plugin_repo/archive-music/index.js');
      expect(manifestFile.existsSync(), isTrue);
      expect(scriptFile.existsSync(), isTrue);

      final repoJson =
          jsonDecode(repoFile.readAsStringSync()) as Map<String, dynamic>;
      final plugins =
          (repoJson['plugins'] as List).cast<Map<String, dynamic>>();
      expect(plugins, isNotEmpty);

      final entry = JsRepoPluginEntry.fromJson(
        plugins.first,
        repoBaseUrl:
            'https://raw.githubusercontent.com/example/repo/main/plugins.json',
      );
      expect(entry.id, 'org.archive.openmusic');
      expect(
        entry.manifestUrl,
        'https://raw.githubusercontent.com/example/repo/main/archive-music/manifest.json',
      );
      expect(
        entry.scriptUrl,
        'https://raw.githubusercontent.com/example/repo/main/archive-music/index.js',
      );

      final manifestMap =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final manifest = AddonManifest.fromEclipseJson(
        manifestMap,
        baseUrl: entry.manifestUrl!,
        addonType: AddonType.user,
      );
      expect(manifest.id, 'org.archive.openmusic');
      expect(manifest.supportsSearch, isTrue);
      expect(manifest.supportsStream, isTrue);
      expect(manifest.supportsCatalog, isTrue);
      expect(manifest.settings.single.key, 'preferFlac');

      final script = scriptFile.readAsStringSync();
      expect(script, contains('async search('));
      expect(script, contains('async getStream('));
      expect(script, contains('async getAlbum('));
    });

    test(
        'JsPluginEngine executes http, storage, crypto, and async search/stream (when native QuickJS DLL is available)',
        () async {
      final hasDll = !Platform.isWindows ||
          File('quickjs_c_bridge.dll').existsSync() ||
          File('build/windows/x64/runner/Release/quickjs_c_bridge.dll')
              .existsSync();
      if (!hasDll) {
        // Headless `flutter test` on Windows does not build CMake plugin DLLs
        // until `flutter build windows` / `flutter run -d windows` is executed.
        return;
      }

      final memStorage = <String, String>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final baseUrl = 'http://127.0.0.1:${server.port}';
      server.listen((HttpRequest req) async {
        if (req.uri.path == '/search') {
          final q = req.uri.queryParameters['q'] ?? '';
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'tracks': [
                {
                  'id': 'ia-track-1',
                  'title': 'Open Source Beats ($q)',
                  'artist': 'Creative Commons Collective',
                  'duration': 185,
                }
              ],
            }));
        } else if (req.uri.path == '/stream/ia-track-1') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'url': '$baseUrl/audio/ia-track-1.mp3',
              'headers': {'X-Plugin-Token': req.headers.value('X-Auth') ?? ''},
              'decryptionKey': '00112233445566778899aabbccddeeff',
            }));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      try {
        final pluginCode = '''
//@manifest {"id":"org.archive.music.test","name":"Archive Open Music","version":"1.0.0","resources":["search","stream"]}

module.exports = {
  async search(query) {
    await beatboss.storage.set("lastQuery", query);
    const saved = await beatboss.storage.get("lastQuery");
    const res = await beatboss.http.get("$baseUrl/search?q=" + encodeURIComponent(saved));
    return JSON.parse(res.body);
  },
  async getStream(trackId) {
    const token = beatboss.crypto.base64Encode("demo-token");
    const res = await beatboss.http.get("$baseUrl/stream/" + trackId, { "X-Auth": token });
    return JSON.parse(res.body);
  }
};
''';
        final engine = JsPluginEngine(
          pluginId: 'org.archive.music.test',
          dio: Dio(),
          settingsProvider: () => const {},
          storageGet: (k) async => memStorage[k],
          storageSet: (k, v) async => memStorage[k] = v,
          storageRemove: (k) async => memStorage.remove(k),
          storageClear: () async => memStorage.clear(),
        );

        await engine.load(pluginCode);
        final searchRes = await engine.callFunction('search', ['lofi']);
        expect(memStorage['lastQuery'], 'lofi');
        expect((searchRes['tracks'] as List).first['id'], 'ia-track-1');

        final streamRes =
            await engine.callFunction('getStream', ['ia-track-1']);
        expect(streamRes['url'], '$baseUrl/audio/ia-track-1.mp3');
        expect(streamRes['decryptionKey'], '00112233445566778899aabbccddeeff');
        engine.dispose();
      } finally {
        await server.close(force: true);
      }
    });
  });
}
