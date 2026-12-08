import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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

  /// Renders a refractive `liquid_glass_widgets` card surface.
  static Widget glassCard({
    required Widget child,
    EdgeInsetsGeometry? padding,
    double? width,
    double? height,
  }) {
    return GlassContainer.card(
      width: width,
      height: height,
      padding: padding,
      child: child,
    );
  }

  /// Renders a `liquid_glass_widgets` container panel.
  static Widget glassPanel({
    required Widget child,
    EdgeInsetsGeometry? padding,
    double? width,
    double? height,
  }) {
    return GlassContainer(
      width: width,
      height: height,
      padding: padding,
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

