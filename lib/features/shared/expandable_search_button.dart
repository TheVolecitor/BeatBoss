import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/mornye_theme.dart';

/// Compact search icon button that smoothly expands into an inline search bar
/// when tapped, styled to match all 5 BeatBoss UI themes.
class ExpandableSearchButton extends StatefulWidget {
  final String hintText;
  final ValueChanged<String> onChanged;
  final double expandedWidth;
  final String initialQuery;

  const ExpandableSearchButton({
    super.key,
    required this.onChanged,
    this.hintText = 'Search...',
    this.expandedWidth = 220,
    this.initialQuery = '',
  });

  @override
  State<ExpandableSearchButton> createState() => _ExpandableSearchButtonState();
}

class _ExpandableSearchButtonState extends State<ExpandableSearchButton> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialQuery);
  final FocusNode _focusNode = FocusNode();
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initialQuery.isNotEmpty;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _open() {
    setState(() => _expanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _close() {
    if (_controller.text.isNotEmpty) {
      _controller.clear();
      widget.onChanged('');
    }
    _focusNode.unfocus();
    setState(() => _expanded = false);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final scheme = Theme.of(context).colorScheme;

    final searchIcon = switch (style) {
      AppUiStyle.aurora => Broken.search_normal,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.search,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.search_rounded,
    };

    final double radius = switch (style) {
      AppUiStyle.monolith => 0.0,
      AppUiStyle.mornye => 14.0,
      AppUiStyle.beatboss || AppUiStyle.aurora || AppUiStyle.liquid => 20.0,
    };

    final Color fillColor = switch (style) {
      AppUiStyle.monolith => isDark ? const Color(0xFF0A0A0A) : Colors.white,
      AppUiStyle.mornye => MornyeTheme.controlFill(isDark),
      AppUiStyle.aurora => scheme.surfaceContainerHigh,
      AppUiStyle.liquid => isDark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.black.withValues(alpha: 0.06),
      AppUiStyle.beatboss => isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06),
    };

    final Color borderColor = switch (style) {
      AppUiStyle.monolith =>
        isDark ? Colors.white.withValues(alpha: 0.28) : Colors.black26,
      AppUiStyle.liquid =>
        isDark ? Colors.white.withValues(alpha: 0.22) : Colors.black12,
      AppUiStyle.beatboss || AppUiStyle.aurora || AppUiStyle.mornye =>
        Colors.transparent,
    };

    final Color iconColor = isDark ? Colors.white70 : Colors.black87;
    final Color hintColor = isDark ? Colors.white38 : Colors.black45;
    final hint =
        style == AppUiStyle.monolith ? widget.hintText.toUpperCase() : widget.hintText;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: _expanded ? widget.expandedWidth : 40,
      height: 40,
      decoration: BoxDecoration(
        color: _expanded ? fillColor : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        border: _expanded && borderColor != Colors.transparent
            ? Border.all(color: borderColor, width: style == AppUiStyle.monolith ? 1.2 : 1.0)
            : null,
      ),
      child: _expanded
          ? Row(
              children: [
                const SizedBox(width: 10),
                Icon(searchIcon, size: 18, color: iconColor),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    onChanged: widget.onChanged,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      hintText: hint,
                      hintStyle: TextStyle(fontSize: 13, color: hintColor),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(radius),
                  onTap: _close,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.close_rounded, size: 17, color: iconColor),
                  ),
                ),
              ],
            )
          : IconButton(
              icon: Icon(searchIcon, size: 20),
              color: iconColor,
              tooltip: widget.hintText,
              padding: EdgeInsets.zero,
              onPressed: _open,
            ),
    );
  }
}

