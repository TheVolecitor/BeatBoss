import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/discovery/discovery_models.dart';
import '../../core/discovery/discovery_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/hrir_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/fluid_motion.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/utils/device_spec.dart';
import 'theme_style_picker_grid.dart';

enum OnboardingMusicChoice {
  discover,
  localFolder,
  importPlaylist,
}

Future<OnboardingMusicChoice?> showOnboardingDialog(BuildContext context) {
  return showDialog<OnboardingMusicChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _OnboardingDialog(),
  );
}

class _OnboardingDialog extends StatefulWidget {
  const _OnboardingDialog();

  @override
  State<_OnboardingDialog> createState() => _OnboardingDialogState();
}

class _OnboardingDialogState extends State<_OnboardingDialog> {
  int _step = 0;
  bool _applyingHrir = false;

  int get _totalSteps => kIsWeb ? 3 : 4;

  Future<void> _setImmersiveAudio(
    SettingsService settings,
    bool enabled,
  ) async {
    if (_applyingHrir) return;
    setState(() => _applyingHrir = true);
    try {
      if (enabled && (settings.hrirPath == null || settings.hrirPath!.isEmpty)) {
        final info = await HrirService.instance.ensureDefaultHrir();
        if (info != null) {
          await settings.setHrirProfile(
            path: info.path,
            name: info.name,
            channels: info.channels,
            sampleRate: info.sampleRate,
          );
        }
      }
      await settings.setHrirEnabled(enabled);
    } finally {
      if (mounted) setState(() => _applyingHrir = false);
    }
  }

  Future<void> _finish(
    SettingsService settings,
    OnboardingMusicChoice? choice,
  ) async {
    await settings.setOnboardingCompleted(true);
    if (mounted) Navigator.of(context).pop(choice);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Color(settings.accentColorValue);
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final radius = isMonolith ? 0.0 : 20.0;

    final stepIndex = kIsWeb && _step >= 1 ? _step + 1 : _step;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _titleForStep(stepIndex),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_step + 1}/$_totalSteps',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _subtitleForStep(stepIndex),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: FluidMotion.springSoft,
                child: KeyedSubtree(
                  key: ValueKey(stepIndex),
                  child: _buildStepBody(stepIndex, settings, isDark, accent),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  if (_step > 0)
                    TextButton(
                      onPressed: () => setState(() => _step -= 1),
                      child: const Text('Back'),
                    )
                  else
                    TextButton(
                      onPressed: () => _finish(settings, null),
                      child: const Text('Skip'),
                    ),
                  const Spacer(),
                  if (_step < _totalSteps - 1)
                    FilledButton(
                      onPressed: () => setState(() => _step += 1),
                      child: const Text('Next'),
                    )
                  else
                    FilledButton(
                      onPressed: () =>
                          _finish(settings, OnboardingMusicChoice.discover),
                      child: const Text('Start Listening'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _titleForStep(int stepIndex) {
    switch (stepIndex) {
      case 0:
        return 'Welcome to BeatBoss';
      case 1:
        return 'Immersive 3D Audio';
      case 2:
        return 'Discovery Page';
      default:
        return 'Pick Your Music';
    }
  }

  String _subtitleForStep(int stepIndex) {
    switch (stepIndex) {
      case 0:
        return 'Pick your theme.';
      case 1:
        return 'Pick your audio profile.';
      case 2:
        return 'Optional Discover tab between Home and Search.';
      default:
        return 'Choose how to start.';
    }
  }

  Widget _buildStepBody(
    int stepIndex,
    SettingsService settings,
    bool isDark,
    Color accent,
  ) {
    switch (stepIndex) {
      case 0:
        final s = AppStrings.of(context);
        return ThemeStylePickerGrid(
          selected: settings.uiStyle,
          isDark: isDark,
          padding: EdgeInsets.zero,
          labels: {
            AppUiStyle.beatboss: s.uiThemeBeatboss,
            AppUiStyle.aurora: s.uiThemeAurora,
            AppUiStyle.mornye: s.uiThemeMornye,
            AppUiStyle.monolith: s.uiThemeMonolith,
            AppUiStyle.liquid: s.uiThemeLiquid,
          },
          onSelect: (style) {
            settings.setUiStyle(style);
            if (style == AppUiStyle.monolith) {
              settings.setAccentColor(MonolithTheme.defaultAccent.toARGB32());
            }
          },
        );
      case 1:
        return _SpatialAudioStep(
          enabled: settings.hrirEnabled,
          busy: _applyingHrir,
          isDark: isDark,
          accent: accent,
          onSelect: (val) => _setImmersiveAudio(settings, val),
        );
      case 2:
        return _DiscoverySetupStep(
          enabled: settings.discoveryPageEnabled,
          undockSearch: settings.undockSearchButton,
          provider: DiscoveryProviderId.fromString(settings.discoveryProvider),
          isDark: isDark,
          accent: accent,
          onToggle: (val) => settings.setDiscoveryPageEnabled(val),
          onToggleUndockSearch: (val) => settings.setUndockSearchButton(val),
          onSelectProvider: (p) async {
            await settings.setDiscoveryProvider(p.name);
            if (mounted) {
              context.read<DiscoveryService>().setProvider(p);
            }
          },
        );
      default:
        return _MusicSourceStep(
          isDark: isDark,
          accent: accent,
          onSelect: (choice) => _finish(settings, choice),
        );
    }
  }
}

class _SpatialAudioStep extends StatelessWidget {
  final bool enabled;
  final bool busy;
  final bool isDark;
  final Color accent;
  final ValueChanged<bool> onSelect;

  const _SpatialAudioStep({
    required this.enabled,
    required this.busy,
    required this.isDark,
    required this.accent,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _choiceTile(
          title: 'Immersive 3D Audio',
          subtitle: 'Recommended for headphones',
          icon: Icons.spatial_audio_rounded,
          selected: enabled,
          onTap: busy ? null : () => onSelect(true),
        ),
        const SizedBox(height: 10),
        _choiceTile(
          title: 'Standard',
          subtitle: 'Classic stereo',
          icon: Icons.headphones_rounded,
          selected: !enabled,
          onTap: busy ? null : () => onSelect(false),
        ),
      ],
    );
  }

  Widget _choiceTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? accent.withValues(alpha: isDark ? 0.18 : 0.12)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.black.withValues(alpha: 0.04)),
          border: Border.all(
            color: selected
                ? accent
                : (isDark ? Colors.white12 : Colors.black12),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: selected ? accent : null, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? accent : (isDark ? Colors.white38 : Colors.black38),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoverySetupStep extends StatelessWidget {
  final bool enabled;
  final bool undockSearch;
  final DiscoveryProviderId provider;
  final bool isDark;
  final Color accent;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onToggleUndockSearch;
  final ValueChanged<DiscoveryProviderId> onSelectProvider;

  const _DiscoverySetupStep({
    required this.enabled,
    required this.undockSearch,
    required this.provider,
    required this.isDark,
    required this.accent,
    required this.onToggle,
    required this.onToggleUndockSearch,
    required this.onSelectProvider,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        SwitchListTile.adaptive(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: enabled
                  ? accent
                  : (isDark ? Colors.white12 : Colors.black12),
            ),
          ),
          tileColor: enabled
              ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.black.withValues(alpha: 0.04)),
          title: const Text(
            'Enable Discovery Page',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
          ),
          subtitle: Text(
            'Browse moods, genres & charts without login',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
          value: enabled,
          onChanged: onToggle,
        ),
        if (enabled) ...[
          const SizedBox(height: 12),
          Text(
            'Default Storefront (changeable anytime):',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          ...DiscoveryProviderId.availableValues.map((p) {
            final isSelected = provider == p;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelectProvider(p),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: isSelected
                        ? accent.withValues(alpha: isDark ? 0.18 : 0.12)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.04)
                            : Colors.black.withValues(alpha: 0.03)),
                    border: Border.all(
                      color: isSelected
                          ? accent
                          : (isDark ? Colors.white12 : Colors.black12),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              p.subtitle,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isSelected)
                        Icon(Icons.check_circle_rounded,
                            color: accent, size: 18),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (!DeviceSpec.isTv) ...[
            const SizedBox(height: 6),
            SwitchListTile.adaptive(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: undockSearch
                      ? accent
                      : (isDark ? Colors.white12 : Colors.black12),
                ),
              ),
              tileColor: undockSearch
                  ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03)),
              title: const Text(
                'Detach Search from dock',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              subtitle: Text(
                'Float Search above the dock & miniplayer',
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              value: undockSearch,
              onChanged: onToggleUndockSearch,
            ),
          ],
        ],
      ],
      ),
    );
  }
}

class _MusicSourceStep extends StatelessWidget {
  final bool isDark;
  final Color accent;
  final ValueChanged<OnboardingMusicChoice> onSelect;

  const _MusicSourceStep({
    required this.isDark,
    required this.accent,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _actionCard(
          icon: Icons.explore_rounded,
          title: 'Built-in Discovery',
          subtitle: 'Search & stream immediately with YouTube Music & radio',
          onTap: () => onSelect(OnboardingMusicChoice.discover),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 10),
          _actionCard(
            icon: Icons.folder_open_rounded,
            title: 'Add Local Music Folder',
            subtitle: 'Scan FLAC, MP3, M4A & Opus files on this device',
            onTap: () => onSelect(OnboardingMusicChoice.localFolder),
          ),
        ],
        const SizedBox(height: 10),
        _actionCard(
          icon: Icons.playlist_add_rounded,
          title: 'Import Playlists',
          subtitle: 'Bring playlists from Spotify, YouTube, Qobuz, or CSV',
          onTap: () => onSelect(OnboardingMusicChoice.importPlaylist),
        ),
      ],
    );
  }

  Widget _actionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isDark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.04),
          border: Border.all(
            color: isDark ? Colors.white12 : Colors.black12,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: isDark ? Colors.white54 : Colors.black45,
            ),
          ],
        ),
      ),
    );
  }
}

