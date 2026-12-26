import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utils/device_spec.dart';
import '../utils/platform_helper.dart';

/// Mornye UI theme system: Apple-inspired pure dark/light surfaces,
/// translucent frosted glass controls, crisp hairline dividers, and tight radii.
class MornyeTheme {
  static const double radiusCover = 10.0;
  static const double radiusCard = 12.0;
  static const double radiusSheet = 32.0;

  /// Avoids ANGLE BackdropFilter GPU readbacks on Windows/Linux (which crash
  /// some drivers such as Intel Arc 140V) and on TVs where live blur causes
  /// frame drops over large viewports.
  static Widget glassBlur({
    required Widget child,
    double sigma = 20,
  }) {
    if (DeviceSpec.isTv ||
        (!kIsWeb && (PlatformHelper.isWindows || PlatformHelper.isLinux))) {
      return child;
    }
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }

  static Color scaffoldBackground(bool isDark) =>
      isDark ? Colors.black : const Color(0xFFF2F2F7);

  static Color sidebarBackground(bool isDark) =>
      isDark ? const Color(0xFF121214) : const Color(0xFFFFFFFF);

  static Color cardBackground(bool isDark) =>
      isDark ? const Color(0xFF1C1C1E) : Colors.white;

  static Color glassFill(bool isDark) => isDark
      ? const Color(0xFF1C1C1E).withValues(alpha: 0.72)
      : Colors.white.withValues(alpha: 0.78);

  static Color controlFill(bool isDark, {bool enabled = true}) {
    final base = isDark ? Colors.white : Colors.black;
    if (!enabled) return base.withValues(alpha: 0.04);
    return base.withValues(alpha: isDark ? 0.10 : 0.07);
  }

  static Color hairlineBorder(bool isDark) {
    final base = isDark ? Colors.white : Colors.black;
    return base.withValues(alpha: isDark ? 0.14 : 0.12);
  }

  static ThemeData buildTheme({
    required bool isDark,
    required Color accent,
    String? fontFamily,
  }) {
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final scaffoldBg = scaffoldBackground(isDark);
    final cardBg = cardBackground(isDark);
    final colorScheme = isDark
        ? ColorScheme.dark(
            primary: accent,
            secondary: accent,
            surface: cardBg,
          )
        : ColorScheme.light(
            primary: accent,
            secondary: accent,
            surface: cardBg,
          );

    final effectiveFamily = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : 'Inter';
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: effectiveFamily,
      textTheme: (isDark
              ? ThemeData.dark().textTheme
              : ThemeData.light().textTheme)
          .apply(fontFamily: effectiveFamily)
          .copyWith(
        displayLarge: const TextStyle(
            fontFamily: 'Google Sans Flex', fontWeight: FontWeight.w700),
        displayMedium: const TextStyle(
            fontFamily: 'Google Sans Flex', fontWeight: FontWeight.w700),
        headlineLarge: const TextStyle(
            fontFamily: 'Google Sans Flex', fontWeight: FontWeight.w700),
        headlineMedium: const TextStyle(
            fontFamily: 'Google Sans Flex', fontWeight: FontWeight.w700),
        titleLarge: const TextStyle(
            fontFamily: 'Google Sans Flex', fontWeight: FontWeight.w600),
      ),
      primaryColor: accent,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: isDark ? Colors.white : Colors.black,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          fontFamily: family,
        ),
        iconTheme: IconThemeData(
          color: isDark ? Colors.white : Colors.black,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: BorderSide(color: hairlineBorder(isDark), width: 0.5),
        ),
      ),
      dividerColor: hairlineBorder(isDark),
      sliderTheme: SliderThemeData(
        activeTrackColor: isDark ? Colors.white : Colors.black,
        inactiveTrackColor:
            (isDark ? Colors.white : Colors.black).withValues(alpha: 0.18),
        thumbColor: isDark ? Colors.white : Colors.black,
        overlayColor: accent.withValues(alpha: 0.14),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 5.0,
          pressedElevation: 1,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: 2.5,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: hairlineBorder(isDark), width: 0.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accent, width: 1),
        ),
        hintStyle: TextStyle(
          color: isDark ? Colors.white38 : Colors.black38,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cardBg,
        contentTextStyle: TextStyle(
          color: isDark ? Colors.white : Colors.black,
          fontFamily: family,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

