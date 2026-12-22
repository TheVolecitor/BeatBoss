import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/device_spec.dart';
import '../player/desktop_fullscreen_player.dart';
import '../tv/tv_top_nav_bar.dart';
import 'tv_focus_style.dart';

/// Single unified focus border overlay for TV mode ([DeviceSpec.isTv]).
///
/// - Smoothly glides between targets with `AnimatedPositioned` + `AnimatedContainer`
///   and fades in/out when focus appears or clears.
/// - Skips any node already wrapped in [TvFocusable] (zero double borders).
/// - Skips `FocusScopeNode`s, oversized containers, sliders, and tiny icons.
class TvFocusReticleOverlay extends StatefulWidget {
  final Widget child;

  const TvFocusReticleOverlay({super.key, required this.child});

  @override
  State<TvFocusReticleOverlay> createState() => _TvFocusReticleOverlayState();
}

class _TvFocusReticleOverlayState extends State<TvFocusReticleOverlay> {
  static const Duration _animDuration = Duration(milliseconds: 160);
  static const Duration _fadeOutDuration = Duration(milliseconds: 120);

  Rect? _focusRect;
  BorderRadius? _focusRadius;
  bool _visible = false;
  bool _glide = false;
  bool _isTextField = false;
  bool _isButton = false;
  bool _isCircular = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_scheduleUpdate);
    _scheduleUpdate();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_scheduleUpdate);
    super.dispose();
  }

  void _scheduleUpdate() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _onFocusChanged();
    });
  }

  bool _isInsideTvFocusable(FocusNode node) {
    FocusNode? cur = node;
    while (cur != null) {
      if (cur.debugLabel == TvFocusable.focusDebugLabel) return true;
      cur = cur.parent;
    }
    return false;
  }

  void _hideReticle() {
    if (_visible) {
      setState(() => _visible = false);
    }
  }

  bool _isButtonControl(BuildContext ctx) {
    final w = ctx.widget;
    if (w is IconButton ||
        w is BackButton ||
        w is CloseButton ||
        w is TextButton ||
        w is ElevatedButton ||
        w is FilledButton ||
        w is OutlinedButton ||
        w is ButtonStyleButton ||
        w is FloatingActionButton ||
        w is PopupMenuButton ||
        w is DropdownButton ||
        w is Switch ||
        w is Checkbox ||
        w is Radio ||
        w is ChoiceChip ||
        w is FilterChip ||
        w is ActionChip ||
        w is Chip ||
        w is GlassIconButton ||
        w is GlassButton) {
      return true;
    }
    return ctx.findAncestorWidgetOfExactType<IconButton>() != null ||
        ctx.findAncestorWidgetOfExactType<BackButton>() != null ||
        ctx.findAncestorWidgetOfExactType<CloseButton>() != null ||
        ctx.findAncestorWidgetOfExactType<TextButton>() != null ||
        ctx.findAncestorWidgetOfExactType<ElevatedButton>() != null ||
        ctx.findAncestorWidgetOfExactType<FilledButton>() != null ||
        ctx.findAncestorWidgetOfExactType<OutlinedButton>() != null ||
        ctx.findAncestorWidgetOfExactType<PopupMenuButton>() != null ||
        ctx.findAncestorWidgetOfExactType<DropdownButton>() != null ||
        ctx.findAncestorWidgetOfExactType<GlassIconButton>() != null ||
        ctx.findAncestorWidgetOfExactType<GlassButton>() != null;
  }

  Rect? _resolveTileRect(BuildContext ctx) {
    // When a ListTile or GlassListTile hosts an internal Focus/InkWell whose
    // RenderBox is inset or overflows, snap the reticle to the outer tile box.
    Rect? boxRectFor(Element? el) {
      final ro = el?.renderObject;
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        return ro.localToGlobal(Offset.zero) & ro.size;
      }
      return null;
    }

    final glassTile = ctx.findAncestorWidgetOfExactType<GlassListTile>();
    if (glassTile != null) {
      Element? found;
      ctx.visitAncestorElements((el) {
        if (el.widget == glassTile) {
          found = el;
          return false;
        }
        return true;
      });
      final r = boxRectFor(found);
      if (r != null) return r;
    }
    return null;
  }

  BorderRadius? _detectBorderRadius(BuildContext ctx, AppUiStyle style) {
    if (style == AppUiStyle.monolith) return BorderRadius.zero;
    final w = ctx.widget;
    if (w is InkWell && w.borderRadius != null) return w.borderRadius;
    if (w is Material && w.borderRadius is BorderRadius) {
      return w.borderRadius as BorderRadius;
    }
    if (w is ClipRRect && w.borderRadius is BorderRadius) {
      return w.borderRadius as BorderRadius;
    }
    if (w is DecoratedBox) {
      final dec = w.decoration;
      if (dec is BoxDecoration && dec.borderRadius is BorderRadius) {
        return dec.borderRadius as BorderRadius;
      }
    }
    // Look inside the immediate subtree too (e.g. a Material/Container/ClipRRect
    // rendered inside a FocusableActionDetector/InkWell) for the true corner radius.
    final foundRadius = _findRadiusInSubtree(ctx, 0);
    if (foundRadius != null) return foundRadius;
    // Check immediate ancestor InkWell or Card.
    final inkWell = ctx.findAncestorWidgetOfExactType<InkWell>();
    if (inkWell?.borderRadius != null) return inkWell!.borderRadius;
    final card = ctx.findAncestorWidgetOfExactType<Card>();
    if (card?.shape is RoundedRectangleBorder) {
      final br = (card!.shape as RoundedRectangleBorder).borderRadius;
      if (br is BorderRadius) return br;
    }
    // Inside a grouped settings section, keep corners matching gently.
    if (ctx.findAncestorWidgetOfExactType<ListTile>() != null) {
      return BorderRadius.circular(8.0);
    }
    return null;
  }

  BorderRadius? _findRadiusInSubtree(BuildContext ctx, int depth) {
    if (depth > 3) return null;
    BorderRadius? result;
    ctx.visitChildElements((child) {
      if (result != null) return;
      final w = child.widget;
      if (w is ClipRRect && w.borderRadius is BorderRadius) {
        result = w.borderRadius as BorderRadius;
        return;
      }
      if (w is Material && w.borderRadius is BorderRadius) {
        result = w.borderRadius as BorderRadius;
        return;
      }
      if (w is InkWell && w.borderRadius != null) {
        result = w.borderRadius;
        return;
      }
      if (w is DecoratedBox) {
        final dec = w.decoration;
        if (dec is BoxDecoration && dec.borderRadius is BorderRadius) {
          result = dec.borderRadius as BorderRadius;
          return;
        }
      }
      if (w is Container && w.decoration is BoxDecoration) {
        final dec = w.decoration as BoxDecoration;
        if (dec.borderRadius is BorderRadius) {
          result = dec.borderRadius as BorderRadius;
          return;
        }
      }
      result = _findRadiusInSubtree(child, depth + 1);
    });
    return result;
  }

  void _onFocusChanged() {
    if (!mounted) return;
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode || node.context == null) {
      _hideReticle();
      return;
    }

    final ctx = node.context!;
    // Never draw a second indicator on top of a TvFocusable widget, its children,
    // or anywhere inside the fullscreen player (which uses circular focus highlights).
    if (_isInsideTvFocusable(node) ||
        ctx.widget is TvFocusable ||
        ctx.findAncestorWidgetOfExactType<TvFocusable>() != null ||
        ctx.findAncestorWidgetOfExactType<TvTopNavBar>() != null ||
        ctx.findAncestorWidgetOfExactType<DesktopFullscreenPlayer>() != null) {
      _hideReticle();
      return;
    }

    final targetWidget = ctx.widget;
    final isEditable = targetWidget is EditableText;
    final isSlider = targetWidget is Slider ||
        ctx.findAncestorWidgetOfExactType<Slider>() != null;
    final style = context.read<SettingsService>().uiStyle;
    final screen = MediaQuery.maybeOf(context)?.size;
    var rect = _resolveTileRect(ctx) ?? node.rect;
    final overlayBox = context.findRenderObject() as RenderBox?;
    if (overlayBox != null && overlayBox.attached) {
      rect = Rect.fromPoints(
        overlayBox.globalToLocal(rect.topLeft),
        overlayBox.globalToLocal(rect.bottomRight),
      );
    }
    if (screen != null && rect.right > screen.width) {
      rect = Rect.fromLTRB(
        rect.left.clamp(0.0, screen.width),
        rect.top,
        screen.width,
        rect.bottom,
      );
    }

    final isContainer = screen != null &&
        (rect.height >= screen.height * 0.55 && rect.width >= 60 ||
            rect.width >= screen.width * 0.90 &&
                rect.height >= screen.height * 0.50);
    final isInvalid = rect.isEmpty || rect.width < 16 || rect.height < 16;

    if (isInvalid || isContainer || isSlider) {
      _hideReticle();
      return;
    }

    final isButton = !isEditable && _isButtonControl(ctx);
    final isGlassIcon = targetWidget is GlassIconButton ||
        ctx.findAncestorWidgetOfExactType<GlassIconButton>() != null;
    final isCircular = isGlassIcon ||
        (isButton &&
            ((rect.width - rect.height).abs() <= 12 &&
                rect.width <= 64 &&
                rect.height <= 64));
    // Hug the exact target bounds cleanly without poking outside or pinching corners.
    final nextRect = rect;
    final nextRadius = isButton
        ? BorderRadius.circular(isCircular ? 999.0 : 20.0)
        : (_detectBorderRadius(ctx, style) ??
            BorderRadius.circular(
              TvFocusStyle.radiusFor(style, fallback: 8.0),
            ));
    if (nextRect != _focusRect ||
        nextRadius != _focusRadius ||
        isEditable != _isTextField ||
        isButton != _isButton ||
        isCircular != _isCircular ||
        !_visible) {
      final shouldGlide = _visible && _focusRect != null;
      setState(() {
        _glide = shouldGlide;
        _focusRect = nextRect;
        _focusRadius = nextRadius;
        _isTextField = isEditable;
        _isButton = isButton;
        _isCircular = isCircular;
        _visible = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!DeviceSpec.isTv) return widget.child;

    final settings = context.watch<SettingsService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final accent = Theme.of(context).colorScheme.primary;
    final rect = _focusRect;
    final radius = _focusRadius ??
        BorderRadius.circular(TvFocusStyle.radiusFor(style, fallback: 8.0));
    final borderColor =
        TvFocusStyle.borderColorFor(style: style, isDark: isDark, accent: accent);
    final borderWidth = TvFocusStyle.borderWidthFor(style);

    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _scheduleUpdate();
        return false;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (rect != null)
            AnimatedPositioned(
              duration: _glide ? _animDuration : Duration.zero,
              curve: Curves.easeOutCubic,
              left: rect.left,
              top: rect.top,
              width: rect.width,
              height: rect.height,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _visible ? 1.0 : 0.0,
                  duration: _visible ? _animDuration : _fadeOutDuration,
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: _animDuration,
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: _isButton
                          ? (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.14)
                          : Colors.transparent,
                      shape: _isCircular ? BoxShape.circle : BoxShape.rectangle,
                      borderRadius: _isCircular
                          ? null
                          : (_isButton
                              ? radius
                              : (style == AppUiStyle.monolith
                                  ? BorderRadius.zero
                                  : radius)),
                      border: _isButton
                          ? null
                          : (_isTextField
                              ? Border(
                                  bottom: BorderSide(
                                      color: borderColor, width: 2.2),
                                )
                              : Border.all(
                                  color: borderColor,
                                  width: borderWidth,
                                )),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
