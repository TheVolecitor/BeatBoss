import 'package:flutter/material.dart';

class AppTheme {
  // BeatBoss Color Palette
  static Color accentColor = const Color(0xFF1DB954);
  static Color get primaryGreen => accentColor;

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
  ];

  static const Color darkBackground = Color(0xFF020202);
  static const Color darkSidebar = Color(0xFF0A0A0A);
  static const Color darkCard = Color(0xFF1A1A1A);
  static const Color lightBackground = Color(0xFFF0F0F3); // Darker off-white
  static const Color lightSidebar = Color(0xFFE8E8EB);
  static const Color lightCard =
      Color(0xFFFFFFFF); // Keep cards white for contrast, background is darker

  static ThemeData get darkTheme => buildDarkTheme();

  static ThemeData buildDarkTheme({String? fontFamily}) {
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: family,
      primaryColor: primaryGreen,
      scaffoldBackgroundColor: darkBackground,
      colorScheme: ColorScheme.dark(
        primary: primaryGreen,
        secondary: primaryGreen,
        surface: darkCard,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: darkBackground,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          fontFamily: family,
        ),
      ),
      cardTheme: CardThemeData(
        color: darkCard,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 5.5,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: 2.5,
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
        fillColor: darkCard,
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
        backgroundColor: darkCard.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: primaryGreen,
        contentTextStyle: TextStyle(color: Colors.black, fontFamily: family),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static ThemeData get lightTheme => buildLightTheme();

  static ThemeData buildLightTheme({String? fontFamily}) {
    final family = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: family,
      primaryColor: primaryGreen,
      scaffoldBackgroundColor: lightBackground,
      colorScheme: ColorScheme.light(
        primary: primaryGreen,
        secondary: primaryGreen,
        surface: lightCard,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: lightBackground,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.black,
          fontSize: 24,
          fontWeight: FontWeight.bold,
          fontFamily: family,
        ),
        iconTheme: const IconThemeData(color: Colors.black87),
      ),
      cardTheme: CardThemeData(
        color: lightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 5.5,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: 2.5,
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
        backgroundColor: lightCard.withValues(alpha: 0.95),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: primaryGreen,
        contentTextStyle: TextStyle(color: Colors.black, fontFamily: family),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
