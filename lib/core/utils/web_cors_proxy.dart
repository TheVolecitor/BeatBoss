import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const String _corsProxyPrefix = 'https://proxy.cors.dev/?url=';

/// Rewrites [uri] through `https://proxy.cors.dev/?url=...` on Flutter Web.
Uri corsProxiedUri(Uri uri) {
  if (!kIsWeb) return uri;
  final raw = uri.toString();
  if (raw.startsWith(_corsProxyPrefix)) return uri;
  return Uri.parse('$_corsProxyPrefix${Uri.encodeComponent(raw)}');
}

/// Returns a `http.Client` that routes requests through `proxy.cors.dev` on Web,
/// and a standard `http.Client()` on native platforms.
http.Client createWebCorsHttpClient() {
  if (!kIsWeb) return http.Client();
  return _WebCorsHttpClient(http.Client());
}

class _WebCorsHttpClient extends http.BaseClient {
  final http.Client _inner;
  _WebCorsHttpClient(this._inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final proxied = corsProxiedUri(request.url);
    final forwarded = http.Request(request.method, proxied);
    request.headers.forEach((k, v) {
      final lower = k.toLowerCase();
      if (lower == 'user-agent' ||
          lower == 'origin' ||
          lower == 'referer' ||
          lower == 'cookie') {
        return;
      }
      forwarded.headers[k] = v;
    });
    if (request is http.Request && request.bodyBytes.isNotEmpty) {
      forwarded.bodyBytes = request.bodyBytes;
    }
    return _inner.send(forwarded);
  }

  @override
  void close() => _inner.close();
}

/// Attaches a `Dio` interceptor on Flutter Web that routes requests through
/// `https://api.cors.lol/?url=...`. No-op on native platforms.
Dio attachWebCorsProxy(Dio dio) {
  if (!kIsWeb) return dio;
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final full = options.uri.toString();
        if (!full.startsWith(_corsProxyPrefix)) {
          options.path = '$_corsProxyPrefix${Uri.encodeComponent(full)}';
          options.baseUrl = '';
          options.queryParameters = {};
        }
        handler.next(options);
      },
    ),
  );
  return dio;
}

