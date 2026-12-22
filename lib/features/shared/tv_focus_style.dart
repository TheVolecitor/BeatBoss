import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/device_spec.dart';

/// Shared theme-aware TV / D-pad focus styling across all 5 BeatBoss themes.
class TvFocusStyle {
  TvFocusStyle._();

  static double radiusFor(AppUiStyle style, {double fallback = 10}) =>
      switch (style) {
        AppUiStyle.monolith => 0.0,
        AppUiStyle.aurora => 12.0,
        AppUiStyle.liquid => 14.0,
        AppUiStyle.mornye => 10.0,
        AppUiStyle.beatboss => fallback,
      };

  static Color borderColorFor({
    required AppUiStyle style,
    required bool isDark,
    required Color accent,
  }) =>
      switch (style) {
        AppUiStyle.liquid =>
          (isDark ? Colors.white : accent).withValues(alpha: 0.60),
        AppUiStyle.monolith => accent.withValues(alpha: 0.80),
        AppUiStyle.aurora ||
        AppUiStyle.mornye ||
        AppUiStyle.beatboss =>
          accent.withValues(alpha: 0.68),
      };

  static double borderWidthFor(AppUiStyle style) => switch (style) {
        AppUiStyle.monolith => 1.5,
        AppUiStyle.aurora ||
        AppUiStyle.beatboss ||
        AppUiStyle.liquid ||
        AppUiStyle.mornye =>
          1.2,
      };

  static BoxDecoration? decoration({
    required AppUiStyle style,
    required bool isDark,
    required Color accent,
    required bool focused,
    double radius = 12,
  }) {
    if (!focused) return null;
    final r = BorderRadius.circular(radiusFor(style, fallback: radius));
    return BoxDecoration(
      borderRadius: r,
      border: Border.all(
        color: borderColorFor(style: style, isDark: isDark, accent: accent),
        width: borderWidthFor(style),
      ),
    );
  }
}

/// Wraps an interactive widget for D-pad/arrow-key focus in TV mode.
///
/// - When [showBorder] is `true` (cards/tiles), shows a clean single animated border.
/// - When [showBorder] is `false` (player controls / nav pills), uses a subtle
///   animated scale-up with no colored fill and no whitish aura.
class TvFocusable extends StatefulWidget {
  static const String focusDebugLabel = 'tv_focusable';

  final Widget child;
  final VoidCallback? onActivate;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onFocusChanged;
  final double radius;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool showBorder;

  const TvFocusable({
    super.key,
    required this.child,
    this.onActivate,
    this.onLongPress,
    this.onFocusChanged,
    this.radius = 12,
    this.autofocus = false,
    this.focusNode,
    this.showBorder = true,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  static const Duration _animDuration = Duration(milliseconds: 160);
  static const Duration _scrollDuration = Duration(milliseconds: 180);
  static const Duration _holdDuration = Duration(milliseconds: 500);

  FocusNode? _ownedNode;
  bool _focused = false;
  Timer? _holdTimer;
  bool _longPressFired = false;
  LogicalKeyboardKey? _pressedKey;

  FocusNode get _effectiveNode {
    if (widget.focusNode != null) {
      widget.focusNode!.debugLabel = TvFocusable.focusDebugLabel;
      return widget.focusNode!;
    }
    return _ownedNode ??= FocusNode(debugLabel: TvFocusable.focusDebugLabel);
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _longPressFired = false;
    _pressedKey = null;
  }

  static bool _isActivateKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.space ||
      key == LogicalKeyboardKey.gameButtonA;

  KeyEventResult _handleHoldKeyEvent(FocusNode _, KeyEvent event) {
    if (widget.onLongPress == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (!_isActivateKey(key)) return KeyEventResult.ignored;

    if (event is KeyDownEvent) {
      _cancelHold();
      _pressedKey = key;
      _holdTimer = Timer(_holdDuration, () {
        if (!mounted) return;
        _longPressFired = true;
        widget.onLongPress?.call();
      });
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent && _pressedKey == key) {
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent && _pressedKey == key) {
      final alreadyFired = _longPressFired;
      _cancelHold();
      if (!alreadyFired) {
        widget.onActivate?.call();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _cancelHold();
    _ownedNode?.dispose();
    super.dispose();
  }

  bool _isCircularChild(Widget w) {
    if (w is IconButton || w is GlassIconButton) return true;
    if (w is DecoratedBox && w.decoration is BoxDecoration) {
      if ((w.decoration as BoxDecoration).shape == BoxShape.circle) return true;
    }
    if (w is Container && w.decoration is BoxDecoration) {
      if ((w.decoration as BoxDecoration).shape == BoxShape.circle) return true;
    }
    if (w is Material && w.shape is CircleBorder) return true;
    if (w is FilledButton && w.style?.shape?.resolve({}) is CircleBorder) {
      return true;
    }
    if (w is GestureDetector && w.child != null) {
      return _isCircularChild(w.child!);
    }
    if (w is InkWell && w.child != null) return _isCircularChild(w.child!);
    if (w is Material && w.child != null) return _isCircularChild(w.child!);
    if (w is Tooltip && w.child != null) return _isCircularChild(w.child!);
    if (w is Padding && w.child != null) return _isCircularChild(w.child!);
    if (w is ExcludeFocus) return _isCircularChild(w.child);
    return false;
  }

  void _handleFocusActive(bool focused) {
    if (!focused) _cancelHold();
    if (_focused != focused) {
      setState(() => _focused = focused);
      widget.onFocusChanged?.call(focused);
    }
    if (focused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused && Scrollable.maybeOf(context) != null) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.4,
            duration: _scrollDuration,
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!DeviceSpec.isTv) return widget.child;

    final settings = context.watch<SettingsService>();
    final accent = Theme.of(context).colorScheme.primary;
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final borderRadius =
        BorderRadius.circular(TvFocusStyle.radiusFor(style, fallback: widget.radius));
    final borderColor =
        TvFocusStyle.borderColorFor(style: style, isDark: isDark, accent: accent);
    final borderWidth = TvFocusStyle.borderWidthFor(style);

    return FocusableActionDetector(
      focusNode: _effectiveNode,
      autofocus: widget.autofocus,
      onFocusChange: _handleFocusActive,
      onShowFocusHighlight: (focused) {
        if (focused || !_effectiveNode.hasFocus) {
          _handleFocusActive(focused);
        }
      },
      shortcuts: widget.onLongPress != null
          ? const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.contextMenu):
                  _TvContextMenuIntent(),
            }
          : const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.contextMenu):
                  _TvContextMenuIntent(),
            },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          },
        ),
        _TvContextMenuIntent: CallbackAction<_TvContextMenuIntent>(
          onInvoke: (_) {
            widget.onLongPress?.call();
            return null;
          },
        ),
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleHoldKeyEvent,
        child: AnimatedScale(
        // Avoid scaling bordered full-width rows past their ListView/SliverList clip bounds.
        scale: _focused ? (widget.showBorder ? 1.0 : 1.03) : 1.0,
        duration: _animDuration,
        curve: Curves.easeOutCubic,
        child: widget.showBorder
            ? AnimatedContainer(
                duration: _animDuration,
                curve: Curves.easeOutCubic,
                foregroundDecoration: BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(
                    color: _focused
                        ? borderColor
                        : borderColor.withValues(alpha: 0.0),
                    width: borderWidth,
                  ),
                ),
                child: widget.child,
              )
            : AnimatedContainer(
                duration: _animDuration,
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  shape: _isCircularChild(widget.child)
                      ? BoxShape.circle
                      : BoxShape.rectangle,
                  borderRadius: _isCircularChild(widget.child)
                      ? null
                      : BorderRadius.circular(widget.radius),
                  color: _focused
                      ? (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.14)
                      : Colors.transparent,
                ),
                // Prevent inner IconButton/InkWell from creating a second focus stop/ring.
                child: ExcludeFocus(child: widget.child),
              ),
        ),
      ),
    );
  }
}

class _TvContextMenuIntent extends Intent {
  const _TvContextMenuIntent();
}

/// Wraps any seekbar (`Slider` or custom painter) for TV / D-pad navigation.
///
/// - `ExcludeFocus` keeps internal `Slider` shortcuts from leaking `+1`/`-1`
///   ticks on `ArrowUp`/`ArrowDown`.
/// - `ArrowLeft` / `ArrowRight` invoke [onStepLeft] / [onStepRight] (±10s).
/// - Displays a subtle `◀ -10s · SEEK · +10s ▶` marker below when focused
///   with zero box border.
class TvSeekBarWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onStepLeft;
  final VoidCallback onStepRight;
  final Color? accentColor;
  final String label;

  const TvSeekBarWrapper({
    super.key,
    required this.child,
    required this.onStepLeft,
    required this.onStepRight,
    this.accentColor,
    this.label = '◀ -10s  ·  SEEK  ·  +10s ▶',
  });

  @override
  State<TvSeekBarWrapper> createState() => _TvSeekBarWrapperState();
}

class _TvSeekBarWrapperState extends State<TvSeekBarWrapper> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    if (!DeviceSpec.isTv) return widget.child;
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    return Focus(
      debugLabel: TvFocusable.focusDebugLabel,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          widget.onStepLeft();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onStepRight();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedScale(
            scale: _focused ? 1.02 : 1.0,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: ExcludeFocus(child: widget.child),
          ),
          AnimatedOpacity(
            opacity: _focused ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 140),
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
