import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/theme/app_theme.dart';

/// Compact Sleep Timer icon button with an active countdown/indicator state.
class SleepTimerButton extends StatelessWidget {
  final Color? color;
  final double size;

  const SleepTimerButton({
    super.key,
    this.color,
    this.size = 22,
  });

  @override
  Widget build(BuildContext context) {
    final active =
        context.select<AudioPlayerService, bool>((p) => p.isSleepTimerActive);
    return IconButton(
      icon: Icon(
        active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
        size: size,
        color: active ? AppTheme.primaryGreen : color,
      ),
      tooltip: AppStrings.of(context).sleepTimer,
      onPressed: () => showSleepTimerSheet(context),
    );
  }
}

/// Opens the Sleep Timer modal sheet for choosing a countdown or end-of-track.
Future<void> showSleepTimerSheet(BuildContext context) {
  final isLiquid =
      context.read<SettingsService>().uiStyle == AppUiStyle.liquid;
  if (isLiquid) {
    return GlassModalSheet.show<void>(
      context: context,
      detents: const {GlassSheetDetent.fitted},
      surfaceStyle: GlassSurfaceStyle.solid,
      builder: (_) => const _SleepTimerSheetBody(isLiquid: true),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const _SleepTimerSheetBody(isLiquid: false),
  );
}

class _SleepTimerSheetBody extends StatelessWidget {
  final bool isLiquid;
  const _SleepTimerSheetBody({required this.isLiquid});

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final player = context.watch<AudioPlayerService>();
    final rem = player.sleepTimerRemaining;
    final endOfTrack = player.sleepAfterCurrentTrack;
    const presets = [
      (Duration(minutes: 15), '15 minutes'),
      (Duration(minutes: 30), '30 minutes'),
      (Duration(minutes: 45), '45 minutes'),
      (Duration(minutes: 60), '60 minutes'),
    ];

    Widget tile({
      required IconData icon,
      required String title,
      Widget? trailing,
      required VoidCallback onTap,
      Color? color,
    }) {
      if (isLiquid) {
        return GlassListTile(
          leading: Icon(icon, color: color),
          title: Text(title, style: TextStyle(color: color)),
          trailing: trailing,
          onTap: onTap,
        );
      }
      return ListTile(
        leading: Icon(icon, color: color),
        title: Text(title, style: TextStyle(color: color)),
        trailing: trailing,
        onTap: onTap,
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(CupertinoIcons.moon_zzz_fill, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.sleepTimer,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                if (rem != null)
                  Text(
                    _fmt(rem),
                    style: TextStyle(
                      color: AppTheme.primaryGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                else if (endOfTrack)
                  Text(
                    s.endOfTrack,
                    style: TextStyle(
                      color: AppTheme.primaryGreen,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final (dur, label) in presets)
              tile(
                icon: CupertinoIcons.timer,
                title: label,
                onTap: () {
                  player.startSleepTimer(dur);
                  Navigator.of(context).pop();
                },
              ),
            tile(
              icon: CupertinoIcons.music_note,
              title: s.endOfTrack,
              trailing: endOfTrack
                  ? Icon(Icons.check_rounded, color: AppTheme.primaryGreen)
                  : null,
              onTap: () {
                player.setSleepAfterCurrentTrack(!endOfTrack);
                Navigator.of(context).pop();
              },
            ),
            if (player.isSleepTimerActive)
              tile(
                icon: CupertinoIcons.xmark_circle,
                title: s.cancelTimer,
                color: Colors.redAccent,
                onTap: () {
                  player.cancelSleepTimer();
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
      ),
    );
  }
}

