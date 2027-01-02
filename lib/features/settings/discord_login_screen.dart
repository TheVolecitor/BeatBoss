import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win_wv;

/// In-app Discord login screen modeled after Kizzy's `DiscordLoginWebView`.
/// Loads `https://discord.com/login` and captures the session token from
/// `localStorage.token` once Discord redirects to `/app` or `/channels/@me`.
class DiscordLoginScreen extends StatefulWidget {
  const DiscordLoginScreen({super.key});

  @override
  State<DiscordLoginScreen> createState() => _DiscordLoginScreenState();
}

class _DiscordLoginScreenState extends State<DiscordLoginScreen> {
  static const String _loginUrl = 'https://discord.com/login';
  // Standard Chrome mobile UA to avoid Motorola/OEM WebView UA rejections on Discord.
  static const String _androidUserAgent =
      'Mozilla/5.0 (Linux; Android 14; SM-S921U; Build/UP1A.231005.007) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36';

  static const String _extractTokenJs = '''
(function() {
  try {
    var i = document.createElement('iframe');
    document.body.appendChild(i);
    var t = i.contentWindow && i.contentWindow.localStorage
      ? i.contentWindow.localStorage.token
      : null;
    i.remove();
    return t || '';
  } catch (e) {
    return '';
  }
})();
''';

  WebViewController? _controller;
  win_wv.WebviewController? _winController;
  StreamSubscription<String>? _winUrlSub;
  bool _winReady = false;

  double _progress = 0;
  bool _captured = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _error = 'Discord login is not supported on Web.';
      return;
    }
    if (Platform.isWindows) {
      _initWindowsWebView();
    } else {
      _initMobileWebView();
    }
  }

  Future<void> _initWindowsWebView() async {
    try {
      final wc = win_wv.WebviewController();
      _winController = wc;
      await wc.initialize();
      if (!mounted) return;
      _winUrlSub = wc.url.listen(_checkWinUrlAndCapture);
      await wc.loadUrl(_loginUrl);
      if (mounted) setState(() => _winReady = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Windows WebView2 unavailable: $e');
      }
    }
  }

  Future<void> _checkWinUrlAndCapture(String url) async {
    final wc = _winController;
    if (_captured || wc == null) return;
    final lower = url.toLowerCase();
    if (!lower.endsWith('/app') && !lower.contains('/channels/@me')) {
      return;
    }

    try {
      final raw = await wc.executeScript(_extractTokenJs);
      final token = _normalizeJsString(raw);
      if (token.isNotEmpty && mounted && !_captured) {
        _captured = true;
        Navigator.of(context).pop(token);
      }
    } catch (_) {}
  }

  void _initMobileWebView() {
    try {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (p) {
              if (mounted) setState(() => _progress = p / 100.0);
            },
            onUrlChange: (change) {
              final url = change.url;
              if (url != null) _checkUrlAndCapture(url);
            },
            onPageFinished: (url) => _checkUrlAndCapture(url),
            onWebResourceError: (err) {
              if (err.isForMainFrame == true && mounted) {
                setState(() => _error = err.description);
              }
            },
          ),
        );

      if (Platform.isAndroid) {
        controller.setUserAgent(_androidUserAgent);
      }
      controller.loadRequest(Uri.parse(_loginUrl));
      _controller = controller;
    } catch (e) {
      _error = 'WebView unavailable on this platform: $e';
    }
  }

  Future<void> _checkUrlAndCapture(String url) async {
    final controller = _controller;
    if (_captured || controller == null) return;
    final lower = url.toLowerCase();
    if (!lower.endsWith('/app') && !lower.contains('/channels/@me')) {
      return;
    }

    try {
      final raw =
          await controller.runJavaScriptReturningResult(_extractTokenJs);
      final token = _normalizeJsString(raw);
      if (token.isNotEmpty && mounted && !_captured) {
        _captured = true;
        Navigator.of(context).pop(token);
      }
    } catch (_) {}
  }

  String _normalizeJsString(Object? raw) {
    if (raw == null) return '';
    var s = raw.toString().trim();
    if (s.isEmpty || s == 'null' || s == 'undefined') return '';
    try {
      final decoded = jsonDecode(s);
      if (decoded is String) s = decoded;
    } catch (_) {}
    s = s.trim();
    if (s.startsWith('"') && s.endsWith('"') && s.length > 2) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }

  @override
  void dispose() {
    _winUrlSub?.cancel();
    _winController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.redAccent),
          ),
        ),
      );
    } else if (!kIsWeb && Platform.isWindows) {
      body = _winReady && _winController != null
          ? win_wv.Webview(_winController!)
          : const Center(child: CircularProgressIndicator());
    } else if (kIsWeb) {
      body = const Center(
        child: Text('Discord login is not supported on Web.'),
      );
    } else {
      body = _controller == null
          ? const Center(child: CircularProgressIndicator())
          : WebViewWidget(controller: _controller!);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Discord Login'),
        bottom: !kIsWeb && !Platform.isWindows && _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: body,
    );
  }
}
