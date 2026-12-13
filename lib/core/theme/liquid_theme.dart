import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Liquid Glass UI theme system powered by `liquid_glass_widgets`:
/// Translucent refractive glass panels, pill controls, 10/16/26px radii,
/// and live artwork-tinted ambient backdrops.
class LiquidGlassTheme {
  static const double radiusSmall = 10.0;
  static const double radiusArtwork = 12.0;
  static const double radiusMedium = 16.0;
  static const double radiusLarge = 26.0;

  static Color scaffoldBackground(bool isDark) =>
      isDark ? const Color(0xFF07090F) : const Color(0xFFF0F3F8);

  static Color sidebarBackground(bool isDark) =>
      isDark ? const Color(0xFF0D1018) : const Color(0xFFFFFFFF);

  static Color cardBackground(bool isDark) =>
      isDark ? const Color(0xFF151926) : const Color(0xFFFFFFFF);

  static Color hairlineBorder(bool isDark) =>
      (isDark ? Colors.white : Colors.black)
          .withValues(alpha: isDark ? 0.14 : 0.10);

  /// Bottom scroll clearance so content can scroll cleanly above the
  /// hoverable Liquid Glass dock + miniplayer on narrow/mobile screens.
  static double scrollBottomClearance(BuildContext context, {double base = 24}) {
    final padBottom = MediaQuery.paddingOf(context).bottom;
    final isNarrow = MediaQuery.sizeOf(context).width < 768;
    return base + (isNarrow ? math.max(padBottom, 144.0) : padBottom);
  }

  /// Lightweight frosted glass surface for scrolling cards, tiles, and shelves.
  /// Uses a zero-BackdropFilter translucent gradient + specular hairline border
  /// so scrolling lists stay locked at 60/120 fps.
  static Widget glassSurface({
    required Widget child,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    double radius = radiusMedium,
    double? width,
    double? height,
    Clip clipBehavior = Clip.antiAlias,
  }) {
    return Builder(
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final br = BorderRadius.circular(radius);
        Widget content = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: br,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      Colors.white.withValues(alpha: 0.095),
                      Colors.white.withValues(alpha: 0.045),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.84),
                      Colors.white.withValues(alpha: 0.64),
                    ],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.75),
              width: 0.8,
            ),
          ),
          child: Padding(padding: padding, child: child),
        );
        if (clipBehavior != Clip.none) {
          content = ClipRRect(
            borderRadius: br,
            clipBehavior: clipBehavior,
            child: content,
          );
        }
        if (width != null || height != null) {
          content = SizedBox(width: width, height: height, child: content);
        }
        return content;
      },
    );
  }

  /// Renders a lightweight frosted glass card surface.
  static Widget glassCard({
    required Widget child,
    EdgeInsetsGeometry? padding,
    double? width,
    double? height,
  }) {
    return glassSurface(
      width: width,
      height: height,
      padding: padding ?? EdgeInsets.zero,
      radius: radiusMedium,
      child: child,
    );
  }

  /// Renders a lightweight frosted glass container panel.
  static Widget glassPanel({
    required Widget child,
    EdgeInsetsGeometry? padding,
    double? width,
    double? height,
  }) {
    return glassSurface(
      width: width,
      height: height,
      padding: padding ?? EdgeInsets.zero,
      radius: radiusMedium,
      child: child,
    );
  }

  static ThemeData buildTheme({
    required bool isDark,
    required Color accent,
    String? fontFamily,
  }) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final scaffoldBg = scaffoldBackground(isDark);
    final cardBg = cardBackground(isDark);
    final customFamily = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    final effectiveFamily = customFamily ?? 'Google Sans Flex';

    final colorScheme = isDark
        ? ColorScheme.dark(
            primary: accent,
            onPrimary: Colors.white,
            secondary: accent,
            surface: cardBg,
          )
        : ColorScheme.light(
            primary: accent,
            onPrimary: Colors.white,
            secondary: accent,
            surface: cardBg,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: effectiveFamily,
      textTheme: (isDark
              ? ThemeData.dark().textTheme
              : ThemeData.light().textTheme)
          .apply(fontFamily: effectiveFamily),
      primaryColor: accent,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: isDark ? Colors.white : Colors.black,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          fontFamily: effectiveFamily,
        ),
        iconTheme: IconThemeData(color: isDark ? Colors.white : Colors.black),
      ),
      cardTheme: CardThemeData(
        color: cardBg.withValues(alpha: isDark ? 0.65 : 0.78),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          side: BorderSide(color: hairlineBorder(isDark), width: 0.75),
        ),
      ),
      dividerColor: hairlineBorder(isDark),
      sliderTheme: SliderThemeData(
        activeTrackColor: isDark ? Colors.white : Colors.black,
        inactiveTrackColor:
            (isDark ? Colors.white : Colors.black).withValues(alpha: 0.2),
        thumbColor: isDark ? Colors.white : Colors.black,
        overlayColor: accent.withValues(alpha: 0.16),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 5.5,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: 3.0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg.withValues(alpha: isDark ? 0.55 : 0.75),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: BorderSide(color: hairlineBorder(isDark), width: 0.75),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: BorderSide(color: accent, width: 1.2),
        ),
        hintStyle: TextStyle(
          color: isDark ? Colors.white38 : Colors.black38,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg.withValues(alpha: 0.90),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
          side: BorderSide(color: hairlineBorder(isDark), width: 0.75),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cardBg.withValues(alpha: 0.92),
        contentTextStyle: TextStyle(
          color: isDark ? Colors.white : Colors.black,
          fontFamily: effectiveFamily,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

