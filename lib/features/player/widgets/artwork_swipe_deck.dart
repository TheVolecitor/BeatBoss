import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Wraps player cover art with horizontal left/right swipe gestures that
/// physically track the finger and slide the artwork off/on screen when
/// skipping to the next or previous track.
class ArtworkSwipeDeck extends StatefulWidget {
  final String trackKey;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Widget child;

  const ArtworkSwipeDeck({
    super.key,
    required this.trackKey,
    required this.onNext,
    required this.onPrevious,
    required this.child,
  });

  @override
  State<ArtworkSwipeDeck> createState() => _ArtworkSwipeDeckState();
}

class _ArtworkSwipeDeckState extends State<ArtworkSwipeDeck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _dragDx = 0.0;
  double _pointerDx = 0.0;
  double _pointerDy = 0.0;
  bool _lockedHorizontal = false;
  bool _aborted = false;
  double _animFrom = 0.0;
  double _animTo = 0.0;
  bool _isAnimating = false;
  int _pendingEntryDir = 0; // +1 = slide in from right, -1 = slide in from left
  double _lastWidth = 320.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (!mounted) return;
        setState(() {
          final t = Curves.easeOutCubic.transform(_controller.value);
          _dragDx = _animFrom + (_animTo - _animFrom) * t;
        });
      });
  }

  @override
  void didUpdateWidget(ArtworkSwipeDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackKey != oldWidget.trackKey && _pendingEntryDir != 0) {
      final width = _lastWidth;
      final dir = _pendingEntryDir;
      _pendingEntryDir = 0;
      _animateTo(from: dir * width, to: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _animateTo({
    required double from,
    required double to,
    int durationMs = 220,
  }) async {
    _isAnimating = true;
    _animFrom = from;
    _animTo = to;
    _controller.duration = Duration(milliseconds: durationMs);
    await _controller.forward(from: 0.0);
    _isAnimating = false;
  }

  void _onDragStart(DragStartDetails details) {
    if (_isAnimating) return;
    _aborted = false;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_isAnimating || _aborted) return;
    // Require a genuinely horizontal angle (|dx| >= 1.6 * |dy|, <= ~32 deg)
    // before committing to horizontal artwork sliding.
    if (!_lockedHorizontal) {
      if (_pointerDy.abs() * 1.6 > _pointerDx.abs() &&
          (_pointerDx.abs() + _pointerDy.abs()) > 12.0) {
        _aborted = true;
        if (_dragDx != 0.0) {
          _animateTo(from: _dragDx, to: 0.0, durationMs: 140);
        }
        return;
      }
      if (_pointerDx.abs() >= 18.0 &&
          _pointerDx.abs() >= _pointerDy.abs() * 1.6) {
        _lockedHorizontal = true;
      }
    }
    setState(() {
      _dragDx += details.delta.dx;
    });
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_isAnimating) return;
    if (_aborted ||
        (_pointerDy.abs() * 1.5 > _pointerDx.abs() && !_lockedHorizontal)) {
      _lockedHorizontal = false;
      _aborted = false;
      await _animateTo(from: _dragDx, to: 0.0, durationMs: 160);
      return;
    }
    final width = context.size?.width ?? 320.0;
    final velocity = details.primaryVelocity ?? 0.0;
    final threshold = width * 0.28;
    _lockedHorizontal = false;

    if (_dragDx < -threshold || (velocity < -420 && _dragDx < -16)) {
      // Swipe left -> next track
      await _animateTo(from: _dragDx, to: -width * 1.1, durationMs: 170);
      if (!mounted) return;
      _pendingEntryDir = 1;
      widget.onNext();
      // Safety reset if trackKey didn't change immediately
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (mounted && _pendingEntryDir != 0) {
          _pendingEntryDir = 0;
          _animateTo(from: width * 0.85, to: 0.0, durationMs: 210);
        }
      });
    } else if (_dragDx > threshold || (velocity > 420 && _dragDx > 16)) {
      // Swipe right -> previous track
      await _animateTo(from: _dragDx, to: width * 1.1, durationMs: 170);
      if (!mounted) return;
      _pendingEntryDir = -1;
      widget.onPrevious();
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (mounted && _pendingEntryDir != 0) {
          _pendingEntryDir = 0;
          _animateTo(from: -width * 0.85, to: 0.0, durationMs: 210);
        }
      });
    } else {
      await _animateTo(from: _dragDx, to: 0.0, durationMs: 200);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth =
            constraints.maxWidth.isFinite && constraints.maxWidth > 0
                ? constraints.maxWidth
                : _lastWidth;
        _lastWidth = rawWidth;
        final width = rawWidth.clamp(160.0, 600.0);
        final progress = (_dragDx.abs() / width).clamp(0.0, 1.0);
        final opacity = (1.0 - progress * 0.45).clamp(0.0, 1.0);
        final scale = (1.0 - progress * 0.06).clamp(0.92, 1.0);

        return Listener(
          onPointerDown: (_) {
            _pointerDx = 0.0;
            _pointerDy = 0.0;
            _lockedHorizontal = false;
            _aborted = false;
          },
          onPointerMove: (e) {
            _pointerDx += e.delta.dx;
            _pointerDy += e.delta.dy;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: _onDragStart,
            onHorizontalDragUpdate: _onDragUpdate,
            onHorizontalDragEnd: _onDragEnd,
            onHorizontalDragCancel: () {
              _lockedHorizontal = false;
              _aborted = false;
              _animateTo(from: _dragDx, to: 0.0);
            },
            child: ClipRect(
              child: Transform.translate(
                offset: Offset(_dragDx, 0),
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: opacity,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Wraps a fullscreen/modal player sheet so slow, short vertical drags don't
/// jitter or pan the sheet down; dismissal only begins after crossing a minimum
/// threshold (or a downward flick).
class PlayerSwipeDismissWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismiss;

  const PlayerSwipeDismissWrapper({
    super.key,
    required this.child,
    required this.onDismiss,
  });

  @override
  State<PlayerSwipeDismissWrapper> createState() =>
      _PlayerSwipeDismissWrapperState();
}

class _PlayerSwipeDismissWrapperState extends State<PlayerSwipeDismissWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _dragDy = 0.0;
  static const double _minThreshold = 12.0;

  static const SpringDescription _snapSpring = SpringDescription(
    mass: 1.0,
    stiffness: 480.0,
    damping: 36.0,
  );

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 0.0);
    _controller.addListener(() {
      _dragDy = _controller.value;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _snapBack(double velocityPxPerSec) {
    final sim = SpringSimulation(_snapSpring, _dragDy, 0.0, velocityPxPerSec);
    _controller.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) {
        if (_controller.isAnimating) {
          _controller.stop();
        }
      },
      onVerticalDragUpdate: (d) {
        if (d.delta.dy < 0 && _dragDy <= 0) return;
        final next = (_dragDy + d.delta.dy).clamp(0.0, 560.0);
        _controller.value = next;
      },
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0.0;
        if (_dragDy > 110.0 || v > 520.0) {
          widget.onDismiss();
        } else {
          _snapBack(v);
        }
      },
      onVerticalDragCancel: () => _snapBack(0.0),
      child: AnimatedBuilder(
        animation: _controller,
        child: RepaintBoundary(child: widget.child),
        builder: (context, child) {
          final active = (_controller.value - _minThreshold).clamp(0.0, 560.0);
          final progress = (active / 420.0).clamp(0.0, 1.0);
          final scale = 1.0 - progress * 0.04;
          return Transform.translate(
            offset: Offset(0, active),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topCenter,
              child: child,
            ),
          );
        },
      ),
    );
  }
}
