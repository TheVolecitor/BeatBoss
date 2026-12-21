import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/mornye_theme.dart';
import '../shared/tv_focus_style.dart';

/// D-pad-navigable On-Screen Keyboard for TV / 10-foot leanback Search mode.
///
/// Supports QWERTY and NUM/Symbols (`123`) modes with `Space`, `Backspace`,
/// `Clear`, and `Search/Submit` action keys, styled for all 5 BeatBoss themes.
class TvOskKeyboard extends StatefulWidget {
  final ValueChanged<String> onKeyTap;
  final VoidCallback onBackspace;
  final VoidCallback onClear;
  final VoidCallback onSubmit;
  final bool isDark;
  final AppUiStyle uiStyle;
  final FocusNode? firstKeyFocusNode;

  const TvOskKeyboard({
    super.key,
    required this.onKeyTap,
    required this.onBackspace,
    required this.onClear,
    required this.onSubmit,
    required this.isDark,
    required this.uiStyle,
    this.firstKeyFocusNode,
  });

  @override
  State<TvOskKeyboard> createState() => _TvOskKeyboardState();
}

class _TvOskKeyboardState extends State<TvOskKeyboard> {
  bool _symbolsMode = false;

  static const List<List<String>> _qwertyRows = [
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
  ];
  static const List<String> _qwertyLastRow = [
    'z',
    'x',
    'c',
    'v',
    'b',
    'n',
    'm',
  ];

  static const List<List<String>> _symbolRows = [
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['-', '/', ':', ';', '(', ')', '\$', '&', '@', '"'],
  ];
  static const List<String> _symbolLastRow = [
    '.',
    ',',
    '?',
    '!',
    '\'',
    '#',
    '%',
    '*',
  ];

  String? get _fontFamily => switch (widget.uiStyle) {
        AppUiStyle.mornye => 'Google Sans Flex',
        AppUiStyle.monolith => 'LexendDeca',
        AppUiStyle.aurora => 'LexendDeca',
        AppUiStyle.liquid => 'Google Sans Flex',
        AppUiStyle.beatboss => null,
      };

  double get _panelRadius => switch (widget.uiStyle) {
        AppUiStyle.monolith => 0.0,
        AppUiStyle.aurora => 20.0,
        AppUiStyle.liquid => 18.0,
        AppUiStyle.mornye => 14.0,
        AppUiStyle.beatboss => 14.0,
      };

  double get _keyRadius => switch (widget.uiStyle) {
        AppUiStyle.monolith => 0.0,
        AppUiStyle.aurora => 12.0,
        AppUiStyle.liquid => 12.0,
        AppUiStyle.mornye => 10.0,
        AppUiStyle.beatboss => 10.0,
      };

  BoxDecoration _panelDecoration(ColorScheme scheme) {
    final isDark = widget.isDark;
    return switch (widget.uiStyle) {
      AppUiStyle.monolith => BoxDecoration(
          color: isDark ? const Color(0xFF060606) : const Color(0xFFFAFAFA),
          borderRadius: BorderRadius.circular(_panelRadius),
          border: Border.all(
            color: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFD0D0D0),
            width: 1.0,
          ),
        ),
      AppUiStyle.liquid => BoxDecoration(
          borderRadius: BorderRadius.circular(_panelRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    Colors.white.withValues(alpha: 0.075),
                    Colors.white.withValues(alpha: 0.03),
                  ]
                : [
                    Colors.white.withValues(alpha: 0.78),
                    Colors.white.withValues(alpha: 0.56),
                  ],
          ),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.75),
            width: 0.8,
          ),
        ),
      AppUiStyle.mornye => BoxDecoration(
          color: MornyeTheme.cardBackground(isDark),
          borderRadius: BorderRadius.circular(_panelRadius),
          border: Border.all(
            color: MornyeTheme.hairlineBorder(isDark),
            width: 0.6,
          ),
        ),
      AppUiStyle.aurora => BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(_panelRadius),
        ),
      AppUiStyle.beatboss => BoxDecoration(
          color: isDark
              ? AppTheme.darkCard.withValues(alpha: 0.85)
              : AppTheme.lightCard,
          borderRadius: BorderRadius.circular(_panelRadius),
          border: Border.all(
            color: isDark ? Colors.white10 : Colors.black12,
            width: 0.8,
          ),
        ),
    };
  }

  Color _keyBg(ColorScheme scheme, {bool isAction = false, bool isPrimary = false}) {
    final isDark = widget.isDark;
    if (isPrimary) return scheme.primary;
    return switch (widget.uiStyle) {
      AppUiStyle.monolith => isAction
          ? (isDark ? const Color(0xFF161616) : const Color(0xFFE5E5E5))
          : (isDark ? const Color(0xFF0E0E0E) : Colors.white),
      AppUiStyle.liquid => isAction
          ? (isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.09))
          : (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.72)),
      AppUiStyle.mornye => isAction
          ? (isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.10))
          : MornyeTheme.controlFill(isDark),
      AppUiStyle.aurora => isAction
          ? scheme.secondaryContainer.withValues(alpha: isDark ? 0.55 : 0.85)
          : scheme.surfaceContainerHighest.withValues(alpha: isDark ? 0.75 : 0.9),
      AppUiStyle.beatboss => isAction
          ? (isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.09))
          : (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.045)),
    };
  }

  Border? _keyBorder({bool isPrimary = false}) {
    final isDark = widget.isDark;
    if (isPrimary) return null;
    return switch (widget.uiStyle) {
      AppUiStyle.monolith => Border.all(
          color: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFD0D0D0),
          width: 0.8,
        ),
      AppUiStyle.liquid => Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.08),
          width: 0.7,
        ),
      AppUiStyle.mornye => Border.all(
          color: MornyeTheme.hairlineBorder(isDark),
          width: 0.5,
        ),
      AppUiStyle.beatboss => Border.all(
          color: isDark ? Colors.white10 : Colors.black12,
          width: 0.5,
        ),
      AppUiStyle.aurora => null,
    };
  }

  Color _primaryFg(ColorScheme scheme) =>
      ThemeData.estimateBrightnessForColor(scheme.primary) == Brightness.dark
          ? Colors.white
          : Colors.black;

  Widget _buildKey({
    required ColorScheme scheme,
    required Widget child,
    required VoidCallback onTap,
    int flex = 10,
    bool isAction = false,
    bool isPrimary = false,
    FocusNode? focusNode,
    double height = 44,
  }) {
    final radius = _keyRadius;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: TvFocusable(
          focusNode: focusNode,
          radius: radius,
          showBorder: true,
          onActivate: onTap,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: _keyBg(scheme, isAction: isAction, isPrimary: isPrimary),
              borderRadius: BorderRadius.circular(radius),
              border: _keyBorder(isPrimary: isPrimary),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(radius),
                onTap: onTap,
                child: Center(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = widget.isDark ? Colors.white : Colors.black;
    final actionFg = widget.isDark ? Colors.white70 : Colors.black87;
    final primaryFg = _primaryFg(scheme);

    final mainRows = _symbolsMode ? _symbolRows : _qwertyRows;
    final lastRow = _symbolsMode ? _symbolLastRow : _qwertyLastRow;

    final backspaceIcon = switch (widget.uiStyle) {
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.delete_left,
      _ => Icons.backspace_outlined,
    };
    final searchIcon = switch (widget.uiStyle) {
      AppUiStyle.aurora => Broken.search_normal_1,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.search,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.search_rounded,
    };

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: _panelDecoration(scheme),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < mainRows.length; r++)
            Row(
              children: [
                if (!_symbolsMode && r == 1) const Spacer(flex: 4),
                for (var c = 0; c < mainRows[r].length; c++)
                  _buildKey(
                    scheme: scheme,
                    focusNode:
                        (r == 0 && c == 0) ? widget.firstKeyFocusNode : null,
                    onTap: () => widget.onKeyTap(mainRows[r][c]),
                    child: Text(
                      mainRows[r][c].toUpperCase(),
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                if (!_symbolsMode && r == 1) const Spacer(flex: 4),
              ],
            ),
          Row(
            children: [
              for (final ch in lastRow)
                _buildKey(
                  scheme: scheme,
                  onTap: () => widget.onKeyTap(ch),
                  child: Text(
                    ch.toUpperCase(),
                    style: TextStyle(
                      fontFamily: _fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              _buildKey(
                scheme: scheme,
                flex: 18,
                isAction: true,
                onTap: widget.onBackspace,
                child: Icon(backspaceIcon, size: 18, color: actionFg),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              _buildKey(
                scheme: scheme,
                flex: 16,
                isAction: true,
                onTap: () => setState(() => _symbolsMode = !_symbolsMode),
                child: Text(
                  _symbolsMode ? 'ABC' : '123',
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: widget.uiStyle == AppUiStyle.monolith ? 0.8 : 0,
                    color: actionFg,
                  ),
                ),
              ),
              _buildKey(
                scheme: scheme,
                flex: 36,
                isAction: true,
                onTap: () => widget.onKeyTap(' '),
                child: Text(
                  widget.uiStyle == AppUiStyle.monolith ? 'SPACE' : 'Space',
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: widget.uiStyle == AppUiStyle.monolith ? 0.8 : 0,
                    color: actionFg,
                  ),
                ),
              ),
              _buildKey(
                scheme: scheme,
                flex: 18,
                isAction: true,
                onTap: widget.onClear,
                child: Text(
                  widget.uiStyle == AppUiStyle.monolith ? 'CLEAR' : 'Clear',
                  style: TextStyle(
                    fontFamily: _fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: widget.uiStyle == AppUiStyle.monolith ? 0.6 : 0,
                    color: actionFg,
                  ),
                ),
              ),
              _buildKey(
                scheme: scheme,
                flex: 24,
                isPrimary: true,
                onTap: widget.onSubmit,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(searchIcon, size: 15, color: primaryFg),
                    const SizedBox(width: 5),
                    Text(
                      widget.uiStyle == AppUiStyle.monolith
                          ? 'SEARCH'
                          : 'Search',
                      style: TextStyle(
                        fontFamily: _fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing:
                            widget.uiStyle == AppUiStyle.monolith ? 0.6 : 0,
                        color: primaryFg,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
