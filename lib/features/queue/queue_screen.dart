import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import 'queue_list.dart';
import 'queue_widgets.dart';

/// Queue Screen - display and manage play queue matching original
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<AudioPlayerService>();
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;

    return Material(
      color: Colors.transparent,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: isMonolith
            ? MonolithTheme.scaffoldBackground(isDark)
            : (isDark ? AppTheme.darkCard : AppTheme.lightCard),
        borderRadius: isMonolith
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(20)),
        border: isMonolith
            ? Border(
                top: BorderSide(color: MonolithTheme.border(isDark), width: 1))
            : null,
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: isDark ? Colors.white30 : Colors.black26,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Row(
              children: [
                Text(
                  isMonolith
                      ? AppStrings.of(context).queue.toUpperCase()
                      : AppStrings.of(context).queue,
                  style: isMonolith
                      ? MonolithTheme.displayStyle(
                          isDark: isDark,
                          fontSize: 22,
                          letterSpacing: 1.2,
                        )
                      : TextStyle(
                          color: isDark ? Colors.white : Colors.black,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: player.clearQueueKeepCurrent,
                  child: Text(AppStrings.of(context).clearQueue),
                ),
              ],
            ),
          ),

          // Radio label and the autoplay switch
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: QueueControls(),
          ),

          // Queue content
          Expanded(
            child: QueueList(
              padding: EdgeInsets.fromLTRB(
                  15, 0, 15, MediaQuery.of(context).viewPadding.bottom),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
