import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/device_spec.dart';
import 'tv_focus_style.dart';

class ThemeStylePickerGrid extends StatelessWidget {
  final AppUiStyle selected;
  final bool isDark;
  final Map<AppUiStyle, String> labels;
  final ValueChanged<AppUiStyle> onSelect;
  final String? focusDebugLabel;
  final EdgeInsetsGeometry padding;

  const ThemeStylePickerGrid({
    super.key,
    required this.selected,
    required this.isDark,
    required this.labels,
    required this.onSelect,
    this.focusDebugLabel,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 14),
  });

  Widget _silhouette(AppUiStyle style, bool isLandscape) {
    final isMonolith = style == AppUiStyle.monolith;
    final isAurora = style == AppUiStyle.aurora;
    final isMornye = style == AppUiStyle.mornye;
    final isLiquid = style == AppUiStyle.liquid;

    final Color bg = switch (style) {
      AppUiStyle.monolith =>
        isDark ? const Color(0xFF050505) : const Color(0xFFF6F6F6),
      AppUiStyle.aurora =>
        isDark ? const Color(0xFF141824) : const Color(0xFFEEF1F8),
      AppUiStyle.mornye =>
        isDark ? const Color(0xFF141416) : const Color(0xFFF7F7F8),
      AppUiStyle.liquid =>
        isDark ? const Color(0xFF111622) : const Color(0xFFEAF0F7),
      AppUiStyle.beatboss =>
        isDark ? const Color(0xFF121212) : const Color(0xFFF3F3F3),
    };
    final Color surface = switch (style) {
      AppUiStyle.monolith => isDark ? const Color(0xFF141414) : Colors.white,
      AppUiStyle.aurora => isDark ? const Color(0xFF23293B) : Colors.white,
      AppUiStyle.mornye => isDark ? const Color(0xFF222226) : Colors.white,
      AppUiStyle.liquid => isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.white.withValues(alpha: 0.78),
      AppUiStyle.beatboss => isDark ? const Color(0xFF212121) : Colors.white,
    };
    final Color accent = switch (style) {
      AppUiStyle.monolith => const Color(0xFFE53935),
      AppUiStyle.aurora => const Color(0xFF7C8CFF),
      AppUiStyle.mornye =>
        isDark ? const Color(0xFFD0D4DC) : const Color(0xFF3A3D45),
      AppUiStyle.liquid => const Color(0xFF64B5F6),
      AppUiStyle.beatboss => const Color(0xFF1DB954),
    };
    final double r = isMonolith ? 0 : (isAurora ? 6 : (isLiquid ? 7 : 4));
    final Border? wireBorder = isMonolith
        ? Border.all(
            color: isDark ? const Color(0xFF2E2E2E) : const Color(0xFFCCCCCC),
            width: 0.8,
          )
        : (isLiquid || isMornye
            ? Border.all(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: isLiquid ? 0.25 : 0.12),
                width: 0.6,
              )
            : null);

    Widget block({double? h, double? w, Color? color, double? radius}) =>
        Container(
          height: h,
          width: w,
          decoration: BoxDecoration(
            color: color ?? surface,
            borderRadius: BorderRadius.circular(radius ?? r),
            border: wireBorder,
          ),
        );

    final inner = isLandscape
        ? (DeviceSpec.isTv
            ? Column(
                children: [
                  Row(
                    children: [
                      block(h: 7, w: 14, color: accent),
                      const Spacer(),
                      Container(
                        height: 8,
                        width: 48,
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius:
                              BorderRadius.circular(isMonolith ? 0 : 8),
                          border: wireBorder,
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(width: 14),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(child: block()),
                                    const SizedBox(width: 4),
                                    Expanded(child: block()),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              block(h: 9),
                              const SizedBox(height: 4),
                              block(h: 9),
                            ],
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          flex: 1,
                          child: Container(
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(r),
                              border: wireBorder,
                            ),
                            padding: const EdgeInsets.all(3),
                            child: Column(
                              children: [
                                Expanded(
                                  child: block(
                                      color: accent.withValues(alpha: 0.35)),
                                ),
                                const SizedBox(height: 3),
                                block(h: 4, color: accent),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 18,
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(r),
                            border: wireBorder,
                          ),
                          padding: const EdgeInsets.all(3),
                          child: Column(
                            children: [
                              block(h: 5, color: accent),
                              const SizedBox(height: 4),
                              block(h: 4),
                              const SizedBox(height: 3),
                              block(h: 4),
                            ],
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(child: block()),
                                    const SizedBox(width: 4),
                                    Expanded(child: block()),
                                    const SizedBox(width: 4),
                                    Expanded(child: block()),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              block(h: 8),
                              const SizedBox(height: 4),
                              block(h: 8),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  block(h: 8, color: accent.withValues(alpha: 0.35)),
                ],
              ))
        : Column(
            children: [
              Row(
                children: [
                  block(h: 4, w: isMonolith ? 22 : 18, color: accent),
                  const Spacer(),
                  block(h: 4, w: 4, radius: isMonolith ? 0 : 99),
                ],
              ),
              const SizedBox(height: 4),
              if (isAurora || isLiquid) ...[
                Expanded(
                  flex: 3,
                  child: block(
                    color:
                        isLiquid ? accent.withValues(alpha: 0.24) : surface,
                    radius: isLiquid ? 7 : 8,
                  ),
                ),
                const SizedBox(height: 3),
                Expanded(
                  flex: 2,
                  child: Row(
                    children: [
                      Expanded(child: block(radius: isLiquid ? 5 : 6)),
                      const SizedBox(width: 3),
                      Expanded(child: block(radius: isLiquid ? 5 : 6)),
                    ],
                  ),
                ),
              ] else ...[
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: block()),
                      const SizedBox(width: 3),
                      Expanded(child: block()),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                block(h: 6),
                const SizedBox(height: 2.5),
                block(h: 6),
              ],
              const SizedBox(height: 4),
              if (!isLiquid && !isAurora) ...[
                block(
                  h: 5,
                  color: isMonolith
                      ? accent.withValues(alpha: 0.55)
                      : accent.withValues(alpha: 0.28),
                ),
                const SizedBox(height: 2.5),
              ],
              Container(
                height: isLiquid ? 7 : 6,
                margin: isLiquid
                    ? const EdgeInsets.symmetric(horizontal: 6)
                    : EdgeInsets.zero,
                decoration: BoxDecoration(
                  color: isLiquid ? surface : (isMonolith ? bg : surface),
                  borderRadius: BorderRadius.circular(
                    isMonolith ? 0 : (isLiquid || isAurora ? 99 : 3),
                  ),
                  border: wireBorder,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(width: 5, height: 2.5, color: accent),
                    Container(width: 5, height: 2.5, color: bg),
                    Container(width: 5, height: 2.5, color: bg),
                  ],
                ),
              ),
            ],
          );

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(isMonolith ? 0 : 10),
        gradient: isLiquid
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: isDark ? 0.28 : 0.24),
                  bg,
                ],
              )
            : null,
      ),
      padding: const EdgeInsets.all(7),
      child: inner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Focus(
      debugLabel: focusDebugLabel,
      canRequestFocus: false,
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = DeviceSpec.isTv || constraints.maxWidth >= 560;
            const styles = AppUiStyle.values;
            final cols = isWide ? 5 : 3;
            const gap = 8.0;
            final cardW =
                ((constraints.maxWidth - gap * (cols - 1)) / cols)
                    .floorToDouble();

            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final style in styles)
                  SizedBox(
                    width: cardW,
                    child: TvFocusable(
                      radius: style == AppUiStyle.monolith ? 0 : 12,
                      showBorder: true,
                      onActivate: () => onSelect(style),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          canRequestFocus: false,
                          borderRadius: BorderRadius.circular(
                            style == AppUiStyle.monolith ? 0 : 12,
                          ),
                          onTap: () => onSelect(style),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                style == AppUiStyle.monolith ? 0 : 12,
                              ),
                              border: Border.all(
                                color: selected == style
                                    ? accent
                                    : (isDark
                                        ? Colors.white12
                                        : Colors.black12),
                                width: selected == style ? 1.6 : 0.8,
                              ),
                              color: selected == style
                                  ? accent.withValues(alpha: 0.08)
                                  : Colors.transparent,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AspectRatio(
                                  aspectRatio: isWide ? 1.35 : 0.92,
                                  child: _silhouette(style, isWide),
                                ),
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        labels[style] ?? style.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: isWide ? 11.5 : 10.5,
                                          fontWeight: selected == style
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: selected == style
                                              ? accent
                                              : (isDark
                                                  ? Colors.white
                                                  : Colors.black87),
                                        ),
                                      ),
                                    ),
                                    if (selected == style)
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 14,
                                        color: accent,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

