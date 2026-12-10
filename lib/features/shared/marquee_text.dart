import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';

/// Displays [text] on a single line, smoothly marquee-scrolling when it
/// overflows and [SettingsService.enableMarquee] is enabled: holds for 3s,
/// scrolls to the end, returns to start, and repeats.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final Duration pauseDuration;
  final double velocity;

  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    this.pauseDuration = const Duration(seconds: 3),
    this.velocity = 42.0,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this);
  int _runToken = 0;
  bool _isLooping = false;
  double _lastMaxExtent = 0;
  double? _cachedTextWidth;
  double? _cachedTextHeight;
  TextStyle? _cachedEffectiveStyle;
  TextScaler? _cachedTextScaler;
  TextDirection? _cachedTextDirection;

  @override
  void dispose() {
    _runToken++;
    _anim.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    final textChanged = oldWidget.text != widget.text;
    final metricsChanged =
        oldWidget.style?.fontSize != widget.style?.fontSize ||
            oldWidget.style?.fontFamily != widget.style?.fontFamily ||
            oldWidget.style?.fontWeight != widget.style?.fontWeight ||
            oldWidget.style?.letterSpacing != widget.style?.letterSpacing;
    if (textChanged || metricsChanged) {
      _runToken++;
      _lastMaxExtent = 0;
      _cachedTextWidth = null;
      _cachedTextHeight = null;
      _anim.stop();
      _anim.value = 0.0;
    }
  }

  void _scheduleLoop(double maxExtent) {
    if (!mounted || widget.velocity <= 0 || maxExtent <= 1.0) return;
    if (!TickerMode.of(context)) {
      _runToken++;
      _anim.stop();
      _anim.value = 0.0;
      return;
    }
    if ((maxExtent - _lastMaxExtent).abs() < 1.0 &&
        (_isLooping || _runToken > 0)) {
      return;
    }
    _lastMaxExtent = maxExtent;
    final token = ++_runToken;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && token == _runToken && !_isLooping) {
        _loop(token, maxExtent);
      }
    });
  }

  Future<void> _loop(int token, double maxExtent) async {
    if (_isLooping) return;
    _isLooping = true;
    try {
      while (mounted &&
          token == _runToken &&
          maxExtent > 1.0 &&
          TickerMode.of(context)) {
        await Future.delayed(widget.pauseDuration);
        if (!mounted || token != _runToken || !TickerMode.of(context)) return;

        final scrollMs =
            ((maxExtent / widget.velocity) * 1000).round().clamp(1200, 12000);
        _anim.duration = Duration(milliseconds: scrollMs);
        try {
          await _anim.forward(from: 0.0).orCancel;
        } on TickerCanceled {
          return;
        }
        if (!mounted || token != _runToken || !TickerMode.of(context)) return;

        await Future.delayed(const Duration(milliseconds: 1200));
        if (!mounted || token != _runToken || !TickerMode.of(context)) return;

        _anim.duration = const Duration(milliseconds: 450);
        try {
          await _anim.animateBack(0.0, curve: Curves.easeOut).orCancel;
        } on TickerCanceled {
          return;
        }
      }
    } finally {
      _isLooping = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    bool enabled = true;
    try {
      enabled = context.select<SettingsService, bool>((s) => s.enableMarquee);
    } catch (_) {
      // Allow usage in tests without SettingsService in the tree.
    }

    if (!enabled) {
      _runToken++;
      _lastMaxExtent = 0;
      _anim.stop();
      _anim.value = 0.0;
      return Text(
        widget.text,
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        if (!maxW.isFinite || maxW <= 0) {
          return Text(
            widget.text,
            style: widget.style,
            textAlign: widget.textAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }

        final effectiveStyle =
            DefaultTextStyle.of(context).style.merge(widget.style);
        final textDir = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);
        if (_cachedTextWidth == null ||
            _cachedTextHeight == null ||
            _cachedEffectiveStyle != effectiveStyle ||
            _cachedTextDirection != textDir ||
            _cachedTextScaler != textScaler) {
          final painter = TextPainter(
            text: TextSpan(text: widget.text, style: effectiveStyle),
            maxLines: 1,
            textDirection: textDir,
            textScaler: textScaler,
          )..layout();
          _cachedTextWidth = painter.width;
          _cachedTextHeight = painter.height;
          _cachedEffectiveStyle = effectiveStyle;
          _cachedTextDirection = textDir;
          _cachedTextScaler = textScaler;
        }

        final overflow = _cachedTextWidth! - maxW;
        if (overflow <= 2.0) {
          _runToken++;
          _lastMaxExtent = 0;
          _anim.stop();
          _anim.value = 0.0;
          return Text(
            widget.text,
            style: widget.style,
            textAlign: widget.textAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }

        final childWidth = _cachedTextWidth! + 8.0;
        final scrollExtent = childWidth - maxW;
        final endFraction = -scrollExtent / childWidth;
        _scheduleLoop(scrollExtent);
        return RepaintBoundary(
          child: SizedBox(
            width: maxW,
            height: _cachedTextHeight!,
            child: ClipRect(
              child: SlideTransition(
                position: _anim.drive(
                  Tween<Offset>(
                    begin: Offset.zero,
                    end: Offset(endFraction, 0),
                  ),
                ),
                child: OverflowBox(
                  minWidth: childWidth,
                  maxWidth: childWidth,
                  minHeight: _cachedTextHeight!,
                  maxHeight: _cachedTextHeight!,
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: childWidth,
                    height: _cachedTextHeight!,
                    child: Text(
                      widget.text,
                      style: widget.style,
                      maxLines: 1,
                      softWrap: false,
                    ),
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
