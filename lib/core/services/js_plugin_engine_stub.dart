import 'package:dio/dio.dart';

/// Web stub for JS plugin runtime (native QuickJS/JSC is disabled on Web).
class JsPluginEngine {
  JsPluginEngine({
    required String pluginId,
    required Dio dio,
    required Map<String, dynamic> Function() settingsProvider,
    required Future<String?> Function(String key) storageGet,
    required Future<void> Function(String key, String value) storageSet,
    required Future<void> Function(String key) storageRemove,
    required Future<void> Function() storageClear,
  });

  static bool get isSupported => false;

  Future<void> load(String code) async {
    throw UnsupportedError('JS plugins are not supported on Web');
  }

  Future<dynamic> callFunction(String name, [List<dynamic> args = const []]) async {
    throw UnsupportedError('JS plugins are not supported on Web');
  }

  void dispose() {}
}

