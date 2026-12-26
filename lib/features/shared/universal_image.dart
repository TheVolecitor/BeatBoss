import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/utils/platform_helper.dart';

String _getProxiedUrl(String url) {
  return url;
}

/// Computes the exact physical pixel decode width for [logicalWidth] using
/// [MediaQuery.devicePixelRatioOf]. Returns `null` when [maxQuality] is true
/// (e.g. fullscreen player cover art) so the image decodes at full resolution.
int? artworkCacheWidth(
  BuildContext context,
  double? logicalWidth, {
  bool maxQuality = false,
}) {
  if (maxQuality) return null;
  if (logicalWidth == null || !logicalWidth.isFinite || logicalWidth <= 0) {
    return null;
  }
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return (logicalWidth * dpr).round().clamp(32, 1200);
}

bool isRemoteImageUrl(String url) =>
    url.startsWith('http://') || url.startsWith('https://');

/// Renders either a [CachedNetworkImage] for remote URLs or a local file image
/// for on-device artwork paths, respecting exact physical pixel decode bounds.
class AppArtworkImage extends StatelessWidget {
  final String imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final int? memCacheWidth;
  final Widget Function(BuildContext, String)? placeholder;
  final Widget Function(BuildContext, String, dynamic)? errorWidget;

  const AppArtworkImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.memCacheWidth,
    this.placeholder,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    if (!isRemoteImageUrl(imageUrl)) {
      return PlatformHelper.buildLocalFileImage(
        imageUrl,
        fit: fit,
        width: width,
        height: height,
        cacheWidth: memCacheWidth,
        errorBuilder: errorWidget != null
            ? (ctx, err, _) => errorWidget!(ctx, imageUrl, err)
            : null,
      );
    }
    return CachedNetworkImage(
      imageUrl: imageUrl,
      fit: fit,
      width: width,
      height: height,
      memCacheWidth: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 160),
      fadeOutDuration: const Duration(milliseconds: 100),
      placeholder: placeholder,
      errorWidget: errorWidget,
    );
  }
}

/// A drop-in replacement for CachedNetworkImage that safely falls back to
/// Image.network (with a CORS proxy) on Flutter Web/WASM.
class UniversalImage extends StatelessWidget {
  final String imageUrl;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final Widget Function(BuildContext, String, dynamic)? errorWidget;

  const UniversalImage({
    super.key,
    required this.imageUrl,
    this.fit,
    this.width,
    this.height,
    this.errorWidget,
  });

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return Image.network(
        _getProxiedUrl(imageUrl),
        fit: fit,
        width: width,
        height: height,
        errorBuilder: errorWidget != null
            ? (context, error, stackTrace) =>
                errorWidget!(context, imageUrl, error)
            : null,
      );
    } else {
      return CachedNetworkImage(
        imageUrl: imageUrl,
        fit: fit,
        width: width,
        height: height,
        memCacheWidth: artworkCacheWidth(context, width),
        errorWidget: errorWidget,
      );
    }
  }
}

/// A drop-in replacement for CachedNetworkImageProvider
ImageProvider getUniversalImageProvider(String imageUrl) {
  if (kIsWeb) {
    return NetworkImage(_getProxiedUrl(imageUrl));
  } else {
    return CachedNetworkImageProvider(imageUrl, maxWidth: 400);
  }
}
