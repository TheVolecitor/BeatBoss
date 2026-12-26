import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'aurora_theme.dart';
import 'liquid_theme.dart';
import 'monolith_theme.dart';
import 'mornye_theme.dart';

/// App-wide UI layout & visual theme preset.
enum AppUiStyle { beatboss, aurora, mornye, monolith, liquid }

AppUiStyle uiStyleFromString(String? raw) {
  return AppUiStyle.values.firstWhere(
    (s) => s.name == raw,
    orElse: () => AppUiStyle.beatboss,
  );
}

class AppTheme {
  // BeatBoss Color Palette
  static const PageTransitionsTheme _fluidPageTransitions =
      PageTransitionsTheme(
    builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: _FluidFadeSlideTransitionsBuilder(),
      TargetPlatform.linux: _FluidFadeSlideTransitionsBuilder(),
    },
  );

  static ThemeData _withFluidTransitions(ThemeData theme) =>
      theme.copyWith(pageTransitionsTheme: _fluidPageTransitions);
  static Color accentColor = const Color(0xFF1DB954);
  static Color get primaryGreen => accentColor;
  static AppUiStyle uiStyle = AppUiStyle.beatboss;

  static Color shellBackground(bool isDark, [AppUiStyle? style]) {
    switch (style ?? uiStyle) {
      case AppUiStyle.beatboss:
        return isDark ? darkBackground : lightBackground;
      case AppUiStyle.aurora:
        return AuroraTheme.scaffoldBackground(isDark, accentColor);
      case AppUiStyle.mornye:
        return MornyeTheme.scaffoldBackground(isDark);
      case AppUiStyle.monolith:
        return MonolithTheme.scaffoldBackground(isDark);
      case AppUiStyle.liquid:
        return LiquidGlassTheme.scaffoldBackground(isDark);
    }
  }

  static Color sidebarBackground(bool isDark, [AppUiStyle? style]) {
    switch (style ?? uiStyle) {
      case AppUiStyle.beatboss:
        return isDark ? darkSidebar : lightSidebar;
      case AppUiStyle.aurora:
        return AuroraTheme.sidebarBackground(isDark, accentColor);
      case AppUiStyle.mornye:
        return MornyeTheme.sidebarBackground(isDark);
      case AppUiStyle.monolith:
        return MonolithTheme.sidebarBackground(isDark);
      case AppUiStyle.liquid:
        return LiquidGlassTheme.sidebarBackground(isDark);
    }
  }

  static Color cardBackground(bool isDark, [AppUiStyle? style]) {
    switch (style ?? uiStyle) {
      case AppUiStyle.beatboss:
        return isDark ? darkCard : lightCard;
      case AppUiStyle.aurora:
        return AuroraTheme.cardBackground(isDark, accentColor);
      case AppUiStyle.mornye:
        return MornyeTheme.cardBackground(isDark);
      case AppUiStyle.monolith:
        return MonolithTheme.cardBackground(isDark);
      case AppUiStyle.liquid:
        return LiquidGlassTheme.cardBackground(isDark);
    }
  }

  static const List<({String name, Color color})> accentPresets = [
    (name: 'Spotify Green', color: Color(0xFF1DB954)),
    (name: 'Electric Blue', color: Color(0xFF3B82F6)),
    (name: 'Violet', color: Color(0xFF8B5CF6)),
    (name: 'Crimson Rose', color: Color(0xFFF43F5E)),
    (name: 'Amber Gold', color: Color(0xFFF59E0B)),
    (name: 'Ocean Teal', color: Color(0xFF14B8A6)),
    (name: 'Coral Orange', color: Color(0xFFFF6B35)),
    (name: 'Indigo', color: Color(0xFF5C6BC0)),
    (name: 'Hot Pink', color: Color(0xFFEC4899)),
    (name: 'Cyan', color: Color(0xFF06B6D4)),
    (name: 'Lime', color: Color(0xFF84CC16)),
    (name: 'Silver', color: Color(0xFFE5E7EB)),
    (name: 'Monolith Red', color: Color(0xFFE52A20)),
  ];

  static const Color darkBackground = Color(0xFF020202);
  static const Color darkSidebar = Color(0xFF0A0A0A);
  static const Color darkCard = Color(0xFF1A1A1A);
  static const Color lightBackground = Color(0xFFF0F0F3); // Darker off-white
  static const Color lightSidebar = Color(0xFFE8E8EB);
  static const Color lightCard =
      Color(0xFFFFFFFF); // Keep cards white for contrast, background is darker

  static ThemeData get darkTheme => buildDarkTheme();

  static ThemeData buildDarkTheme({
    String? fontFamily,
    AppUiStyle uiStyle = AppUiStyle.beatboss,
  }) {
    if (uiStyle == AppUiStyle.aurora) {
      return _withFluidTransitions(AuroraTheme.buildTheme(
        isDark: true,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.mornye) {
      return _withFluidTransitions(MornyeTheme.buildTheme(
        isDark: true,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.monolith) {
      return _withFluidTransitions(MonolithTheme.buildTheme(
        isDark: true,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.liquid) {
      return _withFluidTransitions(LiquidGlassTheme.buildTheme(
        isDark: true,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    final scaffoldBg = shellBackground(true, uiStyle);
    final cardBg = cardBackground(true, uiStyle);
    final cardShapeRadius = uiStyle == AppUiStyle.aurora ? 16.0 : 12.0;
    final dialogRadius = uiStyle == AppUiStyle.beatboss ? 15.0 : 24.0;
    final colorScheme = uiStyle == AppUiStyle.aurora
        ? ColorScheme.fromSeed(
            seedColor: primaryGreen,
            brightness: Brightness.dark,
            dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
          )
        : ColorScheme.dark(
            primary: primaryGreen,
            secondary: primaryGreen,
            surface: cardBg,
          );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: family,
      primaryColor: primaryGreen,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: primaryGreen),
        actionsIconTheme: IconThemeData(color: primaryGreen),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: scaffoldBg,
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          fontFamily: family,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cardShapeRadius)),
      ),
      iconTheme: const IconThemeData(color: Colors.white70),
      textTheme: const TextTheme(
        headlineLarge:
            TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        headlineMedium:
            TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        titleLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        titleMedium: TextStyle(color: Colors.white),
        bodyLarge: TextStyle(color: Colors.white),
        bodyMedium: TextStyle(color: Colors.white70),
        bodySmall: TextStyle(color: Colors.white30),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryGreen,
        inactiveTrackColor: Colors.white12,
        thumbColor: primaryGreen,
        overlayColor: primaryGreen.withValues(alpha: 0.16),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: uiStyle == AppUiStyle.aurora ? 7.0 : 5.5,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: uiStyle == AppUiStyle.aurora ? 5.0 : 2.5,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryGreen,
          foregroundColor: Colors.black,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: primaryGreen),
        ),
        hintStyle: const TextStyle(color: Colors.white30),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg.withValues(alpha: 0.96),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dialogRadius)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: primaryGreen,
        contentTextStyle: TextStyle(color: Colors.black, fontFamily: family),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        behavior: SnackBarBehavior.floating,
      ),
      pageTransitionsTheme: _fluidPageTransitions,
    );
  }

  static ThemeData get lightTheme => buildLightTheme();

  static ThemeData buildLightTheme({
    String? fontFamily,
    AppUiStyle uiStyle = AppUiStyle.beatboss,
  }) {
    if (uiStyle == AppUiStyle.aurora) {
      return _withFluidTransitions(AuroraTheme.buildTheme(
        isDark: false,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.mornye) {
      return _withFluidTransitions(MornyeTheme.buildTheme(
        isDark: false,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.monolith) {
      return _withFluidTransitions(MonolithTheme.buildTheme(
        isDark: false,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    if (uiStyle == AppUiStyle.liquid) {
      return _withFluidTransitions(LiquidGlassTheme.buildTheme(
        isDark: false,
        accent: primaryGreen,
        fontFamily: fontFamily,
      ));
    }
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    final scaffoldBg = shellBackground(false, uiStyle);
    final cardBg = cardBackground(false, uiStyle);
    final cardShapeRadius = uiStyle == AppUiStyle.aurora ? 16.0 : 12.0;
    final dialogRadius = uiStyle == AppUiStyle.beatboss ? 15.0 : 24.0;
    final colorScheme = uiStyle == AppUiStyle.aurora
        ? ColorScheme.fromSeed(
            seedColor: primaryGreen,
            brightness: Brightness.light,
            dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
          )
        : ColorScheme.light(
            primary: primaryGreen,
            secondary: primaryGreen,
            surface: cardBg,
          );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: family,
      primaryColor: primaryGreen,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.black,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          fontFamily: family,
        ),
        iconTheme: IconThemeData(color: primaryGreen),
        actionsIconTheme: IconThemeData(color: primaryGreen),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
          systemNavigationBarColor: scaffoldBg,
          systemNavigationBarIconBrightness: Brightness.dark,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cardShapeRadius)),
      ),
      iconTheme: const IconThemeData(color: Colors.black54),
      textTheme: const TextTheme(
        headlineLarge:
            TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        headlineMedium:
            TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        titleLarge: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        titleMedium: TextStyle(color: Colors.black, fontSize: 17),
        bodyLarge: TextStyle(color: Colors.black, fontSize: 17),
        bodyMedium: TextStyle(
            color: Colors.black87, fontSize: 15), // Darker for readability
        bodySmall: TextStyle(color: Colors.black54), // Darker for readability
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryGreen,
        inactiveTrackColor: Colors.black12,
        thumbColor: primaryGreen,
        overlayColor: primaryGreen.withValues(alpha: 0.16),
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: uiStyle == AppUiStyle.aurora ? 7.0 : 5.5,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: uiStyle == AppUiStyle.aurora ? 5.0 : 2.5,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryGreen,
          foregroundColor: Colors.black,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightSidebar,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: primaryGreen),
        ),
        hintStyle: const TextStyle(color: Colors.black38),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg.withValues(alpha: 0.96),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dialogRadius)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: primaryGreen,
        contentTextStyle: TextStyle(color: Colors.black, fontFamily: family),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        behavior: SnackBarBehavior.floating,
      ),
      pageTransitionsTheme: _fluidPageTransitions,
    );
  }
}

class _FluidFadeSlideTransitionsBuilder extends PageTransitionsBuilder {
  const _FluidFadeSlideTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.035, 0.0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
