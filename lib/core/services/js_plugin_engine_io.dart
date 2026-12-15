import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, gzip;
import 'dart:math' as math;

import 'package:crypto/crypto.dart' as crypto_pkg;
import 'package:dio/dio.dart';
import 'package:flutter_js/flutter_js.dart';

/// Native JS plugin runtime backed by `flutter_js` (QuickJS on Android/Windows/Linux,
/// JavaScriptCore on iOS/macOS) with BeatBoss host bridges (`beatboss.http`,
/// `beatboss.storage`, `beatboss.crypto`, `beatboss.settings`, `fetch`).
class JsPluginEngine {
  final String pluginId;
  final Dio _dio;
  final Map<String, dynamic> Function() _settingsProvider;
  final Future<String?> Function(String key) _storageGet;
  final Future<void> Function(String key, String value) _storageSet;
  final Future<void> Function(String key) _storageRemove;
  final Future<void> Function() _storageClear;

  JavascriptRuntime? _runtime;
  bool _loaded = false;
  Future<void> _serial = Future<void>.value();

  JsPluginEngine({
    required this.pluginId,
    required Dio dio,
    required Map<String, dynamic> Function() settingsProvider,
    required Future<String?> Function(String key) storageGet,
    required Future<void> Function(String key, String value) storageSet,
    required Future<void> Function(String key) storageRemove,
    required Future<void> Function() storageClear,
  })  : _dio = dio,
        _settingsProvider = settingsProvider,
        _storageGet = storageGet,
        _storageSet = storageSet,
        _storageRemove = storageRemove,
        _storageClear = storageClear;

  static bool get isSupported => true;

  Future<T> _enqueue<T>(Future<T> Function() fn) {
    final completer = Completer<T>();
    _serial = _serial.then((_) async {
      try {
        completer.complete(await fn());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  void _ensureRuntime() {
    if (_runtime != null) return;
    final rt = getJavascriptRuntime(xhr: false);
    _registerBridges(rt);
    _runtime = rt;
  }

  void _registerBridges(JavascriptRuntime rt) {
    rt.onMessage('bb_http', (dynamic rawArgs) async {
      try {
        final Map<String, dynamic> opts = _decodeArgMap(rawArgs);
        final url = opts['url']?.toString() ?? '';
        if (url.isEmpty) {
          return jsonEncode({'ok': false, 'status': 0, 'error': 'Missing URL'});
        }
        final method = (opts['method']?.toString() ?? 'GET').toUpperCase();
        final headers = <String, dynamic>{};
        if (opts['headers'] is Map) {
          (opts['headers'] as Map).forEach((k, v) {
            if (k != null && v != null) headers[k.toString()] = v.toString();
          });
        }
        final responseType = opts['responseType']?.toString();
        final reqData = opts['bodyBase64'] is String
            ? base64Decode(opts['bodyBase64'].toString())
            : opts['body'];
        final res = await _dio.request<dynamic>(
          url,
          data: reqData,
          options: Options(
            method: method,
            headers: headers.isEmpty ? null : headers,
            responseType: responseType == 'bytes'
                ? ResponseType.bytes
                : ResponseType.plain,
            validateStatus: (_) => true,
            followRedirects: opts['followRedirects'] != false,
          ),
        );
        final resHeaders = <String, String>{};
        res.headers.forEach((k, v) {
          if (v.isNotEmpty) resHeaders[k] = v.join(', ');
        });
        dynamic bodyOut;
        if (responseType == 'bytes' && res.data is List<int>) {
          bodyOut = base64Encode(res.data as List<int>);
        } else {
          bodyOut = res.data?.toString() ?? '';
        }
        final code = res.statusCode ?? 0;
        return jsonEncode({
          'ok': code >= 200 && code < 300,
          'status': code,
          'headers': resHeaders,
          'body': bodyOut,
        });
      } catch (e) {
        return jsonEncode({
          'ok': false,
          'status': 0,
          'error': e.toString(),
        });
      }
    });

    rt.onMessage('bb_storage', (dynamic rawArgs) async {
      final opts = _decodeArgMap(rawArgs);
      final op = opts['op']?.toString() ?? '';
      final key = opts['key']?.toString() ?? '';
      switch (op) {
        case 'get':
          return await _storageGet(key);
        case 'set':
          await _storageSet(key, opts['value']?.toString() ?? '');
          return true;
        case 'remove':
          await _storageRemove(key);
          return true;
        case 'clear':
          await _storageClear();
          return true;
        default:
          return null;
      }
    });

    rt.onMessage('bb_settings', (dynamic _) async {
      return jsonEncode(_settingsProvider());
    });

    rt.onMessage('bb_crypto', (dynamic rawArgs) {
      final opts = _decodeArgMap(rawArgs);
      final op = opts['op']?.toString() ?? '';
      final input = opts['input']?.toString() ?? '';
      switch (op) {
        case 'sha256':
          return crypto_pkg.sha256.convert(utf8.encode(input)).toString();
        case 'sha1':
          return crypto_pkg.sha1.convert(utf8.encode(input)).toString();
        case 'md5':
          return crypto_pkg.md5.convert(utf8.encode(input)).toString();
        case 'hmacSha256':
          final key = opts['key']?.toString() ?? '';
          final hmac = crypto_pkg.Hmac(crypto_pkg.sha256, utf8.encode(key));
          return hmac.convert(utf8.encode(input)).toString();
        case 'hmacSha1':
          final key = opts['key']?.toString() ?? '';
          final hmac = crypto_pkg.Hmac(crypto_pkg.sha1, utf8.encode(key));
          return hmac.convert(utf8.encode(input)).toString();
        case 'hmacSha256Base64':
          final key = opts['key']?.toString() ?? '';
          final hmac = crypto_pkg.Hmac(crypto_pkg.sha256, utf8.encode(key));
          return base64Encode(hmac.convert(utf8.encode(input)).bytes);
        case 'base64Encode':
          return base64Encode(utf8.encode(input));
        case 'base64Decode':
          return utf8.decode(base64Decode(input), allowMalformed: true);
        case 'gzipCompress':
          return base64Encode(gzip.encode(utf8.encode(input)));
        case 'gzipDecompress':
          return utf8.decode(gzip.decode(base64Decode(input)),
              allowMalformed: true);
        case 'randomBytes':
          final n = (int.tryParse(input) ?? 16).clamp(1, 256);
          final rng = math.Random.secure();
          final bytes = List<int>.generate(n, (_) => rng.nextInt(256));
          return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        default:
          return '';
      }
    });

    rt.onMessage('bb_log', (dynamic rawArgs) {
      print('[JSPlugin:$pluginId] $rawArgs');
      return null;
    });

    // Inject CommonJS shim + BeatBoss host API
    rt.evaluate('''
      var module = { exports: {} };
      var exports = module.exports;
      var globalThis = globalThis || this;

      var beatboss = {
        pluginId: ${jsonEncode(pluginId)},
        http: {
          request: async function(opts) {
            var raw = await sendMessage('bb_http', JSON.stringify(opts || {}));
            return typeof raw === 'string' ? JSON.parse(raw) : raw;
          },
          get: async function(url, headers) {
            return await beatboss.http.request({ method: 'GET', url: url, headers: headers || {} });
          },
          post: async function(url, body, headers) {
            return await beatboss.http.request({ method: 'POST', url: url, body: body, headers: headers || {} });
          }
        },
        storage: {
          get: async function(key) {
            return await sendMessage('bb_storage', JSON.stringify({ op: 'get', key: String(key) }));
          },
          set: async function(key, value) {
            return await sendMessage('bb_storage', JSON.stringify({ op: 'set', key: String(key), value: String(value) }));
          },
          remove: async function(key) {
            return await sendMessage('bb_storage', JSON.stringify({ op: 'remove', key: String(key) }));
          },
          clear: async function() {
            return await sendMessage('bb_storage', JSON.stringify({ op: 'clear' }));
          }
        },
        settings: {
          getAll: async function() {
            var raw = await sendMessage('bb_settings', '{}');
            return typeof raw === 'string' ? JSON.parse(raw) : (raw || {});
          }
        },
        crypto: {
          sha256: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'sha256', input: String(input) }));
          },
          sha1: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'sha1', input: String(input) }));
          },
          md5: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'md5', input: String(input) }));
          },
          hmacSha256: function(key, input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'hmacSha256', key: String(key), input: String(input) }));
          },
          hmacSha1: function(key, input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'hmacSha1', key: String(key), input: String(input) }));
          },
          hmacSha256Base64: function(key, input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'hmacSha256Base64', key: String(key), input: String(input) }));
          },
          base64Encode: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'base64Encode', input: String(input) }));
          },
          base64Decode: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'base64Decode', input: String(input) }));
          },
          gzipCompress: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'gzipCompress', input: String(input) }));
          },
          gzipDecompress: function(input) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'gzipDecompress', input: String(input) }));
          },
          randomBytes: function(len) {
            return sendMessage('bb_crypto', JSON.stringify({ op: 'randomBytes', input: String(len || 16) }));
          }
        },
        platform: {
          os: ${jsonEncode(Platform.operatingSystem)},
          isMobile: ${Platform.isAndroid || Platform.isIOS},
          isDesktop: ${Platform.isWindows || Platform.isLinux || Platform.isMacOS}
        },
        log: function() {
          var parts = Array.prototype.slice.call(arguments).map(function(a) {
            return typeof a === 'object' ? JSON.stringify(a) : String(a);
          });
          sendMessage('bb_log', JSON.stringify(parts.join(' ')));
        }
      };
    ''');
  }

  Map<String, dynamic> _decodeArgMap(dynamic raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return const {};
  }

  Future<void> load(String code) => _enqueue(() async {
        _ensureRuntime();
        final rt = _runtime!;
        final wrapped = '''
          (function() {
            $code
            if (typeof module !== 'undefined' && module.exports && Object.keys(module.exports).length > 0) {
              globalThis.__bb_plugin = module.exports;
            } else if (typeof plugin !== 'undefined') {
              globalThis.__bb_plugin = plugin;
            } else {
              globalThis.__bb_plugin = globalThis;
            }
          })();
        ''';
        final res = rt.evaluate(wrapped, sourceUrl: 'plugin://$pluginId/index.js');
        if (res.isError) {
          throw Exception('Plugin load error: ${res.stringResult}');
        }
        _loaded = true;
      });

  Future<dynamic> callFunction(String name, [List<dynamic> args = const []]) =>
      _enqueue(() async {
        if (!_loaded || _runtime == null) {
          throw StateError('JS plugin "$pluginId" is not loaded');
        }
        final rt = _runtime!;
        final encodedArgs = args.map(jsonEncode).join(', ');
        final invokeCode = '''
          (async function() {
            var p = globalThis.__bb_plugin || {};
            var fn = p[${jsonEncode(name)}] || globalThis[${jsonEncode(name)}];
            if (typeof fn !== 'function') {
              return JSON.stringify({ __bb_missing: true });
            }
            var out = await fn.call(p, $encodedArgs);
            return JSON.stringify({ __bb_ok: true, data: out === undefined ? null : out });
          })()
        ''';
        var evalResult = await rt.evaluateAsync(invokeCode);
        if (evalResult.isPromise ||
            evalResult.rawResult is Future ||
            evalResult.stringResult == '[object Promise]') {
          evalResult = await rt.handlePromise(evalResult);
        }
        if (evalResult.isError) {
          throw Exception('JS error in $name: ${evalResult.stringResult}');
        }
        final rawStr = evalResult.stringResult;
        if (rawStr.isEmpty || rawStr == 'null' || rawStr == 'undefined') {
          return null;
        }
        final parsed = jsonDecode(rawStr);
        if (parsed is Map) {
          if (parsed['__bb_missing'] == true) return null;
          if (parsed['__bb_ok'] == true) return parsed['data'];
        }
        return parsed;
      });

  void dispose() {
    try {
      _runtime?.dispose();
    } catch (_) {}
    _runtime = null;
    _loaded = false;
  }
}

