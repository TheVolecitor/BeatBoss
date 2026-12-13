import 'package:flutter/material.dart';

class PluginWebViewDialog {
  static Future<String?> show(
    BuildContext context, {
    required String title,
    String? url,
    String? html,
    String? matchUrl,
    dynamic initialValue,
  }) async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Plugin WebView is not supported on Web.'),
      ),
    );
    return null;
  }
}

