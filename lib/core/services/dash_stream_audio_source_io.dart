import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'dash_native_parser.dart';

/// Serves a DASH fragmented-MP4 stream (init + media segments) over a
/// short-lived loopback HTTP server so `mpv_audio_kit` can play it via URI.
class DashStreamProxy {
  final DashManifest manifest;
  final String? proxyUrl;

  HttpServer? _server;
  bool _disposed = false;

  DashStreamProxy(this.manifest, {this.proxyUrl});

  Future<Uri> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;

    server.listen((HttpRequest request) async {
      if (_disposed) {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
        return;
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType('audio', 'mp4');
      request.response.headers.set('Accept-Ranges', 'none');

      try {
        await for (final chunk in _yieldSegments()) {
          if (_disposed) break;
          request.response.add(chunk);
          await request.response.flush();
        }
      } catch (e) {
        print('[DashStream] Response stream error: $e');
      } finally {
        try {
          await request.response.close();
        } catch (_) {}
      }
    });

    return Uri.parse('http://127.0.0.1:${server.port}/dash.mp4');
  }

  Future<void> stop() async {
    _disposed = true;
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }

  Stream<List<int>> _yieldSegments() async* {
    final initUrl = _proxy(manifest.initSegmentUrl);
    print('[DashStream] Fetching Init Segment: $initUrl');

    try {
      final initResp = await http.get(Uri.parse(initUrl));
      if (initResp.statusCode == 200) {
        yield initResp.bodyBytes;
      } else {
        throw Exception('Init Segment failed: ${initResp.statusCode}');
      }
    } catch (e) {
      print('[DashStream] Init fetch error: $e');
      return;
    }

    for (int i = 0; i < manifest.mediaSegmentUrls.length; i++) {
      if (_disposed) break;
      final mediaUrl = _proxy(manifest.mediaSegmentUrls[i]);
      print('[DashStream] Fetching Media Segment $i...');

      int retries = 0;
      bool success = false;
      while (retries < 3 && !success && !_disposed) {
        try {
          final resp = await http.get(Uri.parse(mediaUrl));
          if (resp.statusCode == 200) {
            yield resp.bodyBytes;
            success = true;
          } else {
            print(
                '[DashStream] Failed to fetch segment $i: ${resp.statusCode}, retrying...');
            retries++;
            await Future.delayed(const Duration(seconds: 1));
          }
        } catch (e) {
          print('[DashStream] Segment $i error: $e');
          retries++;
          await Future.delayed(const Duration(seconds: 1));
        }
      }

      if (!success) {
        print('[DashStream] Aborting stream after failed segment $i');
        break;
      }
    }
    print('[DashStream] Finished yielding all segments.');
  }

  String _proxy(String url) {
    if (proxyUrl != null && url.startsWith('http')) {
      return '$proxyUrl${Uri.encodeComponent(url)}';
    }
    return url;
  }
}
