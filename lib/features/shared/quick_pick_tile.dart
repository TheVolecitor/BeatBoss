import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import 'media_card.dart';

/// Number of quick-pick columns for a given screen width.
int quickPickColumns(double width) {
  if (width < 768) return 2;
  if (width < 1200) return 3;
  return 4;
}

/// A compact row: small art and a title, filled with the surface colour.
class QuickPickTile extends StatelessWidget {
  final String title;
  final String? imageUrl;
  final bool playing;
  final VoidCallback? onTap;

  const QuickPickTile({
    super.key,
    required this.title,
    this.imageUrl,
    this.playing = false,
    this.onTap,
  });

  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uiStyle = context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = switch (uiStyle) {
      AppUiStyle.aurora || AppUiStyle.liquid => 14.0,
      AppUiStyle.mornye => 10.0,
      AppUiStyle.monolith => 0.0,
      AppUiStyle.beatboss => 8.0,
    };

    final rowContent = SizedBox(
      height: height,
      child: Row(
        children: [
          SizedBox(
            width: height,
            height: height,
            child: CoverArt(
                imageUrl: imageUrl,
                seed: title,
                cacheWidth: 150,
                iconSize: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: playing ? scheme.primary : scheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );

    if (uiStyle == AppUiStyle.liquid) {
      return LiquidGlassTheme.glassSurface(
        radius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: rowContent,
          ),
        ),
      );
    }

    return Material(
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: switch (uiStyle) {
          AppUiStyle.mornye => BorderSide(
              color: (isDark ? Colors.white : Colors.black)
                  .withValues(alpha: 0.08),
              width: 0.5,
            ),
          AppUiStyle.monolith => BorderSide(
              color: MonolithTheme.border(isDark),
              width: 1,
            ),
          AppUiStyle.beatboss ||
          AppUiStyle.aurora ||
          AppUiStyle.liquid =>
            BorderSide.none,
        },
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: rowContent,
      ),
    );
  }
}

/// [tiles] in a grid of [quickPickColumns] columns, each [QuickPickTile.height]
/// tall.
class QuickPickGrid extends StatelessWidget {
  final List<Widget> tiles;
  const QuickPickGrid({super.key, required this.tiles});

  static const double spacing = 10;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = quickPickColumns(MediaQuery.of(context).size.width);
      final tileWidth =
          (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final tile in tiles) SizedBox(width: tileWidth, child: tile),
        ],
      );
    });
  }
}
