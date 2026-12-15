import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart' as win_wv;

/// Cross-platform in-app WebView dialog for plugins.
///
/// Supports two modes:
/// 1. Custom HTML UI (`html` non-empty): renders plugin-supplied HTML/CSS/JS
///    with `window.beatbossWebView.save(value)` and `.initialValue`.
/// 2. Remote URL (`url` non-empty): opens a login/config URL, optionally
///    auto-capturing `document.cookie` when reaching `matchUrl`, or when the
///    user taps "Save & Done".
class PluginWebViewDialog {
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
  String? _error;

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
      _error = 'Embedded WebView is not available on this OS. Paste value below.';
    }
  }

  Future<void> _initWindows() async {
    final ctrl = win_wv.WebviewController();
    _winCtrl = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setBackgroundColor(const Color(0xFF121318));
      _winMsgSub = ctrl.webMessage.listen(_handleBridgeMessage);
      _winLoadSub = ctrl.loadingState.listen((state) async {
        if (state == win_wv.LoadingState.navigationCompleted) {
          try {
            await ctrl.executeScript(_bridgeScript(isWindows: true));
          } catch (_) {}
        }
      });
      if (widget.matchUrl != null && widget.matchUrl!.trim().isNotEmpty) {
        _winUrlSub = ctrl.url.listen((currentUrl) {
          if (_completed) return;
          if (currentUrl.contains(widget.matchUrl!.trim())) {
            _captureCookiesAndClose();
          }
        });
      }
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

  void _initMobile() {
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
          onPageFinished: (currentUrl) async {
            try {
              await _mobileCtrl?.runJavaScript(_bridgeScript(isWindows: false));
            } catch (_) {}
            if (!_completed &&
                widget.matchUrl != null &&
                widget.matchUrl!.trim().isNotEmpty &&
                currentUrl.contains(widget.matchUrl!.trim())) {
              _captureCookiesAndClose();
            }
          },
        ),
      );
    _mobileCtrl = ctrl;
    if (_hasHtml) {
      ctrl.loadHtmlString(
        _injectBridgeIntoHtml(widget.html!, isWindows: false),
      );
    } else if (widget.url != null && widget.url!.trim().isNotEmpty) {
      ctrl.loadRequest(Uri.parse(widget.url!.trim()));
    }
    _ready = true;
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
        if (uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http')) {
          launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
    }
  }

  Future<void> _captureCookiesAndClose() async {
    if (_completed || !mounted) return;
    String? captured;
    try {
      if (Platform.isWindows && _winCtrl != null) {
        final raw = await _winCtrl!.executeScript('document.cookie');
        captured = raw?.toString();
      } else if (_mobileCtrl != null) {
        final raw =
            await _mobileCtrl!.runJavaScriptReturningResult('document.cookie');
        captured = raw.toString();
        if (captured.startsWith('"') &&
            captured.endsWith('"') &&
            captured.length >= 2) {
          captured = jsonDecode(captured)?.toString();
        }
      }
    } catch (_) {}
    if (!mounted || _completed) return;
    _completed = true;
    Navigator.of(context).pop(captured);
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
                    onPressed: _captureCookiesAndClose,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Done'),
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

