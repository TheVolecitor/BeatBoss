import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/addon_models.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../theme/monolith_theme.dart';
import 'device_spec.dart';
import 'platform_helper.dart';

class _ToastTheme {
  final AppUiStyle style;
  final bool isDark;
  final Color bg;
  final Color fg;
  final Color muted;
  final Color border;
  final double radius;
  final bool useBlur;

  const _ToastTheme({
    required this.style,
    required this.isDark,
    required this.bg,
    required this.fg,
    required this.muted,
    required this.border,
    required this.radius,
    this.useBlur = false,
  });

  factory _ToastTheme.of(BuildContext context, Color accent, bool isError) {
    AppUiStyle style = AppTheme.uiStyle;
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    try {
      final settings = context.read<SettingsService>();
      style = settings.uiStyle;
      isDark = settings.isDarkMode;
    } catch (_) {}
    final scheme = Theme.of(context).colorScheme;

    return switch (style) {
      AppUiStyle.monolith => _ToastTheme(
          style: style,
          isDark: isDark,
          bg: isDark ? const Color(0xFF0A0A0A) : Colors.white,
          fg: isDark ? Colors.white : Colors.black,
          muted: MonolithTheme.mutedText(isDark),
          border: isError ? Colors.redAccent : accent,
          radius: 0,
        ),
      AppUiStyle.liquid => _ToastTheme(
          style: style,
          isDark: isDark,
          bg: (isDark ? const Color(0xFF1A1A20) : Colors.white)
              .withValues(alpha: isDark ? 0.68 : 0.78),
          fg: isDark ? Colors.white : Colors.black,
          muted: isDark ? Colors.white70 : Colors.black54,
          border: isError
              ? Colors.redAccent.withValues(alpha: 0.55)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.22)
                  : Colors.black.withValues(alpha: 0.12)),
          radius: 18,
          useBlur: true,
        ),
      AppUiStyle.aurora => _ToastTheme(
          style: style,
          isDark: isDark,
          bg: scheme.surfaceContainerHigh,
          fg: scheme.onSurface,
          muted: scheme.onSurfaceVariant,
          border: accent.withValues(alpha: isError ? 0.6 : 0.35),
          radius: 20,
        ),
      AppUiStyle.mornye => _ToastTheme(
          style: style,
          isDark: isDark,
          bg: isDark ? const Color(0xFF19191D) : Colors.white,
          fg: isDark ? Colors.white : Colors.black87,
          muted: isDark ? Colors.white60 : Colors.black54,
          border: (isDark ? Colors.white : Colors.black)
              .withValues(alpha: isDark ? 0.10 : 0.08),
          radius: 14,
        ),
      AppUiStyle.beatboss => _ToastTheme(
          style: style,
          isDark: isDark,
          bg: isDark ? const Color(0xFF1A1A1D) : const Color(0xFFFAFAFA),
          fg: isDark ? Colors.white : Colors.black87,
          muted: isDark ? Colors.white70 : Colors.black54,
          border: accent.withValues(alpha: isError ? 0.65 : 0.45),
          radius: 12,
        ),
    };
  }
}

class _AnimatedToastShell extends StatefulWidget {
  final Duration duration;
  final VoidCallback onDismissed;
  final _ToastTheme theme;
  final Widget child;

  const _AnimatedToastShell({
    required this.duration,
    required this.onDismissed,
    required this.theme,
    required this.child,
  });

  @override
  State<_AnimatedToastShell> createState() => _AnimatedToastShellState();
}

class _AnimatedToastShellState extends State<_AnimatedToastShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 180),
  );
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _ctrl.forward();
    Future.delayed(widget.duration, _dismiss);
  }

  Future<void> _dismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    await _ctrl.reverse();
    widget.onDismissed();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final maxW = math.min(390.0, MediaQuery.of(context).size.width - 32);

    Widget surface = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(t.radius),
        border: Border.all(
          color: t.border,
          width: t.style == AppUiStyle.monolith ? 1.5 : 1.0,
        ),
        boxShadow: t.style == AppUiStyle.monolith
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: t.isDark ? 0.42 : 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: widget.child,
    );

    if (t.useBlur &&
        (kIsWeb ||
            (!PlatformHelper.isWindows &&
                !PlatformHelper.isLinux &&
                !DeviceSpec.isTv))) {
      surface = ClipRRect(
        borderRadius: BorderRadius.circular(t.radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: surface,
        ),
      );
    }

    return FadeTransition(
      opacity: CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.25),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: GestureDetector(
            onTap: _dismiss,
            child: surface,
          ),
        ),
      ),
    );
  }
}

class AppToast {
  static void show(BuildContext context, String message, {bool isError = false}) {
    final overlay = Overlay.of(context);
    final accent =
        isError ? Colors.redAccent : Theme.of(context).colorScheme.primary;
    final t = _ToastTheme.of(context, accent, isError);
    final topInset = MediaQuery.paddingOf(context).top;
    late OverlayEntry entry;

    final icon = switch (t.style) {
      AppUiStyle.mornye || AppUiStyle.liquid =>
        isError ? CupertinoIcons.exclamationmark_circle_fill : CupertinoIcons.checkmark_circle_fill,
      _ => isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
    };

    entry = OverlayEntry(
      builder: (_) => Positioned(
        top: (topInset > 0 ? topInset : 12) + 8,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: _AnimatedToastShell(
            duration: const Duration(seconds: 3),
            theme: t,
            onDismissed: () {
              if (entry.mounted) entry.remove();
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: accent, size: 19),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    t.style == AppUiStyle.monolith
                        ? message.toUpperCase()
                        : message,
                    style: t.style == AppUiStyle.monolith
                        ? MonolithTheme.monoStyle(
                            isDark: t.isDark,
                            fontSize: 12,
                            color: t.fg,
                          )
                        : TextStyle(
                            color: t.fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
  }

  /// Structured addon status notification (header, status badge, title,
  /// wrapped description, optional progress bar) bounded to the active window.
  static void showNotice(
    BuildContext context, {
    required String addonName,
    required AddonNotice notice,
  }) {
    final overlay = Overlay.of(context);
    final isError = notice.level == 'error';
    final (Color accent, IconData icon, String statusLabel) =
        switch (notice.level) {
      'error' => (Colors.redAccent, Icons.error_outline_rounded, 'ERROR'),
      'warning' => (Colors.amber, Icons.warning_amber_rounded, 'WARNING'),
      'success' => (
          Theme.of(context).colorScheme.primary,
          Icons.check_circle_outline_rounded,
          'SUCCESS',
        ),
      _ => (Colors.lightBlueAccent, Icons.info_outline_rounded, 'INFO'),
    };
    final t = _ToastTheme.of(context, accent, isError);
    final topInset = MediaQuery.paddingOf(context).top;
    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (_) => Positioned(
        top: (topInset > 0 ? topInset : 12) + 8,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: _AnimatedToastShell(
            duration: Duration(seconds: notice.durationSeconds),
            theme: t,
            onDismissed: () {
              if (entry.mounted) entry.remove();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: accent, size: 17),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        addonName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(
                          t.style == AppUiStyle.monolith ? 0 : 6,
                        ),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          color: accent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () {
                        if (entry.mounted) entry.remove();
                      },
                      child: Icon(Icons.close_rounded, size: 16, color: t.muted),
                    ),
                  ],
                ),
                if (notice.title != null && notice.title!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    notice.title!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.fg,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  notice.message,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.muted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                if (notice.progress != null) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      t.style == AppUiStyle.monolith ? 0 : 3,
                    ),
                    child: LinearProgressIndicator(
                      value: notice.progress,
                      minHeight: 4,
                      backgroundColor: t.isDark ? Colors.white12 : Colors.black12,
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
  }
}
