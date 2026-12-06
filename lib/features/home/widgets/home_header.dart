import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/mornye_theme.dart';

String greetingFor(DateTime now, [AppStrings? s]) {
  if (now.hour < 12) return s?.goodMorning ?? 'Good morning';
  if (now.hour < 18) return s?.goodAfternoon ?? 'Good afternoon';
  return s?.goodEvening ?? 'Good evening';
}

/// The time-based greeting at the top of Home.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Text(
      greetingFor(DateTime.now(), s),
      style: const TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
    );
  }
}

/// Shown when no recommendation account is connected.
class ConnectBanner extends StatelessWidget {
  final VoidCallback onConnect;
  final String providerName;
  const ConnectBanner({
    super.key,
    required this.onConnect,
    this.providerName = 'Last.fm',
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: uiStyle == AppUiStyle.beatboss
            ? scheme.surfaceContainerHighest
            : AppTheme.cardBackground(isDark, uiStyle),
        borderRadius: BorderRadius.circular(
            uiStyle == AppUiStyle.aurora ? 18 : 14),
        border: uiStyle == AppUiStyle.mornye
            ? Border.all(color: MornyeTheme.hairlineBorder(isDark), width: 0.6)
            : uiStyle == AppUiStyle.aurora
                ? Border.all(
                    color: scheme.primary.withValues(alpha: 0.22),
                    width: 1,
                  )
                : null,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.auto_awesome, color: scheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.connectProvider(providerName),
                    style:
                        const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(s.connectBannerSub,
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: onConnect, child: Text(s.connectLabel)),
        ],
      ),
    );
  }
}
