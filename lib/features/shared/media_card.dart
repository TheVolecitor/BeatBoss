import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'universal_image.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/mornye_theme.dart';

/// A pair of colours picked from [seed], so the same title always gets the
/// same placeholder.
List<Color> placeholderColors(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  final hue = (hash % 360).toDouble();
  return [
    HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor(),
    HSLColor.fromAHSL(1, (hue + 40) % 360, 0.5, 0.22).toColor(),
  ];
}

/// Cover art, or a gradient with a note icon when there is no image (or it
/// fails to load).
class CoverArt extends StatelessWidget {
  final String? imageUrl;
  final String seed;
  final int? cacheWidth;
  final double iconSize;

  const CoverArt({
    super.key,
    required this.imageUrl,
    required this.seed,
    this.cacheWidth,
    this.iconSize = 40,
  });

  Widget _placeholder() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: placeholderColors(seed),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Icon(Icons.music_note,
            size: iconSize, color: Colors.white.withValues(alpha: 0.6)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url == null || url.isEmpty) return _placeholder();
    return AppArtworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      memCacheWidth: cacheWidth ??
          (MediaCard.width * MediaQuery.devicePixelRatioOf(context)).round(),
      placeholder: (_, __) => _placeholder(),
      errorWidget: (_, __, ___) => _placeholder(),
    );
  }
}

/// Square (or round, for artists) art with a title and subtitle below it.
class MediaCard extends StatelessWidget {
  final String? imageUrl;
  final String title;
  final String? subtitle;
  final bool circle;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapUpCallback? onSecondaryTapUp;

  /// Overflow menu drawn over the top-right corner of the art.
  final Widget? menu;

  const MediaCard({
    super.key,
    this.imageUrl,
    required this.title,
    this.subtitle,
    this.circle = false,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.menu,
  });

  static const double width = 150;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardRadiusValue = switch (uiStyle) {
      AppUiStyle.beatboss => 12.0,
      AppUiStyle.aurora || AppUiStyle.liquid => 16.0,
      AppUiStyle.mornye => MornyeTheme.radiusCover,
      AppUiStyle.monolith => 0.0,
    };
    final radius = BorderRadius.circular(circle ? width : cardRadiusValue);

    final cardContent = Column(
          crossAxisAlignment:
              circle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: uiStyle == AppUiStyle.mornye
                            ? Border.all(
                                color: MornyeTheme.hairlineBorder(isDark),
                                width: 0.6,
                              )
                            : uiStyle == AppUiStyle.liquid
                                ? Border.all(
                                    color: LiquidGlassTheme.hairlineBorder(
                                        isDark),
                                    width: 0.6,
                                  )
                                : null,
                        boxShadow: uiStyle == AppUiStyle.aurora
                            ? [
                                BoxShadow(
                                  color: scheme.primary.withValues(alpha: 0.18),
                                  blurRadius: 12,
                                  offset: const Offset(0, 5),
                                ),
                              ]
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                      ),
                      child: ClipRRect(
                        borderRadius: radius,
                        child: CoverArt(imageUrl: imageUrl, seed: title),
                      ),
                    ),
                  ),
                  if (menu != null)
                    Positioned(
                        top: 5,
                        right: 5,
                        child:
                            Material(color: Colors.transparent, child: menu)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: circle ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: circle ? TextAlign.center : TextAlign.start,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
          ],
        );

    return RepaintBoundary(
      child: Semantics(
        label: subtitle != null ? '$title, $subtitle' : title,
        button: onTap != null,
        child: SizedBox(
          width: width,
          child: GestureDetector(
            onSecondaryTapUp: onSecondaryTapUp,
            child: uiStyle == AppUiStyle.liquid && !circle
                ? LiquidGlassTheme.glassSurface(
                    radius: 16.0,
                    padding: const EdgeInsets.all(8),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: onTap,
                        onLongPress: onLongPress,
                        borderRadius: BorderRadius.circular(12),
                        child: cardContent,
                      ),
                    ),
                  )
                : InkWell(
                    onTap: onTap,
                    onLongPress: onLongPress,
                    borderRadius: BorderRadius.circular(12),
                    child: cardContent,
                  ),
          ),
        ),
      ),
    );
  }
}
