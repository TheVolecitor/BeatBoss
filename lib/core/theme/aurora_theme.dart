import 'package:flutter/material.dart';

/// Aurora UI theme system: dynamic album-art-tinted Material 3 surfaces,
/// elevated card blending, thick pill-thumb sliders, and rounded geometry.
class AuroraTheme {
  static Color scaffoldBackground(bool isDark, Color accent) {
    return isDark
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.05),
            const Color(0xFF060608),
          )
        : Color.alphaBlend(
            accent.withValues(alpha: 0.10),
            const Color(0xFFF6F6FA),
          );
  }

  static Color sidebarBackground(bool isDark, Color accent) {
    return isDark
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.08),
            const Color(0xFF0E0E13),
          )
        : Color.alphaBlend(
            accent.withValues(alpha: 0.14),
            const Color(0xFFEEEEF5),
          );
  }

  static Color cardBackground(bool isDark, Color accent) {
    return isDark
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.15),
            const Color(0xFF19191F),
          )
        : Color.alphaBlend(
            accent.withValues(alpha: 0.12),
            Colors.white,
          );
  }

  static ThemeData buildTheme({
    required bool isDark,
    required Color accent,
    String? fontFamily,
  }) {
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : 'LexendDeca';
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    final scaffoldBg = scaffoldBackground(isDark, accent);
    final cardBg = cardBackground(isDark, accent);
    final dialogBg = isDark
        ? Color.alphaBlend(accent.withValues(alpha: 0.10), const Color(0xFF111115))
        : Color.alphaBlend(accent.withValues(alpha: 0.18), Colors.white);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: family,
      primaryColor: accent,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      splashFactory: InkRipple.splashFactory,
      applyElevationOverlayColor: false,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: isDark ? Colors.white : Colors.black,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          fontFamily: family,
        ),
        iconTheme: IconThemeData(
          color: isDark ? Colors.white70 : Colors.black87,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      iconTheme: IconThemeData(
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.25),
          isDark ? Colors.white70 : Colors.black87,
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 5.5,
        activeTrackColor: colorScheme.primary.withValues(alpha: 0.90),
        secondaryActiveTrackColor: colorScheme.primary.withValues(alpha: 0.35),
        inactiveTrackColor: colorScheme.secondary.withValues(alpha: 0.20),
        thumbColor: colorScheme.primary,
        overlayColor: colorScheme.primary.withValues(alpha: 0.18),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 7.0,
          pressedElevation: 3,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        tickMarkShape: SliderTickMarkShape.noTickMark,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        hintStyle: TextStyle(
          color: isDark ? Colors.white38 : Colors.black38,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dialogBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colorScheme.primaryContainer,
        contentTextStyle: TextStyle(
          color: colorScheme.onPrimaryContainer,
          fontFamily: family,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

