import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/addon_logo_cache.dart';

/// Displays an addon's logo from bundled assets or [AddonLogoCache] (RAM + Hive),
/// preventing repeat network fetches until the addon is reloaded or uninstalled.
class AddonLogoImage extends StatefulWidget {
  final String addonId;
  final String? iconUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final IconData fallbackIcon;
  final double fallbackSize;

  const AddonLogoImage({
    super.key,
    required this.addonId,
    required this.iconUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.extension,
    this.fallbackSize = 24,
  });

  @override
  State<AddonLogoImage> createState() => _AddonLogoImageState();
}

class _AddonLogoImageState extends State<AddonLogoImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant AddonLogoImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.addonId != widget.addonId ||
        oldWidget.iconUrl != widget.iconUrl) {
      _resolve();
    }
  }

  void _resolve() {
    final url = widget.iconUrl;
    if (url == null || url.isEmpty || url.startsWith('assets/')) {
      _bytes = null;
      return;
    }
    final sync = AddonLogoCache.instance.getCachedSync(widget.addonId, url);
    _bytes = sync;
    if (sync != null) return;

    AddonLogoCache.instance.getOrFetch(widget.addonId, url).then((fetched) {
      if (!mounted) return;
      if (widget.iconUrl != url || widget.addonId != widget.addonId) return;
      if (fetched != null) {
        setState(() => _bytes = fetched);
      }
    });
  }

  Widget _fallback() => SizedBox(
        width: widget.width,
        height: widget.height,
        child: Center(
          child: Icon(widget.fallbackIcon, size: widget.fallbackSize),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final url = widget.iconUrl;
    if (url == null || url.isEmpty) {
      return _fallback();
    }
    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }
    final bytes = _bytes;
    if (bytes == null) {
      return _fallback();
    }
    return Image.memory(
      bytes,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _fallback(),
    );
  }
}

