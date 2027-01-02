import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win_wv;

import 'plugin_webview_utils.dart';

const MethodChannel _androidWebViewCookieChannel = MethodChannel(
  'com.beatboss.app/webview_cookies',
);

/// Cross-platform in-app WebView dialog for plugins.
///
/// Supports two modes:
/// 1. Custom HTML UI (`html` non-empty): renders plugin-supplied HTML/CSS/JS
///    with `window.beatbossWebView.save(value)` and `.initialValue`.
/// 2. Remote URL (`url` non-empty): opens a login/config URL, optionally
///    auto-capturing the full WebView cookie store (including HttpOnly
///    cookies) when reaching `matchUrl`, or when the user taps "Done".
class PluginWebViewDialog {
  static const String _androidChromeUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static Future<String?> show(
    BuildContext context, {
    required String title,
    String? url,
    String? html,
    String? matchUrl,
    dynamic initialValue,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PluginWebViewDialogBody(
        title: title,
        url: url,
        html: html,
        matchUrl: matchUrl,
        initialValue: initialValue,
      ),
    );
  }
}

class _PluginWebViewDialogBody extends StatefulWidget {
  final String title;
  final String? url;
  final String? html;
  final String? matchUrl;
  final dynamic initialValue;

  const _PluginWebViewDialogBody({
    required this.title,
    this.url,
    this.html,
    this.matchUrl,
    this.initialValue,
  });

  @override
  State<_PluginWebViewDialogBody> createState() =>
      _PluginWebViewDialogBodyState();
}

class _PluginWebViewDialogBodyState extends State<_PluginWebViewDialogBody> {
  win_wv.WebviewController? _winCtrl;
  StreamSubscription<dynamic>? _winMsgSub;
  StreamSubscription<String>? _winUrlSub;
  StreamSubscription<win_wv.LoadingState>? _winLoadSub;

  WebViewController? _mobileCtrl;
  bool _ready = false;
  bool _completed = false;
  bool _capturing = false;
  bool _pasteDialogOpen = false;
  String? _pendingAutoCaptureUrl;
  String? _error;
  String? _currentUrl;

  late final TextEditingController _fallbackCtrl = TextEditingController(
    text: widget.initialValue?.toString() ?? '',
  );

  bool get _hasHtml => widget.html != null && widget.html!.trim().isNotEmpty;

  String _bridgeScript({required bool isWindows}) {
    final initJson = jsonEncode(widget.initialValue);
    final postExpr = isWindows
        ? 'window.chrome.webview.postMessage(JSON.stringify(payload))'
        : 'BeatBossWV.postMessage(JSON.stringify(payload))';
    return '''
      (function() {
        window.beatbossWebView = {
          initialValue: $initJson,
          save: function(value) {
            var valStr = (typeof value === 'string') ? value : JSON.stringify(value);
            var payload = { action: 'save', value: valStr };
            $postExpr;
          },
          close: function() {
            var payload = { action: 'close' };
            $postExpr;
          },
          openExternal: function(url) {
            var payload = { action: 'openExternal', url: String(url || '') };
            $postExpr;
          }
        };
        if (!window.__beatbossLocationHookInstalled) {
          window.__beatbossLocationHookInstalled = true;
          var reportLocation = function() {
            var payload = { action: 'locationChanged', url: String(window.location.href || '') };
            $postExpr;
          };
          var wrapHistory = function(name) {
            var original = history[name];
            if (typeof original !== 'function') return;
            history[name] = function() {
              var result = original.apply(this, arguments);
              reportLocation();
              return result;
            };
          };
          wrapHistory('pushState');
          wrapHistory('replaceState');
          window.addEventListener('popstate', reportLocation);
          window.addEventListener('hashchange', reportLocation);
        }
      })();
    ''';
  }

  String _injectBridgeIntoHtml(String rawHtml, {required bool isWindows}) {
    final tag = '<script>${_bridgeScript(isWindows: isWindows)}</script>';
    final headIdx = rawHtml.toLowerCase().indexOf('<head>');
    if (headIdx >= 0) {
      return rawHtml.replaceRange(headIdx + 6, headIdx + 6, tag);
    }
    return '$tag\n$rawHtml';
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      _initWindows();
    } else if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      _initMobile();
    } else {
      _error =
          'Embedded WebView is not available on this OS. Paste value below.';
    }
  }

  Future<void> _initWindows() async {
    final ctrl = win_wv.WebviewController();
    _winCtrl = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setBackgroundColor(const Color(0xFF121318));
      _winMsgSub = ctrl.webMessage.listen(_handleBridgeMessage);
      // SourceChanged can fire before ContentLoading for a full navigation, so
      // only record the URL here. Full navigations capture after
      // navigationCompleted, and same-page history changes are reported by the
      // injected location hook in _bridgeScript.
      _winUrlSub = ctrl.url.listen((currentUrl) {
        _currentUrl = currentUrl;
      });
      _winLoadSub = ctrl.loadingState.listen((state) async {
        if (state == win_wv.LoadingState.navigationCompleted) {
          try {
            await ctrl.executeScript(_bridgeScript(isWindows: true));
          } catch (_) {}
          _maybeAutoCapture(_currentUrl);
        }
      });
      if (_hasHtml) {
        await ctrl.loadStringContent(
          _injectBridgeIntoHtml(widget.html!, isWindows: true),
        );
      } else if (widget.url != null && widget.url!.trim().isNotEmpty) {
        await ctrl.loadUrl(widget.url!.trim());
      }
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to initialize WebView: $e');
    }
  }

  Future<void> _initMobile() async {
    try {
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..addJavaScriptChannel(
          'BeatBossWV',
          onMessageReceived: (msg) {
            try {
              _handleBridgeMessage(jsonDecode(msg.message));
            } catch (_) {
              _handleBridgeMessage(msg.message);
            }
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onUrlChange: (change) {
              final url = change.url;
              if (url != null) _currentUrl = url;
            },
            onPageFinished: (currentUrl) async {
              _currentUrl = currentUrl;
              try {
                await _mobileCtrl
                    ?.runJavaScript(_bridgeScript(isWindows: false));
              } catch (_) {}
              _maybeAutoCapture(currentUrl);
            },
          ),
        );
      if (!_hasHtml && Platform.isAndroid) {
        await ctrl.setUserAgent(
          PluginWebViewDialog._androidChromeUserAgent,
        );
      }
      _mobileCtrl = ctrl;
      if (_hasHtml) {
        await ctrl.loadHtmlString(
          _injectBridgeIntoHtml(widget.html!, isWindows: false),
        );
      } else if (widget.url != null && widget.url!.trim().isNotEmpty) {
        await ctrl.loadRequest(Uri.parse(widget.url!.trim()));
      }
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to initialize WebView: $e');
    }
  }

  void _maybeAutoCapture(String? url) {
    if (_completed || _capturing) return;
    final matchUrl = widget.matchUrl?.trim() ?? '';
    if (matchUrl.isEmpty || url == null) return;
    if (!webViewUrlMatches(url, matchUrl)) return;
    if (_pasteDialogOpen) {
      _pendingAutoCaptureUrl = url;
      return;
    }
    unawaited(_captureCookiesAndClose(url));
  }

  void _handleBridgeMessage(dynamic raw) {
    if (_completed || !mounted) return;
    dynamic msg = raw;
    if (msg is String) {
      try {
        msg = jsonDecode(msg);
      } catch (_) {}
    }
    if (msg is Map) {
      final action = msg['action']?.toString();
      if (action == 'save') {
        _completed = true;
        Navigator.of(context).pop(msg['value']?.toString() ?? '');
      } else if (action == 'close') {
        _completed = true;
        Navigator.of(context).pop(null);
      } else if (action == 'openExternal') {
        final rawUrl = msg['url']?.toString() ?? '';
        final uri = Uri.tryParse(rawUrl);
        if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
          launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } else if (action == 'locationChanged') {
        final currentUrl = msg['url']?.toString() ?? '';
        if (currentUrl.isNotEmpty) {
          _currentUrl = currentUrl;
          _maybeAutoCapture(currentUrl);
        }
      }
    }
  }

  Uri? _targetCookieUri(String? currentUrl) {
    return resolveCookieTargetUri(
      matchUrl: widget.matchUrl,
      currentUrl: currentUrl ?? _currentUrl,
      fallbackUrl: widget.url,
    );
  }

  Future<String> _readDocumentCookie(
    String? currentUrl,
    Uri? targetUri,
  ) async {
    try {
      dynamic raw;
      if (Platform.isWindows && _winCtrl != null) {
        raw = await _winCtrl!.executeScript('document.cookie');
      } else if (_mobileCtrl != null) {
        raw =
            await _mobileCtrl!.runJavaScriptReturningResult('document.cookie');
      }
      var text = (raw == null || raw == 'null') ? '' : raw.toString();
      if (text.startsWith('"') && text.endsWith('"') && text.length >= 2) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is String) text = decoded;
        } catch (_) {}
      }
      if (text.trim().isEmpty) return '';
      final current =
          currentUrl == null ? null : Uri.tryParse(currentUrl.trim());
      if (current == null || !current.isAbsolute || current.host.isEmpty) {
        return text.trim();
      }
      return buildCookieHeader(
        parseCapturedCookieHeader(text, domain: current.host),
        url: targetUri ?? current,
      );
    } catch (_) {
      return '';
    }
  }

  Future<String> _readPlatformCookieHeader(Uri targetUri) async {
    if (Platform.isAndroid) {
      final raw = await _androidWebViewCookieChannel.invokeMethod<String>(
        'getCookies',
        <String, String>{'url': targetUri.toString()},
      );
      if (raw == null || raw.trim().isEmpty) return '';
      return buildCookieHeader(
        parseCapturedCookieHeader(raw, domain: targetUri.host),
        url: targetUri,
      );
    }
    if (Platform.isWindows && _winCtrl != null) {
      final cookies = await _winCtrl!.getCookies(targetUri.toString());
      return buildCookieHeader(
        cookies.map(
          (cookie) => CapturedWebViewCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
            expires: cookie.expires,
          ),
        ),
        url: targetUri,
      );
    }
    if (_mobileCtrl != null) {
      final cookies =
          await WebViewCookieManager().getCookies(domain: targetUri);
      return buildCookieHeader(
        cookies.map(
          (cookie) => CapturedWebViewCookie(
            name: cookie.name,
            value: cookie.value,
            domain: cookie.domain,
            path: cookie.path,
          ),
        ),
        url: targetUri,
      );
    }
    return '';
  }

  Future<void> _captureCookiesAndClose([String? currentUrl]) async {
    if (_completed || _capturing || !mounted) return;
    _capturing = true;
    final url = currentUrl ?? _currentUrl;
    final targetUri = _targetCookieUri(url);
    var captured = '';
    try {
      if (targetUri != null) {
        captured = await _readPlatformCookieHeader(targetUri);
      }
    } catch (_) {}
    if (captured.isEmpty) {
      captured = await _readDocumentCookie(url, targetUri);
    }
    if (!mounted || _completed) {
      if (mounted) _capturing = false;
      return;
    }
    _capturing = false;
    _completed = true;
    Navigator.of(context).pop(captured.isEmpty ? null : captured);
  }

  Future<String?> _showPasteDialog() {
    var text = widget.initialValue?.toString() ?? '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Paste cookie header'),
          content: SizedBox(
            width: 520,
            child: TextFormField(
              initialValue: text,
              maxLines: 6,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Cookie header',
                hintText: 'SID=...; __Secure-3PAPISID=...; ...',
              ),
              onChanged: (value) => text = value,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = text.trim();
                if (value.isEmpty) return;
                Navigator.of(dialogContext).pop(value);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pasteManually() async {
    if (_completed || _capturing || _pasteDialogOpen) return;
    _pasteDialogOpen = true;
    String? pasted;
    try {
      pasted = await _showPasteDialog();
    } finally {
      _pasteDialogOpen = false;
    }
    if (!mounted) return;
    if (pasted != null) {
      if (_completed) return;
      _pendingAutoCaptureUrl = null;
      _completed = true;
      Navigator.of(context).pop(pasted);
      return;
    }
    final pendingUrl = _pendingAutoCaptureUrl;
    _pendingAutoCaptureUrl = null;
    if (!_completed && pendingUrl != null) {
      _maybeAutoCapture(pendingUrl);
    }
  }

  @override
  void dispose() {
    _winMsgSub?.cancel();
    _winUrlSub?.cancel();
    _winLoadSub?.cancel();
    _winCtrl?.dispose();
    _fallbackCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sz = MediaQuery.sizeOf(context);
    final dialogW = (sz.width * 0.92).clamp(320.0, 760.0);
    final dialogH = (sz.height * 0.84).clamp(400.0, 720.0);

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dialogW,
        height: dialogH,
        child: Column(
          children: [
            AppBar(
              automaticallyImplyLeading: false,
              title: Text(widget.title, overflow: TextOverflow.ellipsis),
              actions: [
                if (!_hasHtml && _error == null)
                  TextButton.icon(
                    onPressed: _capturing
                        ? null
                        : () => _captureCookiesAndClose(_currentUrl),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Done'),
                  ),
                if (!_hasHtml)
                  IconButton(
                    tooltip: 'Paste cookie header',
                    icon: const Icon(Icons.content_paste_rounded, size: 20),
                    onPressed: _pasteManually,
                  ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    if (!_completed) {
                      _completed = true;
                      Navigator.of(context).pop(null);
                    }
                  },
                ),
              ],
            ),
            Expanded(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _fallbackCtrl,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              labelText: 'Value / Cookie',
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () =>
                                Navigator.of(context).pop(_fallbackCtrl.text),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    )
                  : !_ready
                      ? const Center(child: CircularProgressIndicator())
                      : Platform.isWindows && _winCtrl != null
                          ? win_wv.Webview(_winCtrl!)
                          : _mobileCtrl != null
                              ? WebViewWidget(controller: _mobileCtrl!)
                              : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
