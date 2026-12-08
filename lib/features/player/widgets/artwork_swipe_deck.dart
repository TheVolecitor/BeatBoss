import 'package:flutter/material.dart';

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
  double _animFrom = 0.0;
  double _animTo = 0.0;
  bool _isAnimating = false;
  int _pendingEntryDir = 0; // +1 = slide in from right, -1 = slide in from left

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
      final width = context.size?.width ?? 320.0;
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

  void _onDragUpdate(DragUpdateDetails details) {
    if (_isAnimating) return;
    setState(() {
      _dragDx += details.delta.dx;
    });
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_isAnimating) return;
    final width = context.size?.width ?? 320.0;
    final velocity = details.primaryVelocity ?? 0.0;
    final threshold = width * 0.22;

    if (_dragDx < -threshold || velocity < -340) {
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
    } else if (_dragDx > threshold || velocity > 340) {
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
    final width = (context.size?.width ?? 320.0).clamp(160.0, 600.0);
    final progress = (_dragDx.abs() / width).clamp(0.0, 1.0);
    final opacity = (1.0 - progress * 0.45).clamp(0.0, 1.0);
    final scale = (1.0 - progress * 0.06).clamp(0.92, 1.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: () => _animateTo(from: _dragDx, to: 0.0),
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

class _PlayerSwipeDismissWrapperState extends State<PlayerSwipeDismissWrapper> {
  double _dragDy = 0.0;
  bool _pastThreshold = false;
  static const double _minThreshold = 34.0;

  @override
  Widget build(BuildContext context) {
    final activeOffset = _pastThreshold ? (_dragDy - _minThreshold) : 0.0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragUpdate: (d) {
        if (d.delta.dy < 0 && _dragDy <= 0) return;
        setState(() {
          _dragDy = (_dragDy + d.delta.dy).clamp(0.0, 400.0);
          if (_dragDy >= _minThreshold) {
            _pastThreshold = true;
          }
        });
      },
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0.0;
        if (_dragDy > 95.0 || v > 480.0) {
          widget.onDismiss();
        } else {
          setState(() {
            _dragDy = 0.0;
            _pastThreshold = false;
          });
        }
      },
      onVerticalDragCancel: () {
        setState(() {
          _dragDy = 0.0;
          _pastThreshold = false;
        });
      },
      child: AnimatedContainer(
        duration: _dragDy == 0.0
            ? const Duration(milliseconds: 200)
            : Duration.zero,
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, activeOffset, 0),
        child: widget.child,
      ),
    );
  }
}

