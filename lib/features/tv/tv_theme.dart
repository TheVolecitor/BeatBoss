import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../shared/universal_image.dart';

/// Shared theme adapter for every TV screen so all 5 BeatBoss UI styles
/// (`beatboss`, `aurora`, `mornye`, `monolith`, `liquid`) look genuinely native
/// on the 10-foot TV layout.
class TvTheme {
  TvTheme._();

  static double cardRadius(AppUiStyle style, {double fallback = 14}) =>
      switch (style) {
        AppUiStyle.monolith => MonolithTheme.radius,
        AppUiStyle.mornye => MornyeTheme.radiusCard,
        AppUiStyle.aurora || AppUiStyle.liquid => LiquidGlassTheme.radiusMedium,
        AppUiStyle.beatboss => fallback,
      };

  static double coverRadius(AppUiStyle style) => switch (style) {
        AppUiStyle.monolith => MonolithTheme.radius,
        AppUiStyle.mornye => MornyeTheme.radiusCover,
        AppUiStyle.liquid => LiquidGlassTheme.radiusArtwork,
        AppUiStyle.aurora => 12.0,
        AppUiStyle.beatboss => 10.0,
      };

  static double chipRadius(AppUiStyle style) => switch (style) {
        AppUiStyle.monolith => MonolithTheme.radius,
        AppUiStyle.mornye => 10.0,
        AppUiStyle.aurora || AppUiStyle.liquid || AppUiStyle.beatboss => 20.0,
      };

  static String label(String text, AppUiStyle style) =>
      style == AppUiStyle.monolith ? text.toUpperCase() : text;

  static TextStyle displayStyle({
    required AppUiStyle style,
    required bool isDark,
    double size = 28,
    FontWeight weight = FontWeight.w800,
    Color? color,
  }) {
    final fg = color ?? (isDark ? Colors.white : Colors.black87);
    return switch (style) {
      AppUiStyle.monolith => MonolithTheme.displayStyle(
          isDark: isDark,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: 1.3,
          color: fg,
        ),
      AppUiStyle.mornye => TextStyle(
          fontFamily: 'Google Sans Flex',
          fontSize: size,
          fontWeight: weight,
          letterSpacing: -0.4,
          color: fg,
        ),
      AppUiStyle.aurora => TextStyle(
          fontFamily: 'LexendDeca',
          fontSize: size,
          fontWeight: weight,
          letterSpacing: -0.2,
          color: fg,
        ),
      AppUiStyle.liquid || AppUiStyle.beatboss => TextStyle(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: -0.3,
          color: fg,
        ),
    };
  }

  static TextStyle bodyStyle({
    required AppUiStyle style,
    required bool isDark,
    double size = 14,
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) {
    final fg = color ?? (isDark ? Colors.white : Colors.black87);
    return switch (style) {
      AppUiStyle.monolith => MonolithTheme.monoStyle(
          isDark: isDark,
          fontSize: size - 0.5,
          fontWeight: weight,
          color: fg,
        ),
      AppUiStyle.mornye => TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          fontWeight: weight,
          color: fg,
        ),
      AppUiStyle.aurora => TextStyle(
          fontFamily: 'LexendDeca',
          fontSize: size,
          fontWeight: weight,
          color: fg,
        ),
      AppUiStyle.liquid || AppUiStyle.beatboss => TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: fg,
        ),
    };
  }

  static TextStyle mutedStyle({
    required AppUiStyle style,
    required bool isDark,
    double size = 12.5,
  }) =>
      bodyStyle(
        style: style,
        isDark: isDark,
        size: size,
        weight: FontWeight.w400,
        color: style == AppUiStyle.monolith
            ? MonolithTheme.mutedText(isDark)
            : (isDark ? Colors.white60 : Colors.black54),
      );

  /// Wraps a TV card/panel in the native surface of [style] - including
  /// `LiquidGlassTheme.glassSurface` on Liquid, sharp 1px borders on Monolith,
  /// hairline borders on Mornye, and accent-tinted cards on Aurora.
  static Widget surface({
    required AppUiStyle style,
    required bool isDark,
    required Widget child,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    double? radius,
    Color? borderColor,
    double? borderWidth,
    bool highlight = false,
    Color? accent,
  }) {
    final r = radius ?? cardRadius(style);
    if (style == AppUiStyle.liquid) {
      return LiquidGlassTheme.glassSurface(
        radius: r,
        padding: padding,
        child: highlight && accent != null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(r),
                ),
                child: child,
              )
            : child,
      );
    }

    final Border? border = switch (style) {
      AppUiStyle.monolith => Border.all(
          color: borderColor ??
              (highlight && accent != null
                  ? accent
                  : MonolithTheme.border(isDark)),
          width: borderWidth ?? (highlight ? 1.8 : 1.0),
        ),
      AppUiStyle.mornye => Border.all(
          color: borderColor ??
              (highlight && accent != null
                  ? accent.withValues(alpha: 0.55)
                  : MornyeTheme.hairlineBorder(isDark)),
          width: borderWidth ?? 0.8,
        ),
      AppUiStyle.aurora ||
      AppUiStyle.beatboss =>
        (borderColor != null || (highlight && accent != null))
            ? Border.all(
                color: borderColor ?? accent!.withValues(alpha: 0.55),
                width: borderWidth ?? 1.0,
              )
            : null,
      AppUiStyle.liquid => null,
    };

    final bg = highlight && accent != null
        ? Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.16 : 0.10),
            AppTheme.cardBackground(isDark, style),
          )
        : AppTheme.cardBackground(isDark, style);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(r),
        border: border,
      ),
      child: child,
    );
  }

  /// Theme-native icon set for the TV navigation rail.
  static IconData navIcon(int index, AppUiStyle style) {
    return switch (style) {
      AppUiStyle.aurora => switch (index) {
          0 => Broken.home,
          1 => Broken.search_normal,
          2 => Broken.music_library_2,
          3 => Broken.category_2,
          4 => Broken.setting_2,
          _ => Broken.play_circle,
        },
      AppUiStyle.mornye || AppUiStyle.liquid => switch (index) {
          0 => CupertinoIcons.house_fill,
          1 => CupertinoIcons.search,
          2 => CupertinoIcons.music_albums_fill,
          3 => CupertinoIcons.square_grid_2x2_fill,
          4 => CupertinoIcons.gear_alt_fill,
          _ => CupertinoIcons.play_circle_fill,
        },
      AppUiStyle.beatboss || AppUiStyle.monolith => switch (index) {
          0 => Icons.home_rounded,
          1 => Icons.search_rounded,
          2 => Icons.library_music_rounded,
          3 => Icons.extension_rounded,
          4 => Icons.settings_rounded,
          _ => Icons.play_circle_rounded,
        },
    };
  }

  static IconData backIcon(AppUiStyle style) => switch (style) {
        AppUiStyle.aurora => Broken.arrow_left_2,
        AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.back,
        AppUiStyle.beatboss || AppUiStyle.monolith => Icons.arrow_back_rounded,
      };

  static IconData playIcon(AppUiStyle style, bool isPlaying) => switch (style) {
        AppUiStyle.mornye ||
        AppUiStyle.liquid =>
          isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
        AppUiStyle.aurora => isPlaying ? Broken.pause : Broken.play,
        AppUiStyle.beatboss ||
        AppUiStyle.monolith =>
          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      };

  static IconData prevIcon(AppUiStyle style) => switch (style) {
        AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.backward_fill,
        AppUiStyle.aurora => Broken.previous,
        AppUiStyle.beatboss ||
        AppUiStyle.monolith =>
          Icons.skip_previous_rounded,
      };

  static IconData nextIcon(AppUiStyle style) => switch (style) {
        AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.forward_fill,
        AppUiStyle.aurora => Broken.next,
        AppUiStyle.beatboss || AppUiStyle.monolith => Icons.skip_next_rounded,
      };

  /// Subtle ambient backdrop used by Liquid and Aurora on TV without heavy
  /// per-card GPU blur passes (safe for low-end Android TV boxes).
  static Widget ambientBackdrop({
    required AppUiStyle style,
    required bool isDark,
    required Color accent,
    required String? coverUrl,
    required Widget child,
  }) {
    if (style == AppUiStyle.monolith) {
      return ColoredBox(
        color: MonolithTheme.scaffoldBackground(isDark),
        child: child,
      );
    }

    if (style == AppUiStyle.liquid || style == AppUiStyle.aurora) {
      return Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.55, -0.65),
                radius: 1.35,
                colors: [
                  accent.withValues(
                    alpha: style == AppUiStyle.liquid
                        ? (isDark ? 0.24 : 0.16)
                        : (isDark ? 0.18 : 0.14),
                  ),
                  AppTheme.shellBackground(isDark, style),
                ],
              ),
            ),
          ),
          if (style == AppUiStyle.liquid &&
              coverUrl != null &&
              coverUrl.isNotEmpty)
            Opacity(
              opacity: isDark ? 0.18 : 0.10,
              child: AppArtworkImage(imageUrl: coverUrl, fit: BoxFit.cover),
            ),
          child,
        ],
      );
    }

    return ColoredBox(
      color: AppTheme.shellBackground(isDark, style),
      child: child,
    );
  }
}
