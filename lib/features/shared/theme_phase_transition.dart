import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';

enum PhaseWipeDirection {
  leftToRight('L → R'),
  diagonal('Diagonal'),
  rightToLeft('R → L');

  final String label;
  const PhaseWipeDirection(this.label);
}

/// Temporary debug overlay that captures the current UI into a texture,
/// switches the app theme underneath, and sweeps a glowing phase-transition
/// line across the screen so theme changes wipe smoothly for promo recordings.
///
/// Shortcuts (Desktop / Keyboard):
/// - `F9` : Toggle the floating Theme Switcher panel
/// - `1`–`5` : Wipe directly to BeatBoss / Aurora / Mornye / Monolith / Liquid
/// - `F8` : Hide/show panel without stopping auto-cycle
class ThemePhaseTransitionHost extends StatefulWidget {
  final Widget child;

  const ThemePhaseTransitionHost({super.key, required this.child});

  static ThemePhaseTransitionHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ThemePhaseTransitionHostState>();

  @override
  State<ThemePhaseTransitionHost> createState() =>
      ThemePhaseTransitionHostState();
}

class ThemePhaseTransitionHostState extends State<ThemePhaseTransitionHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _captureKey = GlobalKey();
  late final AnimationController _ctrl;

  ui.Image? _oldSnapshot;
  bool _panelVisible = false;
  bool _isTransitioning = false;
  bool _autoCycling = false;
  Timer? _autoTimer;

  Offset _panelPos = const Offset(24, 72);
  PhaseWipeDirection _direction = PhaseWipeDirection.diagonal;
  int _durationMs = 900;
  Color _lineColor = const Color(0xFF1DB954);

  static const _styles = <(AppUiStyle style, String label, Color accent)>[
    (AppUiStyle.beatboss, 'BeatBoss', Color(0xFF1DB954)),
    (AppUiStyle.aurora, 'Aurora', Color(0xFF7C4DFF)),
    (AppUiStyle.mornye, 'Mornye', Color(0xFF00BFA5)),
    (AppUiStyle.monolith, 'Monolith', Color(0xFFFFFFFF)),
    (AppUiStyle.liquid, 'Liquid', Color(0xFF38BDF8)),
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _durationMs),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _clearSnapshot();
        }
      });
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _autoTimer?.cancel();
    _ctrl.dispose();
    _oldSnapshot?.dispose();
    super.dispose();
  }

  void togglePanel() {
    setState(() => _panelVisible = !_panelVisible);
  }

  void openPanel() {
    if (!_panelVisible) setState(() => _panelVisible = true);
  }

  void _clearSnapshot() {
    _oldSnapshot?.dispose();
    _oldSnapshot = null;
    if (mounted) {
      setState(() => _isTransitioning = false);
    } else {
      _isTransitioning = false;
    }
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // Ignore when typing in a TextField
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.widget is EditableText) return false;

    if (event.logicalKey == LogicalKeyboardKey.f9) {
      togglePanel();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f8) {
      togglePanel();
      return true;
    }
    if (_panelVisible || HardwareKeyboard.instance.isControlPressed) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.digit1) {
        triggerThemeSwitch(AppUiStyle.beatboss);
        return true;
      } else if (key == LogicalKeyboardKey.digit2) {
        triggerThemeSwitch(AppUiStyle.aurora);
        return true;
      } else if (key == LogicalKeyboardKey.digit3) {
        triggerThemeSwitch(AppUiStyle.mornye);
        return true;
      } else if (key == LogicalKeyboardKey.digit4) {
        triggerThemeSwitch(AppUiStyle.monolith);
        return true;
      } else if (key == LogicalKeyboardKey.digit5) {
        triggerThemeSwitch(AppUiStyle.liquid);
        return true;
      }
    }
    return false;
  }

  Future<void> triggerThemeSwitch(
    AppUiStyle? newStyle, {
    bool? toggleDarkMode,
  }) async {
    if (_isTransitioning || !mounted) return;
    final settings = context.read<SettingsService>();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    final targetStyle = newStyle ?? settings.uiStyle;
    final targetDark =
        toggleDarkMode == true ? !settings.isDarkMode : settings.isDarkMode;

    if (targetStyle == settings.uiStyle && targetDark == settings.isDarkMode) {
      return;
    }

    // Ensure Liquid Glass shaders are initialized if switching into Liquid at runtime.
    if (targetStyle == AppUiStyle.liquid) {
      try {
        await LiquidGlassWidgets.initialize();
      } catch (_) {}
    }

    if (!mounted) return;

    // 1. Capture the current frame BEFORE changing theme
    ui.Image? captured;
    try {
      final boundary = _captureKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null && boundary.hasSize) {
        captured = await boundary.toImage(pixelRatio: dpr);
      }
    } catch (_) {}

    if (!mounted) {
      captured?.dispose();
      return;
    }

    if (captured == null) {
      await settings.setUiStyle(targetStyle);
      if (toggleDarkMode == true) {
        await settings.setTheme(targetDark ? 'dark' : 'light');
      }
      return;
    }

    final accent = _styles
        .firstWhere((e) => e.$1 == targetStyle, orElse: () => _styles.first)
        .$3;

    _oldSnapshot?.dispose();
    _oldSnapshot = captured;
    _lineColor = accent;
    _ctrl.duration = Duration(milliseconds: _durationMs);

    setState(() => _isTransitioning = true);

    // 2. Apply new theme underneath while old snapshot is pinned above
    await settings.setUiStyle(targetStyle);
    if (toggleDarkMode == true) {
      await settings.setTheme(targetDark ? 'dark' : 'light');
    }

    // Let one frame lay out the new theme underneath, then sweep the line
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _ctrl.forward(from: 0.0);
  }

  void _toggleAutoCycle() {
    if (_autoCycling) {
      _autoTimer?.cancel();
      _autoTimer = null;
      setState(() => _autoCycling = false);
      return;
    }
    setState(() => _autoCycling = true);
    void step() {
      if (!mounted || !_autoCycling) return;
      final cur = context.read<SettingsService>().uiStyle;
      final idx = AppUiStyle.values.indexOf(cur);
      final next = AppUiStyle.values[(idx + 1) % AppUiStyle.values.length];
      triggerThemeSwitch(next);
    }

    step();
    _autoTimer = Timer.periodic(
      Duration(milliseconds: _durationMs + 1400),
      (_) => step(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final size = MediaQuery.sizeOf(context);

    return Stack(
      children: [
        RepaintBoundary(
          key: _captureKey,
          child: widget.child,
        ),
        if (_isTransitioning && _oldSnapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) {
                  final t = Curves.easeInOutCubic.transform(_ctrl.value);
                  return CustomPaint(
                    painter: _PhaseWipePainter(
                      oldImage: _oldSnapshot!,
                      progress: t,
                      direction: _direction,
                      lineColor: _lineColor,
                    ),
                  );
                },
              ),
            ),
          ),
        if (_panelVisible)
          Positioned(
            left: _panelPos.dx.clamp(8.0, (size.width - 280).clamp(8.0, 9999)),
            top: _panelPos.dy.clamp(8.0, (size.height - 260).clamp(8.0, 9999)),
            child: _buildFloatingWindow(context, settings, size),
          ),
      ],
    );
  }

  Widget _buildFloatingWindow(
    BuildContext context,
    SettingsService settings,
    Size screenSize,
  ) {
    return Material(
      color: const Color(0xEE14161D),
      elevation: 16,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: 272,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white, fontSize: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Draggable title bar
              GestureDetector(
                onPanUpdate: (d) {
                  setState(() {
                    _panelPos = Offset(
                      (_panelPos.dx + d.delta.dx)
                          .clamp(8.0, (screenSize.width - 280).clamp(8.0, 9999)),
                      (_panelPos.dy + d.delta.dy)
                          .clamp(8.0, (screenSize.height - 260).clamp(8.0, 9999)),
                    );
                  });
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  color: Colors.white.withValues(alpha: 0.06),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome,
                          size: 15, color: Color(0xFF1DB954)),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'Theme Phase Demo (F9)',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close (F9)',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(Icons.close,
                            size: 16, color: Colors.white70),
                        onPressed: togglePanel,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < _styles.length; i++)
                          () {
                            final item = _styles[i];
                            final active = settings.uiStyle == item.$1;
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => triggerThemeSwitch(item.$1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: active
                                      ? item.$3.withValues(alpha: 0.25)
                                      : Colors.white.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: active
                                        ? item.$3
                                        : Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: Text(
                                  '${i + 1}. ${item.$2}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final dir in PhaseWipeDirection.values)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => setState(() => _direction = dir),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _direction == dir
                                        ? Colors.white.withValues(alpha: 0.2)
                                        : Colors.white.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    dir.label,
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('Speed',
                            style: TextStyle(
                                fontSize: 11, color: Colors.white70)),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2,
                              thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6),
                            ),
                            child: Slider(
                              value: _durationMs.toDouble(),
                              min: 400,
                              max: 1800,
                              divisions: 7,
                              onChanged: (v) =>
                                  setState(() => _durationMs = v.round()),
                            ),
                          ),
                        ),
                        Text('${(_durationMs / 1000).toStringAsFixed(1)}s',
                            style: const TextStyle(fontSize: 11)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                triggerThemeSwitch(null, toggleDarkMode: true),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.2)),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            icon: Icon(
                              settings.isDarkMode
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 15,
                            ),
                            label: Text(
                              settings.isDarkMode ? 'Light' : 'Dark',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _toggleAutoCycle,
                            style: FilledButton.styleFrom(
                              backgroundColor: _autoCycling
                                  ? Colors.redAccent
                                  : const Color(0xFF1DB954),
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            icon: Icon(
                              _autoCycling ? Icons.stop : Icons.play_arrow,
                              size: 15,
                            ),
                            label: Text(
                              _autoCycling ? 'Stop' : 'Auto Cycle',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Tip: Press F9 to hide panel, then 1–5 to wipe cleanly.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhaseWipePainter extends CustomPainter {
  final ui.Image oldImage;
  final double progress;
  final PhaseWipeDirection direction;
  final Color lineColor;

  _PhaseWipePainter({
    required this.oldImage,
    required this.progress,
    required this.direction,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final double slant = direction == PhaseWipeDirection.diagonal ? h * 0.22 : 0.0;
    final double sweepSpan = w + slant;

    final Offset lineTop;
    final Offset lineBottom;
    final Path oldRegion = Path();

    if (direction == PhaseWipeDirection.rightToLeft) {
      final x = w - progress * w;
      lineTop = Offset(x, 0);
      lineBottom = Offset(x, h);
      oldRegion
        ..moveTo(0, 0)
        ..lineTo(x, 0)
        ..lineTo(x, h)
        ..lineTo(0, h)
        ..close();
    } else {
      final topX = -slant + progress * (sweepSpan + slant);
      final botX = topX - slant;
      lineTop = Offset(topX, 0);
      lineBottom = Offset(botX, h);
      oldRegion
        ..moveTo(topX, 0)
        ..lineTo(w + slant, 0)
        ..lineTo(w + slant, h)
        ..lineTo(botX, h)
        ..close();
    }

    // Draw the OLD theme only in the un-wiped region
    canvas.save();
    canvas.clipPath(oldRegion);
    final src = Rect.fromLTWH(
        0, 0, oldImage.width.toDouble(), oldImage.height.toDouble());
    final dst = Rect.fromLTWH(0, 0, w, h);
    canvas.drawImageRect(oldImage, src, dst, Paint());
    canvas.restore();

    // Glowing phase-transition boundary line
    final glowPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.55)
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawLine(lineTop, lineBottom, glowPaint);

    final corePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(lineTop, lineBottom, corePaint);
  }

  @override
  bool shouldRepaint(covariant _PhaseWipePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.oldImage != oldImage ||
      oldDelegate.direction != direction ||
      oldDelegate.lineColor != lineColor;
}
