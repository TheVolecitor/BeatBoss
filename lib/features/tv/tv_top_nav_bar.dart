import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../shared/tv_focus_style.dart';

/// Deezer TV-inspired floating top pill navigation bar used when
/// `DeviceSpec.isTv` is true.
///
/// Layout: `[BeatBoss Logo]      ( Home | Library | Search | Settings | Now Playing )`
class TvTopNavBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenNowPlaying;

  const TvTopNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenNowPlaying,
  });

  @override
  State<TvTopNavBar> createState() => _TvTopNavBarState();
}

class _TvTopNavBarState extends State<TvTopNavBar> {
  static const _baseTabs = <({int index, String label, bool isNowPlaying})>[
    (index: 0, label: 'Home', isNowPlaying: false),
    (index: 1, label: 'Library', isNowPlaying: false),
    (index: 3, label: 'Search', isNowPlaying: false),
    (index: 2, label: 'Settings', isNowPlaying: false),
    (index: 5, label: 'Now Playing', isNowPlaying: true),
  ];

  static const _discoveryTabs = <({int index, String label, bool isNowPlaying})>[
    (index: 0, label: 'Home', isNowPlaying: false),
    (index: 5, label: 'Discover', isNowPlaying: false),
    (index: 1, label: 'Library', isNowPlaying: false),
    (index: 3, label: 'Search', isNowPlaying: false),
    (index: 2, label: 'Settings', isNowPlaying: false),
    (index: 6, label: 'Now Playing', isNowPlaying: true),
  ];

  late final List<FocusNode> _pillNodes;

  @override
  void initState() {
    super.initState();
    _pillNodes = List<FocusNode>.generate(
      _discoveryTabs.length,
      (i) => FocusNode(
        debugLabel: TvFocusable.focusDebugLabel,
        onKeyEvent: (node, event) => _handlePillKeyEvent(i, node, event),
      ),
    );
  }

  @override
  void dispose() {
    for (final node in _pillNodes) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handlePillKeyEvent(
    int index,
    FocusNode node,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final activeCount = context.read<SettingsService>().discoveryPageEnabled
        ? _discoveryTabs.length
        : _baseTabs.length;
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index < activeCount - 1) {
        _pillNodes[index + 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index > 0) {
        _pillNodes[index - 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final moved = node.focusInDirection(TraversalDirection.down);
      return moved ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final accent = Theme.of(context).colorScheme.primary;
    final isMonolith = style == AppUiStyle.monolith;

    final capsuleBg = isMonolith
        ? (isDark ? const Color(0xFF0A0A0A) : Colors.white)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));
    final capsuleRadius = isMonolith ? 0.0 : 32.0;
    final pillRadius = isMonolith ? 0.0 : 28.0;

    final activePillBg = isMonolith
        ? accent
        : (isDark ? Colors.white : Colors.black);
    final activePillFg = isMonolith
        ? Colors.white
        : (isDark ? Colors.black : Colors.white);
    final inactiveFg = isDark ? Colors.white70 : Colors.black87;
    final focusBorderColor =
        TvFocusStyle.borderColorFor(style: style, isDark: isDark, accent: accent);
    final focusBorderWidth = TvFocusStyle.borderWidthFor(style);

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 10),
      child: Row(
        children: [
          // Brand mark on the left (real BeatBoss logo)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(isMonolith ? 0 : 8),
                child: Image.asset(
                  'assets/tray_icon.png',
                  width: 30,
                  height: 30,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Image.asset('assets/icon.png', width: 30, height: 30),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                isMonolith ? 'BEATBOSS' : 'BeatBoss',
                style: isMonolith
                    ? MonolithTheme.displayStyle(
                        isDark: isDark,
                        fontSize: 17,
                        letterSpacing: 1.4,
                      )
                    : TextStyle(
                        color: isDark ? Colors.white : Colors.black,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
              ),
            ],
          ),
          // Centered floating pill nav capsule (Deezer TV style)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: capsuleBg,
                        borderRadius: BorderRadius.circular(capsuleRadius),
                        border: isMonolith
                            ? Border.all(color: MonolithTheme.border(isDark))
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0;
                              i <
                                  (settings.discoveryPageEnabled
                                      ? _discoveryTabs.length
                                      : _baseTabs.length);
                              i++)
                            () {
                              final tab = settings.discoveryPageEnabled
                                  ? _discoveryTabs[i]
                                  : _baseTabs[i];
                              return FocusTraversalOrder(
                                order: NumericFocusOrder(i.toDouble()),
                                child: _TopNavPill(
                                  focusNode: _pillNodes[i],
                                  label: isMonolith
                                      ? tab.label.toUpperCase()
                                      : tab.label,
                                  selected: !tab.isNowPlaying &&
                                      widget.selectedIndex == tab.index,
                                  radius: pillRadius,
                                  activeBg: activePillBg,
                                  activeFg: activePillFg,
                                  inactiveFg: inactiveFg,
                                  focusedInactiveFg:
                                      isDark ? Colors.white : Colors.black,
                                  focusBorderColor: focusBorderColor,
                                  focusBorderWidth: focusBorderWidth,
                                  isMonolith: isMonolith,
                                  onTap: tab.isNowPlaying
                                      ? widget.onOpenNowPlaying
                                      : () => widget.onSelect(tab.index),
                                ),
                              );
                            }(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Keep pill visually centered opposite the brand mark
          const SizedBox(width: 120),
        ],
      ),
    );
  }
}

class _TopNavPill extends StatefulWidget {
  final FocusNode focusNode;
  final String label;
  final bool selected;
  final double radius;
  final Color activeBg;
  final Color activeFg;
  final Color inactiveFg;
  final Color focusedInactiveFg;
  final Color focusBorderColor;
  final double focusBorderWidth;
  final bool isMonolith;
  final VoidCallback onTap;

  const _TopNavPill({
    required this.focusNode,
    required this.label,
    required this.selected,
    required this.radius,
    required this.activeBg,
    required this.activeFg,
    required this.inactiveFg,
    required this.focusedInactiveFg,
    required this.focusBorderColor,
    required this.focusBorderWidth,
    required this.isMonolith,
    required this.onTap,
  });

  @override
  State<_TopNavPill> createState() => _TopNavPillState();
}

class _TopNavPillState extends State<_TopNavPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fgColor = widget.selected
        ? widget.activeFg
        : (_focused ? widget.focusedInactiveFg : widget.inactiveFg);

    return TvFocusable(
      focusNode: widget.focusNode,
      radius: widget.radius,
      showBorder: false,
      onFocusChanged: (focused) {
        if (_focused != focused) {
          setState(() => _focused = focused);
        }
      },
      onActivate: widget.onTap,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(widget.radius),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          decoration: BoxDecoration(
            color: widget.selected ? widget.activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(widget.radius),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight:
                  (widget.selected || _focused) ? FontWeight.w800 : FontWeight.w600,
              letterSpacing: widget.isMonolith ? 0.9 : 0.0,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}
