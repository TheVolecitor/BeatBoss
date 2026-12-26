import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// A [Curve] backed by a real [SpringSimulation], giving BeatBoss interruptible,
/// physics-based motion across routes, sheets, tabs, and micro-interactions.
class SpringCurve extends Curve {
  final SpringSimulation _sim;

  SpringCurve(SpringDescription description)
      : _sim = SpringSimulation(description, 0.0, 1.0, 0.0);

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _sim.x(t).clamp(0.0, 1.0);
  }
}

/// Shared spring curves, route transitions, and tactile micro-interaction widgets.
class FluidMotion {
  FluidMotion._();

  /// Gentle, expressive spring for fullscreen player, sheets, and hero cards.
  static final Curve springHero = SpringCurve(
    const SpringDescription(mass: 1.0, stiffness: 320.0, damping: 28.0),
  );

  /// Smooth, balanced spring for tab switches, page transitions, and panels.
  static final Curve springSoft = SpringCurve(
    const SpringDescription(mass: 1.0, stiffness: 380.0, damping: 32.0),
  );

  /// Crisp, tactile spring for button press-catch, icon morphs, and toggles.
  static final Curve springSnappy = SpringCurve(
    const SpringDescription(mass: 1.0, stiffness: 520.0, damping: 30.0),
  );

  /// Spring-driven modal route for opening fullscreen players smoothly.
  static PageRoute<T> fullscreenRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: springHero,
          reverseCurve: Curves.easeInCubic,
        );
        return RepaintBoundary(
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
              reverseCurve: Curves.easeIn,
            ),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.10),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.965, end: 1.0).animate(curved),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tactile GPU-composited press & hover scale wrapper (`Transform.scale`).
/// Adds zero layout cost and respects `MediaQuery.disableAnimationsOf`.
class FluidPressScale extends StatefulWidget {
  final Widget child;
  final double pressScale;
  final double hoverScale;
  final Duration duration;

  const FluidPressScale({
    super.key,
    required this.child,
    this.pressScale = 0.95,
    this.hoverScale = 1.0,
    this.duration = const Duration(milliseconds: 140),
  });

  @override
  State<FluidPressScale> createState() => _FluidPressScaleState();
}

class _FluidPressScaleState extends State<FluidPressScale> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final targetScale =
        _pressed ? widget.pressScale : (_hovered ? widget.hoverScale : 1.0);
    return MouseRegion(
      onEnter: widget.hoverScale != 1.0
          ? (_) {
              if (!_hovered) setState(() => _hovered = true);
            }
          : null,
      onExit: widget.hoverScale != 1.0
          ? (_) {
              if (_hovered) setState(() => _hovered = false);
            }
          : null,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!_pressed) setState(() => _pressed = true);
        },
        onPointerUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        child: AnimatedScale(
          scale: targetScale,
          duration: widget.duration,
          curve: _pressed ? Curves.easeOutCubic : FluidMotion.springSnappy,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Smooth scale + fade switcher for Play/Pause, Shuffle, Repeat, and Favourite icons.
class FluidIconSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const FluidIconSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 180),
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: FluidMotion.springSnappy,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (c, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
          child: c,
        ),
      ),
      child: child,
    );
  }
}

