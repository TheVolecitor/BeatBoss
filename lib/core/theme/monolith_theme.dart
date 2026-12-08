import 'package:flutter/material.dart';

/// NullBeat Monolith UI theme system:
/// Pure OLED black (#000000), sharp 0px brutalist geometry, 1px #2A2A2A
/// borders, crimson accent (#E52A20), bold uppercase display headers, and
/// crisp monospace technical metadata.
class MonolithTheme {
  static const double radius = 0.0;
  static const double borderWidth = 1.0;
  static const Color defaultAccent = Color(0xFFE52A20);

  static const String displayFamily = 'SpaceMono';
  static const String monoFamily = 'SpaceMono';
  static const List<String> monoFallback = [
    'SpaceMono',
    'JetBrains Mono',
    'Cascadia Mono',
    'SF Mono',
    'Consolas',
    'monospace',
  ];

  static Color scaffoldBackground(bool isDark) =>
      isDark ? const Color(0xFF000000) : const Color(0xFFF4F4F4);

  static Color sidebarBackground(bool isDark) =>
      isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);

  static Color cardBackground(bool isDark) =>
      isDark ? const Color(0xFF0A0A0A) : const Color(0xFFFFFFFF);

  static Color surfaceRaised(bool isDark) =>
      isDark ? const Color(0xFF111111) : const Color(0xFFEBEBEB);

  static Color border(bool isDark) =>
      isDark ? const Color(0xFF2A2A2A) : const Color(0xFFD0D0D0);

  static Color mutedText(bool isDark) =>
      isDark ? const Color(0xFF8E8E93) : const Color(0xFF555555);

  static TextStyle displayStyle({
    required bool isDark,
    double fontSize = 26,
    FontWeight fontWeight = FontWeight.w700,
    double letterSpacing = 1.2,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontFamilyFallback: monoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      color: color ?? (isDark ? Colors.white : Colors.black),
    );
  }

  static TextStyle monoStyle({
    required bool isDark,
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w400,
    double letterSpacing = 0.4,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontFamilyFallback: monoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      color: color ?? (isDark ? Colors.white : Colors.black),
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
    final borderCol = border(isDark);
    final fg = isDark ? Colors.white : Colors.black;
    final muted = mutedText(isDark);
    final customFamily = (fontFamily != null && fontFamily.trim().isNotEmpty)
        ? fontFamily.trim()
        : null;

    final colorScheme = (isDark
            ? ColorScheme.dark(
                primary: accent,
                onPrimary: Colors.white,
                secondary: accent,
                onSecondary: Colors.white,
                surface: cardBg,
                onSurface: fg,
              )
            : ColorScheme.light(
                primary: accent,
                onPrimary: Colors.white,
                secondary: accent,
                onSecondary: Colors.white,
                surface: cardBg,
                onSurface: fg,
              ))
        .copyWith(outline: borderCol);

    final baseTextTheme =
        (isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme)
            .apply(
      fontFamily: customFamily ?? monoFamily,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: customFamily ?? monoFamily,
      textTheme: baseTextTheme.copyWith(
        displayLarge: displayStyle(isDark: isDark, fontSize: 34),
        displayMedium: displayStyle(isDark: isDark, fontSize: 28),
        headlineLarge: displayStyle(isDark: isDark, fontSize: 24),
        headlineMedium: displayStyle(
          isDark: isDark,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
        titleLarge: displayStyle(
          isDark: isDark,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
        titleMedium: monoStyle(
          isDark: isDark,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: monoStyle(isDark: isDark, fontSize: 14),
        bodyMedium: monoStyle(isDark: isDark, fontSize: 13, color: muted),
        bodySmall: monoStyle(isDark: isDark, fontSize: 11, color: muted),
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
        titleTextStyle: displayStyle(
          isDark: isDark,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
        ),
        iconTheme: IconThemeData(color: fg),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: borderCol, width: borderWidth),
        ),
      ),
      dividerColor: borderCol,
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return isDark ? const Color(0xFF9A9AA0) : const Color(0xFF666666);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accent.withValues(alpha: 0.26);
          }
          return surfaceRaised(isDark);
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return borderCol;
        }),
        trackOutlineWidth: const WidgetStatePropertyAll(1.0),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        side: BorderSide(color: borderCol, width: 1),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBg,
        selectedColor: accent.withValues(alpha: 0.18),
        side: BorderSide(color: borderCol, width: 1),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        labelStyle: monoStyle(isDark: isDark, fontSize: 12),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: borderCol,
        thumbColor: Colors.white,
        overlayColor: accent.withValues(alpha: 0.18),
        trackShape: const RectangularSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 4.0,
          pressedElevation: 0,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackHeight: 3.0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          side: BorderSide(color: borderCol, width: borderWidth),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardBg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: borderCol, width: borderWidth),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: borderCol, width: borderWidth),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: accent, width: borderWidth),
        ),
        hintStyle: monoStyle(isDark: isDark, fontSize: 13, color: muted),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: borderCol, width: borderWidth),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceRaised(isDark),
        contentTextStyle: monoStyle(isDark: isDark, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: borderCol, width: borderWidth),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Sharp 0px rectangular toggle matching NullBeat Monolith's brutalist geometry.
class MonolithSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const MonolithSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    final enabled = onChanged != null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 44,
          height: 22,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value
                ? accent.withValues(alpha: 0.22)
                : MonolithTheme.surfaceRaised(isDark),
            border: Border.all(
              color: value ? accent : MonolithTheme.border(isDark),
              width: 1,
            ),
          ),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 14,
            height: 14,
            color: value ? accent : MonolithTheme.mutedText(isDark),
          ),
        ),
      ),
    );
  }
}

