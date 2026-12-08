import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/monolith_theme.dart';
import 'horizontal_scroll_wrapper.dart';

/// A titled, horizontally scrolling row of cards, with an optional "See all".
class ShelfSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onSeeAll;
  final List<Widget> children;

  /// Height of the row. Must fit the tallest child.
  final double height;
  final double itemWidth;
  final double spacing;

  const ShelfSection({
    super.key,
    required this.title,
    this.subtitle,
    this.onSeeAll,
    required this.children,
    this.height = 210,
    this.itemWidth = 150,
    this.spacing = 14,
  });

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = uiStyle == AppUiStyle.monolith;

    return HorizontalScrollWrapper(
      title: isMonolith ? title.toUpperCase() : title,
      subtitle: subtitle,
      titleStyle: isMonolith
          ? MonolithTheme.displayStyle(
              isDark: isDark,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            )
          : const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      itemWidth: itemWidth,
      itemSpacing: spacing,
      listHeight: height,
      trailing: onSeeAll == null
          ? null
          : TextButton(
              onPressed: onSeeAll,
              child: Text(AppStrings.of(context).seeAll),
            ),
      builder: (context, controller) => ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        itemCount: children.length,
        separatorBuilder: (_, __) => SizedBox(width: spacing),
        itemBuilder: (_, i) => children[i],
      ),
    );
  }
}
