import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/discovery/discovery_models.dart';
import '../../core/discovery/discovery_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/recommendations/recommendation_provider.dart';
import '../../core/recommendations/recommendation_service.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/android_home_widget_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/discord_auth_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/history_service.dart';
import '../../core/services/hrir_service.dart';
import '../../core/services/last_fm_service.dart';
import '../../core/services/listenbrainz_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/stream_cache_service.dart';
import '../../core/services/tv_sync_service.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/utils/hive/hive_provider.dart';
import '../shared/onboarding_dialog.dart';
import '../shared/theme_style_picker_grid.dart';
import '../../core/theme/mornye_theme.dart';
import '../player/widgets/sleep_timer_sheet.dart';
import '../shared/qr_scanner_dialog.dart';
import 'discord_login_screen.dart';
import '../../core/utils/device_spec.dart';
import '../../core/utils/platform_helper.dart';
import 'package:silky_scroll/silky_scroll.dart';
import '../addons/addons_screen.dart';
import '../player/player_seekbar.dart';
import '../player/widgets/audio_visualizer_layer.dart';
import '../shared/tv_focus_style.dart';
import '../shared/update_dialog.dart';
import 'logs_screen.dart';

/// Settings Hub - organized into major stacks that open dedicated pages.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final lastFmAuth =
        context.select<LastFmService, bool>((s) => s.isAuthenticated);
    final listenBrainzAuth =
        context.select<ListenBrainzService, bool>((s) => s.isAuthenticated);
    final addons = context.read<AddonService>();
    context.select<AddonService, int>((a) => a.installedAddons.length);
    final streamCache = context.read<StreamCacheService>();
    context.select<StreamCacheService, int>((c) => c.entryCount);
    final isDark = settings.isDarkMode;

    final connectedIntegrations = [
      if (lastFmAuth) 'Last.fm',
      if (listenBrainzAuth) 'ListenBrainz',
    ];
    final integrationSummary = connectedIntegrations.isEmpty
        ? 'Connect Last.fm or ListenBrainz & pick recommendation source'
        : 'Connected: ${connectedIntegrations.join(', ')}';

    final strings = AppStrings.of(context);
    final seekLabel = PlayerSeekBar.styles
            .where((s) => s.id == settings.seekbarStyle)
            .map((s) => s.label)
            .firstOrNull ??
        'Normal';

    final styleLabel = switch (settings.uiStyle) {
      AppUiStyle.beatboss => strings.uiThemeBeatboss,
      AppUiStyle.aurora => strings.uiThemeAurora,
      AppUiStyle.mornye => strings.uiThemeMornye,
      AppUiStyle.monolith => strings.uiThemeMonolith,
      AppUiStyle.liquid => strings.uiThemeLiquid,
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SilkyScroll(
          builder: (context, controller, physics, _) => ListView(
            controller: controller,
            physics: physics,
            padding: EdgeInsets.fromLTRB(
              20,
              24,
              20,
              settings.uiStyle == AppUiStyle.liquid
                  ? LiquidGlassTheme.scrollBottomClearance(context, base: 32)
                  : 40,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Text(
                  strings.settings,
                  style: TextStyle(
                    fontFamily: settings.uiStyle == AppUiStyle.mornye
                        ? 'Google Sans Flex'
                        : null,
                    color: isDark ? Colors.white : Colors.black,
                    fontSize: settings.uiStyle == AppUiStyle.mornye ? 34 : 30,
                    fontWeight: FontWeight.bold,
                    letterSpacing:
                        settings.uiStyle == AppUiStyle.mornye ? -0.6 : 0,
                  ),
                ),
              ),
              if (settings.uiStyle == AppUiStyle.aurora) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Broken.brush_1,
                          color: Theme.of(context).colorScheme.onPrimary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$styleLabel · ${isDark ? strings.darkLabel : strings.lightLabel}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Customize theme, colors, seekbar & fonts',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onPrimaryContainer
                                    .withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: () =>
                            _open(context, const _AppearanceSettingsPage()),
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text('Customize'),
                      ),
                    ],
                  ),
                ),
              ],
              if (settings.uiStyle == AppUiStyle.liquid) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: GlassContainer.card(
                    surfaceStyle: GlassSurfaceStyle.solid,
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            CupertinoIcons.sparkles,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$styleLabel · ${isDark ? strings.darkLabel : strings.lightLabel}',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: isDark ? Colors.white : Colors.black,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Customize theme, colors, seekbar & fonts',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color:
                                      isDark ? Colors.white60 : Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GlassButton.custom(
                          onTap: () =>
                              _open(context, const _AppearanceSettingsPage()),
                          width: 108,
                          height: 38,
                          shape:
                              const LiquidRoundedSuperellipse(borderRadius: 19),
                          style: GlassButtonStyle.prominent,
                          child: const Center(
                            child: Text(
                              'Customize',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _SettingsModeSwitcher(
                  isSimple: settings.simpleSettingsMode,
                  isDark: isDark,
                  isMonolith: settings.uiStyle == AppUiStyle.monolith,
                  onSelect: (simple) => settings.setSimpleSettingsMode(simple),
                ),
              ),
              _SettingsSection(
                title: strings.appAndPlayback,
                isDark: isDark,
                children: [
                  _SettingsNavRow(
                    icon: settings.uiStyle == AppUiStyle.aurora
                        ? Broken.brush_1
                        : settings.uiStyle == AppUiStyle.mornye
                            ? CupertinoIcons.paintbrush_fill
                            : Icons.palette_outlined,
                    badgeColor: const Color(0xFF5856D6),
                    title: strings.appearance,
                    subtitle:
                        '$styleLabel · ${isDark ? strings.darkLabel : strings.lightLabel} · $seekLabel',
                    isDark: isDark,
                    onTap: () =>
                        _open(context, const _AppearanceSettingsPage()),
                  ),
                  _SettingsNavRow(
                    icon: settings.uiStyle == AppUiStyle.aurora
                        ? Broken.setting_4
                        : settings.uiStyle == AppUiStyle.mornye
                            ? CupertinoIcons.slider_horizontal_3
                            : Icons.tune_outlined,
                    badgeColor: const Color(0xFF8E8E93),
                    title: strings.generalAndPlayback,
                    subtitle:
                        '${settings.enablePrefetch ? strings.nSeconds(settings.prefetchDuration) : strings.offLabel} · ${strings.crossfadeDuration} ${settings.crossfadeDuration}s',
                    isDark: isDark,
                    onTap: () => _open(context, const _GeneralSettingsPage()),
                  ),
                  if (!settings.simpleSettingsMode &&
                      !kIsWeb &&
                      !DeviceSpec.isTv &&
                      (PlatformHelper.isWindows || PlatformHelper.isLinux))
                    ListTile(
                      leading: const Icon(Icons.dock_rounded),
                      title: Text(
                        strings.dockToTrayOnClose,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        settings.closeToTray
                            ? strings.dockCloseSubOn
                            : strings.dockCloseSubOff,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white54 : Colors.black54,
                        ),
                      ),
                      trailing: _ThemedSwitch(
                        value: settings.closeToTray,
                        onChanged: (val) => settings.setCloseToTray(val),
                        activeThumbColor: AppTheme.primaryGreen,
                      ),
                    ),
                  if (!kIsWeb && PlatformHelper.isAndroid && !DeviceSpec.isTv)
                    _SettingsNavRow(
                      icon: Icons.widgets_outlined,
                      title: strings.homeScreenWidget,
                      subtitle: strings.homeScreenWidgetSub,
                      isDark: isDark,
                      onTap: () => _showAddWidgetSheet(context, isDark),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              _SettingsSection(
                title: strings.connectionsAndStorage,
                isDark: isDark,
                children: [
                  _SettingsNavRow(
                    icon: settings.uiStyle == AppUiStyle.aurora
                        ? Broken.discover
                        : settings.uiStyle == AppUiStyle.mornye
                            ? CupertinoIcons.sparkles
                            : Icons.hub_outlined,
                    badgeColor: const Color(0xFF007AFF),
                    title: strings.integrationsAndRecs,
                    subtitle: integrationSummary,
                    isDark: isDark,
                    onTap: () =>
                        _open(context, const _IntegrationsSettingsPage()),
                  ),
                  _SettingsNavRow(
                    icon: settings.uiStyle == AppUiStyle.aurora
                        ? Broken.cpu
                        : settings.uiStyle == AppUiStyle.mornye
                            ? CupertinoIcons.cube_box_fill
                            : Icons.extension_outlined,
                    badgeColor: const Color(0xFFFF9500),
                    title: strings.addonsAndSources,
                    subtitle:
                        strings.installedCount(addons.installedAddons.length),
                    isDark: isDark,
                    onTap: () => _open(context, const AddonsScreen()),
                  ),
                  _SettingsNavRow(
                    icon: settings.uiStyle == AppUiStyle.aurora
                        ? Broken.folder_2
                        : settings.uiStyle == AppUiStyle.mornye
                            ? CupertinoIcons.folder_fill
                            : Icons.folder_outlined,
                    badgeColor: const Color(0xFF30B0C7),
                    title: strings.downloadsAndStorage,
                    subtitle:
                        '${settings.downloadedCount} ${strings.downloads.toLowerCase()}${streamCache.isSupported ? ' · ${streamCache.entryCount} ${strings.cache.toLowerCase()}' : ''}',
                    isDark: isDark,
                    onTap: () => _open(context, const _StorageSettingsPage()),
                  ),
                  _SettingsNavRow(
                    icon: Icons.devices_other_outlined,
                    badgeColor: const Color(0xFF34C759),
                    title: strings.devicesAndBackup,
                    subtitle: strings.devicesAndBackupSub,
                    isDark: isDark,
                    onTap: () =>
                        _open(context, const _BackupRestoreSettingsPage()),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _SettingsSection(
                title: strings.about,
                isDark: isDark,
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.info_outline_rounded,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                    title: Text(
                      '${strings.versionLabel} ${UpdateService.currentVersion} (Flutter)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'BeatBoss · Cross-platform modular music player',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ),
                  if (!kIsWeb) ...[
                    Builder(
                      builder: (context) {
                        final updater = context.watch<UpdateService>();
                        final available = updater.availableUpdate;
                        final isChecking =
                            updater.status == UpdateStatus.checking;
                        final subtitle = isChecking
                            ? strings.checkingUpdates
                            : available != null
                                ? strings.updateAvailableVer(available.version)
                                : strings.checkNewReleases;
                        return ListTile(
                          leading: Icon(
                            Icons.system_update_rounded,
                            color: available != null
                                ? AppTheme.primaryGreen
                                : (isDark ? Colors.white70 : Colors.black54),
                          ),
                          title: Text(
                            strings.appUpdates,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 12,
                              color: available != null
                                  ? AppTheme.primaryGreen
                                  : (isDark ? Colors.white54 : Colors.black54),
                            ),
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: isChecking
                                ? null
                                : () =>
                                    _handleCheckForUpdates(context, updater),
                            child: isChecking
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    available != null
                                        ? strings.updateNow
                                        : strings.checkForUpdates,
                                  ),
                          ),
                          onTap: isChecking
                              ? null
                              : () => _handleCheckForUpdates(context, updater),
                        );
                      },
                    ),
                    ListTile(
                      leading: Icon(
                        Icons.bug_report_outlined,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                      title: Text(
                        strings.crashAndAppLogs,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        settings.enableDiagnosticLogging
                            ? 'Active · view or export local logs'
                            : 'Off · enable on demand to capture crashes',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white54 : Colors.black54,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: isDark ? Colors.white54 : Colors.black45,
                      ),
                      onTap: () => _open(context, const BeatBossLogsScreen()),
                    ),
                  ],
                  ListTile(
                    leading: Icon(
                      Icons.code_rounded,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                    title: Text(
                      strings.sourceRepository,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'github.com/TheVolecitor/BeatBoss · CC BY-NC 4.0',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                      color: isDark ? Colors.white54 : Colors.black45,
                    ),
                    onTap: () => launchUrl(
                      Uri.parse('https://github.com/TheVolecitor/BeatBoss'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.description_outlined,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                    title: const Text(
                      'Open Source Licenses',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      'Flutter modules, third-party packages & pub.dev links',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: isDark ? Colors.white54 : Colors.black45,
                    ),
                    onTap: () =>
                        _open(context, const _OpenSourceLicensesPage()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleCheckForUpdates(
    BuildContext context,
    UpdateService updater,
  ) async {
    final info = await updater.checkForUpdates(force: true, silent: false);
    if (!context.mounted) return;
    if (info != null) {
      await showUpdateDialog(context);
    } else if (updater.status == UpdateStatus.upToDate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You are on the latest version (v${UpdateService.currentVersion}).',
          ),
        ),
      );
    } else if (updater.status == UpdateStatus.error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Update check failed: ${updater.errorMessage ?? 'Unknown error'}',
          ),
        ),
      );
    }
  }

  void _showAddWidgetSheet(BuildContext context, bool isDark) {
    final options = [
      (
        size: 'small',
        title: 'Compact (4×1)',
        subtitle: 'Cover art, track & artist, prev/play/next',
        icon: Icons.view_agenda_outlined,
      ),
      (
        size: 'square',
        title: 'Square (2×2)',
        subtitle: 'Compact square card with art, title, and controls',
        icon: Icons.crop_square_rounded,
      ),
      (
        size: 'medium',
        title: 'Player (4×2)',
        subtitle: 'Larger cover art, album info, and controls',
        icon: Icons.crop_16_9_outlined,
      ),
      (
        size: 'large',
        title: 'Large (4×3)',
        subtitle: 'Full card with large artwork and controls',
        icon: Icons.dashboard_outlined,
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? AppTheme.darkCard : AppTheme.lightCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add BeatBoss Widget',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose a widget size to pin to your home screen',
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
              const SizedBox(height: 12),
              for (final opt in options)
                ListTile(
                  leading: Icon(opt.icon, color: AppTheme.primaryGreen),
                  title: Text(opt.title),
                  subtitle: Text(opt.subtitle),
                  trailing: const Icon(Icons.add_circle_outline_rounded),
                  onTap: () async {
                    Navigator.pop(sheetCtx);
                    final pinned =
                        await AndroidHomeWidgetService.requestPinWidget(
                            opt.size);
                    if (!context.mounted) return;
                    if (!pinned) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Long-press your home screen → Widgets → BeatBoss to add it.',
                          ),
                        ),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsNavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isDark;
  final VoidCallback onTap;
  final Color? badgeColor;

  const _SettingsNavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isDark,
    required this.onTap,
    this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final scheme = Theme.of(context).colorScheme;

    if (uiStyle == AppUiStyle.aurora) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: Center(
                  child: Icon(icon, color: scheme.primary, size: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Broken.arrow_right_3,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      );
    }

    if (uiStyle == AppUiStyle.liquid) {
      return GlassListTile(
        leading: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: badgeColor ?? scheme.primary,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: Colors.white, size: 17),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.white54 : Colors.black54,
          ),
        ),
        trailing: GlassListTile.chevron,
        onTap: onTap,
      );
    }

    if (uiStyle == AppUiStyle.mornye) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: badgeColor ?? scheme.primary,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: Colors.white, size: 17),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: isDark ? Colors.white38 : Colors.black38,
              ),
            ],
          ),
        ),
      );
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Icon(
        icon,
        color: isDark ? Colors.white70 : Colors.black54,
        size: 22,
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: isDark ? Colors.white : Colors.black,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          color: isDark ? Colors.white54 : Colors.black54,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: isDark ? Colors.white30 : Colors.black26,
      ),
      onTap: onTap,
    );
  }
}

class _SettingsPageScaffold extends StatefulWidget {
  final String title;
  final List<Widget> children;

  const _SettingsPageScaffold({
    required this.title,
    required this.children,
  });

  @override
  State<_SettingsPageScaffold> createState() => _SettingsPageScaffoldState();
}

class _SettingsPageScaffoldState extends State<_SettingsPageScaffold> {
  final FocusScopeNode _bodyScope = FocusScopeNode(debugLabel: 'settings_body');
  final FocusNode _backFocusNode =
      FocusNode(debugLabel: TvFocusable.focusDebugLabel);
  static const String _hGroupPrefix = 'tv_hgroup_';
  static const String _themeGridLabel = '${_hGroupPrefix}theme_grid';

  @override
  void initState() {
    super.initState();
    if (DeviceSpec.isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_focusTopEntry() && Navigator.canPop(context)) {
          _backFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _bodyScope.dispose();
    _backFocusNode.dispose();
    super.dispose();
  }

  /// Linear focus order using Flutter's WidgetOrderTraversalPolicy traversal.
  /// Every row/control inside _bodyScope is mounted in a Column inside
  /// SingleChildScrollView (never lazy ListView), so indices are 100% stable.
  List<FocusNode> _orderedBodyCandidates() {
    final raw = _bodyScope.traversalDescendants
        .where((n) => n.canRequestFocus && n is! FocusScopeNode)
        .toList();
    final rawSet = raw.toSet();
    return raw
        .where((n) => !n.ancestors.any((a) => rawSet.contains(a)))
        .toList();
  }

  String? _horizontalGroupId(FocusNode node) {
    final lbl = node.debugLabel;
    if (lbl != null && lbl.startsWith(_hGroupPrefix)) return lbl;
    for (final a in node.ancestors) {
      final aLbl = a.debugLabel;
      if (aLbl != null && aLbl.startsWith(_hGroupPrefix)) return aLbl;
    }
    return null;
  }

  void _focusNodeAndScroll(FocusNode target) {
    target.requestFocus();
    final ctx = target.context;
    if (ctx != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (ctx.mounted && Scrollable.maybeOf(ctx) != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.35,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  bool _focusTopEntry() {
    final candidates = _orderedBodyCandidates();
    if (candidates.isEmpty) return false;
    candidates.first.requestFocus();
    return true;
  }

  void _handleDirectionalFocus(DirectionalFocusIntent intent) {
    final primary = FocusManager.instance.primaryFocus;
    final dir = intent.direction;
    final candidates = _orderedBodyCandidates();
    final insideBody = primary != null &&
        (primary == _bodyScope || primary.ancestors.contains(_bodyScope));

    if (dir == TraversalDirection.left || dir == TraversalDirection.right) {
      if (insideBody) {
        final curGroup = _horizontalGroupId(primary);
        if (curGroup != null) {
          final groupNodes = candidates
              .where((n) => _horizontalGroupId(n) == curGroup)
              .toList();
          final gIdx = groupNodes.indexWhere(
            (n) =>
                n == primary ||
                primary.ancestors.contains(n) ||
                n.descendants.contains(primary),
          );
          if (gIdx != -1) {
            final nextGIdx = dir == TraversalDirection.right
                ? (gIdx + 1).clamp(0, groupNodes.length - 1)
                : (gIdx - 1).clamp(0, groupNodes.length - 1);
            if (nextGIdx != gIdx) {
              _focusNodeAndScroll(groupNodes[nextGIdx]);
            }
          }
          return;
        }
      }
      primary?.focusInDirection(dir);
      return;
    }

    final isDown = dir == TraversalDirection.down;

    if (!insideBody) {
      if (isDown && candidates.isNotEmpty) {
        _focusNodeAndScroll(candidates.first);
      }
      return;
    }

    if (candidates.isEmpty) return;

    final idx = candidates.indexWhere(
      (n) =>
          n == primary ||
          primary.ancestors.contains(n) ||
          n.descendants.contains(primary),
    );
    if (idx == -1) {
      if (isDown) {
        _focusNodeAndScroll(candidates.first);
      } else if (Navigator.canPop(context)) {
        _backFocusNode.requestFocus();
      }
      return;
    }

    final curGroup = _horizontalGroupId(candidates[idx]);

    if (isDown) {
      var nextIdx = idx + 1;
      if (curGroup != null) {
        while (nextIdx < candidates.length &&
            _horizontalGroupId(candidates[nextIdx]) == curGroup) {
          nextIdx++;
        }
      }
      if (nextIdx < candidates.length) {
        _focusNodeAndScroll(candidates[nextIdx]);
      }
      return;
    }

    // TraversalDirection.up
    var prevIdx = idx - 1;
    if (curGroup != null) {
      while (
          prevIdx >= 0 && _horizontalGroupId(candidates[prevIdx]) == curGroup) {
        prevIdx--;
      }
    }
    if (prevIdx >= 0) {
      final targetGroup = _horizontalGroupId(candidates[prevIdx]);
      if (targetGroup != null) {
        while (prevIdx > 0 &&
            _horizontalGroupId(candidates[prevIdx - 1]) == targetGroup) {
          prevIdx--;
        }
      }
      _focusNodeAndScroll(candidates[prevIdx]);
    } else if (Navigator.canPop(context)) {
      _backFocusNode.requestFocus();
    }
  }

  Widget _wrapTvBody(Widget scrollable) {
    if (!DeviceSpec.isTv) return scrollable;
    return FocusScope(
      node: _bodyScope,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: scrollable,
      ),
    );
  }

  Widget _wrapTvActions(Widget page) {
    if (!DeviceSpec.isTv) return page;
    return Actions(
      actions: <Type, Action<Intent>>{
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (intent) {
            _handleDirectionalFocus(intent);
            return null;
          },
        ),
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape &&
              Navigator.canPop(context)) {
            Navigator.of(context).maybePop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: page,
      ),
    );
  }

  Widget _buildTvBackButton(BuildContext context, {required bool isLiquid}) {
    final icon = Icon(
      isLiquid ? CupertinoIcons.back : Icons.arrow_back_rounded,
    );
    if (!DeviceSpec.isTv) {
      return isLiquid
          ? GlassIconButton(
              icon: icon,
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : IconButton(
              icon: icon,
              onPressed: () => Navigator.of(context).maybePop(),
            );
    }
    return TvFocusable(
      focusNode: _backFocusNode,
      showBorder: false,
      radius: 22,
      onActivate: () => Navigator.of(context).maybePop(),
      child: isLiquid
          ? GlassIconButton(
              icon: icon,
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : IconButton(
              icon: icon,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);
    if (uiStyle == AppUiStyle.liquid) {
      final liquidPage = GlassScaffold(
        backgroundColor: LiquidGlassTheme.scaffoldBackground(isDark),
        appBar: GlassAppBar(
          surfaceStyle: GlassAppBarSurfaceStyle.transparent,
          leading: Navigator.canPop(context)
              ? _buildTvBackButton(context, isLiquid: true)
              : null,
          title: Text(widget.title,
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        body: Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: _wrapTvBody(
                SilkyScroll(
                  builder: (context, controller, physics, _) {
                    final safePad = MediaQuery.paddingOf(context);
                    final viewTop = MediaQuery.viewPaddingOf(context).top;
                    final baseTop =
                        safePad.top > viewTop ? safePad.top : viewTop;
                    final topOffset = safePad.top > viewTop + 36
                        ? safePad.top + 12.0
                        : baseTop + 68.0;
                    return SingleChildScrollView(
                      controller: controller,
                      physics: physics,
                      padding: EdgeInsets.fromLTRB(
                        20,
                        topOffset,
                        20,
                        safePad.bottom + 40,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: widget.children,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      return _wrapTvActions(liquidPage);
    }

    final page = Scaffold(
      appBar: AppBar(
        leading: Navigator.canPop(context)
            ? _buildTvBackButton(context, isLiquid: false)
            : null,
        title: Text(widget.title,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: _wrapTvBody(
            SilkyScroll(
              builder: (context, controller, physics, _) =>
                  SingleChildScrollView(
                controller: controller,
                physics: physics,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return _wrapTvActions(page);
  }
}

// ========== APPEARANCE SUBPAGE ==========

class _AppearanceSettingsPage extends StatefulWidget {
  const _AppearanceSettingsPage();

  @override
  State<_AppearanceSettingsPage> createState() =>
      _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<_AppearanceSettingsPage> {
  Future<void> _showCustomAccentPicker(
    BuildContext context,
    SettingsService settings,
    Color initialColor,
  ) async {
    var picked = initialColor;
    final s = AppStrings.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.customColor),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: picked,
            onColorChanged: (color) => picked = color,
            enableAlpha: false,
            hexInputBar: true,
            pickerAreaHeightPercent: 0.7,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              settings.setAccentColor(picked.toARGB32());
              Navigator.of(ctx).pop();
            },
            child: Text(s.apply),
          ),
        ],
      ),
    );
  }

  int _previewValue = 420;
  bool _importingFont = false;

  Future<void> _pickAndImportFont(SettingsService settings) async {
    if (_importingFont) return;
    setState(() => _importingFont = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['ttf', 'otf'],
        withData: kIsWeb,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final entry = await settings.importCustomFont(
        fileName: file.name,
        sourcePath: file.path,
        bytes: file.bytes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            entry != null
                ? 'Imported & applied "${entry.name}"'
                : 'Could not load font file "${file.name}"',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _importingFont = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final s = AppStrings.of(context);
    final isDark = settings.isDarkMode;

    return _SettingsPageScaffold(
      title: s.appearance,
      children: [
        _SettingsSection(
          title: s.themeAndColors,
          isDark: isDark,
          children: [
            ThemeStylePickerGrid(
              selected: settings.uiStyle,
              isDark: isDark,
              focusDebugLabel: _SettingsPageScaffoldState._themeGridLabel,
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
                  settings
                      .setAccentColor(MonolithTheme.defaultAccent.toARGB32());
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.brightness_auto_outlined),
              title: Text(s.darkMode),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: [
                      const ButtonSegment(
                        value: 'system',
                        label: Text('System'),
                      ),
                      ButtonSegment(
                        value: 'light',
                        label: Text(s.lightLabel),
                      ),
                      ButtonSegment(
                        value: 'dark',
                        label: Text(s.darkLabel),
                      ),
                    ],
                    selected: {
                      const {'system', 'light', 'dark'}.contains(settings.theme)
                          ? settings.theme
                          : 'system',
                    },
                    onSelectionChanged: (sel) => settings.setTheme(sel.first),
                  ),
                ),
              ),
            ),
            if (!settings.simpleSettingsMode &&
                !kIsWeb &&
                !DeviceSpec.isTv &&
                (PlatformHelper.isWindows ||
                    PlatformHelper.isLinux ||
                    PlatformHelper.isMacOS))
              ListTile(
                leading: const Icon(Icons.aspect_ratio_rounded),
                title: const Text('UI Scale'),
                subtitle: _TvSafeSlider(
                  value: (settings.uiScale <= 0.0 ? 1.0 : settings.uiScale)
                      .clamp(0.75, 2.0),
                  min: 0.75,
                  max: 2.0,
                  divisions: 25, // snaps in 0.05x steps
                  activeColor: AppTheme.primaryGreen,
                  onChanged: (v) {
                    final snapped = (v * 20).round() / 20.0;
                    settings.setUiScale(snapped);
                  },
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      settings.uiScale <= 0.0
                          ? 'Auto'
                          : '${settings.uiScale.toStringAsFixed(2)}x',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (settings.uiScale > 0.0) ...[
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () => settings.setUiScale(0.0),
                        child: const Text('Auto'),
                      ),
                    ],
                  ],
                ),
              ),
            if (!settings.simpleSettingsMode)
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: Text(s.dynamicPlayerColors),
                subtitle: Text(s.dynamicPlayerColorsSub),
                trailing: _ThemedSwitch(
                  value: settings.useDynamicPlayerColors,
                  onChanged: (v) => settings.setUseDynamicPlayerColors(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
            ListTile(
              leading: const Icon(Icons.dock_outlined),
              title: const Text('Hide dock when scrolling'),
              subtitle: const Text(
                'Collapse the bottom navigation dock while scrolling, keeping only the miniplayer',
              ),
              trailing: _ThemedSwitch(
                value: settings.hideDockOnScroll,
                onChanged: (v) => settings.setHideDockOnScroll(v),
                activeThumbColor: AppTheme.primaryGreen,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: Text(s.accentColor),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: _TvHorizontalGroup(
                  groupId: 'accent_colors',
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final preset in AppTheme.accentPresets)
                        Material(
                          type: MaterialType.transparency,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => settings
                                .setAccentColor(preset.color.toARGB32()),
                            child: Tooltip(
                              message: preset.name,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: preset.color,
                                  shape: BoxShape.circle,
                                  border: settings.accentColorValue ==
                                          preset.color.toARGB32()
                                      ? Border.all(
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black,
                                          width: 2.5,
                                        )
                                      : null,
                                ),
                                child: settings.accentColorValue ==
                                        preset.color.toARGB32()
                                    ? const Icon(Icons.check,
                                        size: 15, color: Colors.black)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      Builder(
                        builder: (context) {
                          final isCustom = !AppTheme.accentPresets.any(
                            (p) =>
                                p.color.toARGB32() == settings.accentColorValue,
                          );
                          final currentColor = Color(settings.accentColorValue);
                          return Material(
                            type: MaterialType.transparency,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _showCustomAccentPicker(
                                context,
                                settings,
                                currentColor,
                              ),
                              child: Tooltip(
                                message: 'Custom Color',
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: isCustom
                                        ? currentColor
                                        : (isDark
                                            ? Colors.white
                                                .withValues(alpha: 0.1)
                                            : Colors.black
                                                .withValues(alpha: 0.08)),
                                    shape: BoxShape.circle,
                                    border: isCustom
                                        ? Border.all(
                                            color: isDark
                                                ? Colors.white
                                                : Colors.black,
                                            width: 2.5,
                                          )
                                        : Border.all(
                                            color: isDark
                                                ? Colors.white24
                                                : Colors.black26,
                                            width: 1,
                                          ),
                                  ),
                                  child: Icon(
                                    Icons.colorize_rounded,
                                    size: 15,
                                    color: isCustom
                                        ? (currentColor.computeLuminance() > 0.5
                                            ? Colors.black
                                            : Colors.white)
                                        : (isDark
                                            ? Colors.white70
                                            : Colors.black54),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _buildResponsiveDropdownTile<String>(
              context: context,
              isDark: isDark,
              icon: Icons.language_rounded,
              title: AppStrings.of(context).languageSettingTitle,
              subtitle: AppStrings.of(context).languageSettingSubtitle,
              value: AppStrings.supportedLanguages
                      .any((l) => l.code == settings.localeCode)
                  ? settings.localeCode
                  : 'en',
              dropdownColor: isDark ? const Color(0xFF282828) : Colors.white,
              selectedLabels: [
                for (final lang in AppStrings.supportedLanguages)
                  lang.displayLabel,
              ],
              items: [
                for (final lang in AppStrings.supportedLanguages)
                  DropdownMenuItem(
                    value: lang.code,
                    child: Text(lang.displayLabel),
                  ),
              ],
              onChanged: (code) {
                if (code != null) settings.setLocaleCode(code);
              },
            ),
          ],
        ),
        if (!settings.simpleSettingsMode) ...[
          const SizedBox(height: 20),
          _SettingsSection(
            title: s.typographyAndFonts,
            isDark: isDark,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.035),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.07),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Now Playing - BeatBoss',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : Colors.black,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color:
                                  AppTheme.primaryGreen.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${(settings.fontScale * 100).round()}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryGreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'The quick brown fox jumps over the lazy dog • 123456',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.format_size_rounded,
                          size: 18,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          s.textSize,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black,
                          ),
                        ),
                        const Spacer(),
                        if ((settings.fontScale - 1.0).abs() > 0.01)
                          TextButton.icon(
                            onPressed: () => settings.setFontScale(1.0),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            icon:
                                const Icon(Icons.restart_alt_rounded, size: 15),
                            label: Text(s.reset),
                          ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          'A',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white54 : Colors.black54,
                          ),
                        ),
                        Expanded(
                          child: _TvSafeSlider(
                            value: settings.fontScale,
                            min: 0.80,
                            max: 1.40,
                            divisions: 12,
                            activeColor: AppTheme.primaryGreen,
                            onChanged: (v) => settings.setFontScale(v),
                          ),
                        ),
                        Text(
                          'A',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white70 : Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: 0.06),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          s.appFont,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _importingFont
                              ? null
                              : () => _pickAndImportFont(settings),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                          ),
                          icon: _importingFont
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.add_rounded, size: 17),
                          label: Text(
                            _importingFont ? 'Importing...' : s.importFont,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _TvHorizontalGroup(
                      groupId: 'font_family',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in SettingsService.builtInFonts)
                            _FontOptionCard(
                              label: preset.label,
                              fontFamily: preset.family,
                              selected: settings.fontFamily == preset.family,
                              isDark: isDark,
                              onTap: () =>
                                  settings.setFontFamily(preset.family),
                            ),
                          for (final custom in settings.customFonts)
                            _FontOptionCard(
                              label: custom.name,
                              fontFamily: custom.family,
                              selected: settings.fontFamily == custom.family,
                              isDark: isDark,
                              onTap: () =>
                                  settings.setFontFamily(custom.family),
                              onDelete: () =>
                                  settings.removeCustomFont(custom.family),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsSection(
            title: s.fullscreenPlayerAndSeekbar,
            isDark: isDark,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.seekbarStyle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: PlayerSeekBar(
                        style: settings.seekbarStyle,
                        value: _previewValue,
                        bufferedValue: 740,
                        seed: 'settings_preview',
                        isDark: isDark,
                        isPlaying: true,
                        trackHeight: settings.seekbarHeight,
                        wavyAmplitude: settings.wavyAmplitude,
                        onChanged: (v) => setState(() => _previewValue = v),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _TvHorizontalGroup(
                      groupId: 'seekbar_style',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final style in PlayerSeekBar.styles)
                            ChoiceChip(
                              label: Text(style.label),
                              selected: settings.seekbarStyle == style.id,
                              selectedColor: AppTheme.primaryGreen
                                  .withValues(alpha: isDark ? 0.22 : 0.18),
                              labelStyle: TextStyle(
                                fontWeight: settings.seekbarStyle == style.id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: settings.seekbarStyle == style.id
                                    ? AppTheme.primaryGreen
                                    : (isDark
                                        ? Colors.white70
                                        : Colors.black87),
                              ),
                              onSelected: (_) =>
                                  settings.setSeekbarStyle(style.id),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.line_weight_rounded),
                title: Text(s.seekbarThickness),
                subtitle:
                    Text('${settings.seekbarHeight.toStringAsFixed(1)} px'),
                trailing: SizedBox(
                  width: 150,
                  child: _TvSafeSlider(
                    value: settings.seekbarHeight,
                    min: 2.0,
                    max: 6.0,
                    divisions: 8,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (v) => settings.setSeekbarHeight(v),
                  ),
                ),
              ),
              if (settings.seekbarStyle == 'wavy')
                ListTile(
                  leading: const Icon(Icons.waves_rounded),
                  title: Text(s.wavySquiggleHeight),
                  subtitle:
                      Text('${settings.wavyAmplitude.toStringAsFixed(1)} px'),
                  trailing: SizedBox(
                    width: 150,
                    child: _TvSafeSlider(
                      value: settings.wavyAmplitude,
                      min: 1.5,
                      max: 6.0,
                      divisions: 9,
                      activeColor: AppTheme.primaryGreen,
                      onChanged: (v) => settings.setWavyAmplitude(v),
                    ),
                  ),
                ),
              if (!kIsWeb)
                _buildResponsiveDropdownTile<String>(
                  context: context,
                  isDark: isDark,
                  icon: Icons.graphic_eq_rounded,
                  title: 'Audio Visualiser',
                  subtitle:
                      AudioVisualizerView.labelFor(settings.visualizerStyle),
                  value: AudioVisualizerView.styles
                          .any((st) => st.id == settings.visualizerStyle)
                      ? settings.visualizerStyle
                      : AudioVisualizerView.styles.first.id,
                  items: [
                    for (final style in AudioVisualizerView.styles)
                      DropdownMenuItem<String>(
                        value: style.id,
                        child: Text(style.label),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) settings.setVisualizerStyle(v);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.rounded_corner_rounded),
                title: Text(s.coverArtCorners),
                subtitle: Text(s.coverArtCornersSub),
                trailing: DropdownButton<double>(
                  value:
                      const [6.0, 16.0, 26.0].contains(settings.playerArtRadius)
                          ? settings.playerArtRadius
                          : 16.0,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(value: 6.0, child: Text(s.sharp)),
                    DropdownMenuItem(value: 16.0, child: Text(s.rounded)),
                    DropdownMenuItem(value: 26.0, child: Text(s.soft)),
                  ],
                  onChanged: (v) {
                    if (v != null) settings.setPlayerArtRadius(v);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.layers_outlined),
                title: Text(s.coverArtShadow),
                subtitle: Text(s.coverArtShadowSub),
                trailing: _ThemedSwitch(
                  value: settings.playerArtShadow,
                  onChanged: (v) => settings.setPlayerArtShadow(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.wallpaper_outlined),
                title: Text(s.blurredBackdrop),
                subtitle: Text(s.blurredBackdropSub),
                trailing: _ThemedSwitch(
                  value: settings.playerShowBgArt,
                  onChanged: (v) => settings.setPlayerShowBgArt(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.motion_photos_on_outlined),
                title: Text(s.animatedCoverArt),
                subtitle: Text(s.animatedCoverArtSub),
                trailing: _ThemedSwitch(
                  value: settings.animatedCoverArt,
                  onChanged: (v) => settings.setAnimatedCoverArt(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.blur_on_outlined),
                title: Text(s.backgroundBlur),
                subtitle: Text('${settings.playerBgBlur.round()} px'),
                trailing: SizedBox(
                  width: 150,
                  child: _TvSafeSlider(
                    value: settings.playerBgBlur,
                    min: 0,
                    max: 90,
                    divisions: 9,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (v) => settings.setPlayerBgBlur(v),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.opacity_outlined),
                title: Text(s.backdropDim),
                subtitle:
                    Text('${(settings.playerGradientOpacity * 100).round()}%'),
                trailing: SizedBox(
                  width: 150,
                  child: _TvSafeSlider(
                    value: settings.playerGradientOpacity,
                    min: 0.35,
                    max: 0.95,
                    divisions: 12,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (v) => settings.setPlayerGradientOpacity(v),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsSection(
            title: s.listsCardsLyrics,
            isDark: isDark,
            children: [
              ListTile(
                leading: const Icon(Icons.text_rotation_none_rounded),
                title: Text(s.marqueeTitle),
                subtitle: Text(s.marqueeSub),
                trailing: _ThemedSwitch(
                  value: settings.enableMarquee,
                  onChanged: (v) => settings.setEnableMarquee(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.speed_rounded),
                title: Text(s.highFpsMode),
                subtitle: Text(s.highFpsModeSub),
                trailing: _ThemedSwitch(
                  value: settings.highFpsMode,
                  onChanged: (v) => settings.setHighFpsMode(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.density_small_rounded),
                title: Text(s.compactTrackLists),
                subtitle: Text(s.compactTrackListsSub),
                trailing: _ThemedSwitch(
                  value: settings.compactTrackList,
                  onChanged: (v) => settings.setCompactTrackList(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(s.showTrackArt),
                subtitle: Text(s.showTrackArtSub),
                trailing: _ThemedSwitch(
                  value: settings.showTrackArtInLists,
                  onChanged: (v) => settings.setShowTrackArtInLists(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.high_quality_outlined),
                title: Text(s.showQualityBadges),
                subtitle: Text(s.showQualityBadgesSub),
                trailing: _ThemedSwitch(
                  value: settings.showQualityBadges,
                  onChanged: (v) => settings.setShowQualityBadges(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.subtitles_outlined),
                title: Text(s.wordSyncedLyrics),
                subtitle: Text(s.wordSyncedLyricsSub),
                trailing: _ThemedSwitch(
                  value: settings.wordSyncedLyrics,
                  onChanged: (v) => settings.setWordSyncedLyrics(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.crop_square_rounded),
                title: Text(s.cardCornerRadius),
                subtitle: Text(s.cardCornerRadiusSub),
                trailing: DropdownButton<double>(
                  value: const [4.0, 12.0, 20.0].contains(settings.cardRadius)
                      ? settings.cardRadius
                      : 12.0,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(value: 4.0, child: Text(s.sharp)),
                    DropdownMenuItem(value: 12.0, child: Text(s.defaultLabel)),
                    DropdownMenuItem(value: 20.0, child: Text(s.soft)),
                  ],
                  onChanged: (v) {
                    if (v != null) settings.setCardRadius(v);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded),
                title: Text(s.lyricsTextSize),
                subtitle: Text(
                    '${settings.lyricsFontSize.round()} pt / ${(settings.lyricsFontSize + 8).round()} pt'),
                trailing: SizedBox(
                  width: 150,
                  child: _TvSafeSlider(
                    value: settings.lyricsFontSize,
                    min: 14,
                    max: 28,
                    divisions: 7,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (v) => settings.setLyricsFontSize(v),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.format_align_center_rounded),
                title: Text(s.centerAlignLyrics),
                subtitle: Text(settings.lyricsCentered
                    ? s.centeredKaraoke
                    : s.leftAlignedLyrics),
                trailing: _ThemedSwitch(
                  value: settings.lyricsCentered,
                  onChanged: (v) => settings.setLyricsCentered(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.contrast_outlined),
                title: Text(s.inactiveLyricsBrightness),
                subtitle: Text(
                    '${(settings.lyricsDimOpacity * 100).round()}% opacity for non-active lines'),
                trailing: SizedBox(
                  width: 150,
                  child: _TvSafeSlider(
                    value: settings.lyricsDimOpacity,
                    min: 0.10,
                    max: 0.55,
                    divisions: 9,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (v) => settings.setLyricsDimOpacity(v),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.translate_rounded),
                title: const Text('Side-by-Side Transliteration'),
                subtitle: const Text(
                  'Show original lyrics slightly dimmed above transliterated lines',
                ),
                trailing: _ThemedSwitch(
                  value: settings.lyricsDualScript,
                  onChanged: (v) => settings.setLyricsDualScript(v),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// ========== GENERAL & PLAYBACK SUBPAGE ==========

class _GeneralSettingsPage extends StatelessWidget {
  const _GeneralSettingsPage();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final s = AppStrings.of(context);

    return _SettingsPageScaffold(
      title: s.generalAndPlayback,
      children: [
        if (!kIsWeb) ...[
          _SettingsSection(
            title: s.audioOutputAndEq,
            isDark: isDark,
            children: [
              _SettingsNavRow(
                icon: Icons.surround_sound_outlined,
                title: 'Immersive 3D Audio',
                subtitle: settings.bitPerfectMode
                    ? s.bypassedBitPerfect
                    : 'Binaural Convolver · ${settings.hrirEnabled ? '${s.onLabel} (${settings.hrirName ?? 'bbspatial.wav'})' : s.offLabel}',
                isDark: isDark,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const HrirSettingsPage()),
                ),
              ),
              _SettingsNavRow(
                icon: Icons.equalizer_outlined,
                title: s.equalizer,
                subtitle: settings.bitPerfectMode
                    ? s.bypassedBitPerfect
                    : (settings.equalizerEnabled
                        ? '${s.onLabel} · ${settings.equalizerPreset}'
                        : s.offLabel),
                isDark: isDark,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const _EqualizerSettingsPage()),
                ),
              ),
              if (!settings.simpleSettingsMode) ...[
                ListTile(
                  leading: const Icon(Icons.high_quality_outlined),
                  title: Text(s.bitPerfectMode),
                  subtitle: Text(s.bitPerfectModeSub),
                  trailing: _ThemedSwitch(
                    value: settings.bitPerfectMode,
                    onChanged: (val) => settings.setBitPerfectMode(val),
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: !settings.bitPerfectMode,
                  leading: const Icon(Icons.graphic_eq_rounded),
                  title: const Text('Loudness Normalization'),
                  subtitle: Text(
                    settings.bitPerfectMode
                        ? s.bypassedBitPerfect
                        : 'Balance volume across tracks & sources (EBU R128)',
                  ),
                  trailing: _ThemedSwitch(
                    value: settings.loudnessNormalization &&
                        !settings.bitPerfectMode,
                    onChanged: settings.bitPerfectMode
                        ? null
                        : (val) => settings.setLoudnessNormalization(val),
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                _buildResponsiveDropdownTile<String>(
                  context: context,
                  isDark: isDark,
                  icon: Icons.speaker_outlined,
                  title: s.audioOutputDriver,
                  subtitle: settings.audioDriver == 'auto'
                      ? s.autoRecommended
                      : settings.audioDriver,
                  value: settings.audioDriver,
                  dropdownColor:
                      isDark ? const Color(0xFF282828) : Colors.white,
                  selectedLabels: [
                    s.autoLabel,
                    'WASAPI',
                    'CoreAudio',
                    'PipeWire',
                    'PulseAudio',
                    'ALSA',
                    'AAudio',
                  ],
                  items: [
                    DropdownMenuItem(value: 'auto', child: Text(s.autoLabel)),
                    const DropdownMenuItem(
                        value: 'wasapi', child: Text('WASAPI (Windows)')),
                    const DropdownMenuItem(
                        value: 'coreaudio',
                        child: Text('CoreAudio (macOS/iOS)')),
                    const DropdownMenuItem(
                        value: 'pipewire', child: Text('PipeWire (Linux)')),
                    const DropdownMenuItem(
                        value: 'pulse', child: Text('PulseAudio (Linux)')),
                    const DropdownMenuItem(
                        value: 'alsa', child: Text('ALSA (Linux)')),
                    const DropdownMenuItem(
                        value: 'aaudio', child: Text('AAudio (Android)')),
                  ],
                  onChanged: (val) {
                    if (val != null) settings.setAudioDriver(val);
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
        ],
        _SettingsSection(
          title: s.playbackSection,
          isDark: isDark,
          children: [
            Consumer<AudioPlayerService>(
              builder: (context, player, _) {
                final rem = player.sleepTimerRemaining;
                final sub = rem != null
                    ? '${rem.inMinutes}:${(rem.inSeconds % 60).toString().padLeft(2, '0')} remaining'
                    : (player.sleepAfterCurrentTrack
                        ? 'Stops after current track'
                        : s.offLabel);
                return ListTile(
                  leading: Icon(
                    player.isSleepTimerActive
                        ? Icons.bedtime_rounded
                        : Icons.bedtime_outlined,
                    color: player.isSleepTimerActive
                        ? AppTheme.primaryGreen
                        : null,
                  ),
                  title: const Text('Sleep Timer'),
                  subtitle: Text(sub),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showSleepTimerSheet(context),
                );
              },
            ),
            if (!settings.simpleSettingsMode) ...[
              ListTile(
                leading: const Icon(Icons.bolt),
                title: Text(s.instantTrackSwitching),
                subtitle: Text(s.instantTrackSwitchingSub),
                trailing: _ThemedSwitch(
                  value: settings.enablePrefetch,
                  onChanged: (val) => settings.setEnablePrefetch(val),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              if (settings.enablePrefetch)
                ListTile(
                  leading: const SizedBox(width: 24),
                  title: Text(s.prefetchDuration),
                  subtitle: Text(s.nSeconds(settings.prefetchDuration)),
                  trailing: _buildStepper(
                    currentValue: settings.prefetchDuration,
                    step: 5,
                    minValue: 0,
                    isDark: isDark,
                    onChanged: (val) => settings.setPrefetchDuration(val),
                  ),
                ),
            ],
            if (!kIsWeb) ...[
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Gapless Playback'),
                subtitle: const Text(
                  'Pre-buffer next track for seamless zero-gap transitions',
                ),
                trailing: _ThemedSwitch(
                  value: settings.gaplessPlayback,
                  onChanged: settings.bitPerfectMode
                      ? null
                      : (val) => settings.setGaplessPlayback(val),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              if (!settings.simpleSettingsMode)
                ListTile(
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('Smart Crossfade (AutoMix)'),
                  subtitle: const Text(
                    'Adaptive transitions; keeps gapless flow on same-album tracks',
                  ),
                  trailing: _ThemedSwitch(
                    value: settings.smartCrossfade,
                    onChanged: settings.bitPerfectMode
                        ? null
                        : (val) => settings.setSmartCrossfade(val),
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
              Opacity(
                opacity: (settings.bitPerfectMode || settings.smartCrossfade)
                    ? 0.45
                    : 1.0,
                child: ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: Text(s.crossfadeDuration),
                  subtitle: Text(
                    settings.bitPerfectMode
                        ? s.disabledBitPerfect
                        : settings.smartCrossfade
                            ? 'Disabled while Smart Crossfade (AutoMix) is active'
                            : (settings.crossfadeDuration > 0
                                ? s.nSeconds(settings.crossfadeDuration)
                                : s.offLabel),
                  ),
                  trailing: IgnorePointer(
                    ignoring:
                        settings.bitPerfectMode || settings.smartCrossfade,
                    child: _buildStepper(
                      currentValue: settings.crossfadeDuration,
                      step: 1,
                      minValue: 0,
                      isDark: isDark,
                      onChanged: (val) => settings.setCrossfadeDuration(val),
                    ),
                  ),
                ),
              ),
            ],
            if (!settings.simpleSettingsMode) ...[
              ListTile(
                leading: const Icon(Icons.replay_10),
                title: Text(s.podcastSkipBack),
                subtitle: Text(s.nSeconds(settings.podcastBackwardSeconds)),
                trailing: _buildStepper(
                  currentValue: settings.podcastBackwardSeconds,
                  step: 5,
                  minValue: 5,
                  isDark: isDark,
                  onChanged: (val) => settings.setPodcastBackwardSeconds(val),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.forward_30),
                title: Text(s.podcastSkipForward),
                subtitle: Text(s.nSeconds(settings.podcastForwardSeconds)),
                trailing: _buildStepper(
                  currentValue: settings.podcastForwardSeconds,
                  step: 5,
                  minValue: 5,
                  isDark: isDark,
                  onChanged: (val) => settings.setPodcastForwardSeconds(val),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildStepper({
    required int currentValue,
    required int step,
    required int minValue,
    required bool isDark,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.remove),
          color: isDark ? Colors.white70 : Colors.black87,
          onPressed: currentValue <= minValue
              ? null
              : () => onChanged(currentValue - step),
        ),
        SizedBox(
          width: 35,
          child: Text(
            '$currentValue',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: isDark ? Colors.white : Colors.black,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add),
          color: isDark ? Colors.white70 : Colors.black87,
          onPressed: () => onChanged(currentValue + step),
        ),
      ],
    );
  }
}

Widget _buildResponsiveDropdownTile<T>({
  required BuildContext context,
  required bool isDark,
  required IconData icon,
  required String title,
  required String subtitle,
  required T value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?>? onChanged,
  bool enabled = true,
  Color? dropdownColor,
  List<String>? selectedLabels,
  double trailingMaxWidth = 170,
}) {
  final isCompact = MediaQuery.sizeOf(context).width < 600;
  List<Widget> selectedBuilder(AlignmentGeometry align) => [
        for (var i = 0; i < items.length; i++)
          Align(
            alignment: align,
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: (selectedLabels != null && i < selectedLabels.length)
                  ? Text(selectedLabels[i])
                  : items[i].child,
            ),
          ),
      ];

  return ListTile(
    enabled: enabled,
    leading: Icon(icon),
    title: Text(title),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(subtitle),
        if (isCompact) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.12),
              ),
            ),
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: dropdownColor,
              underline: const SizedBox.shrink(),
              selectedItemBuilder: (_) =>
                  selectedBuilder(AlignmentDirectional.centerStart),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ],
      ],
    ),
    trailing: isCompact
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: trailingMaxWidth),
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              isDense: true,
              dropdownColor: dropdownColor,
              alignment: AlignmentDirectional.centerEnd,
              underline: const SizedBox.shrink(),
              selectedItemBuilder: (_) =>
                  selectedBuilder(AlignmentDirectional.centerEnd),
              items: items,
              onChanged: onChanged,
            ),
          ),
  );
}

// ========== INTEGRATIONS & RECOMMENDATIONS SUBPAGE ==========

class _IntegrationsSettingsPage extends StatelessWidget {
  const _IntegrationsSettingsPage();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final providers = context.read<RecommendationService>().providers;
    final selected = !settings.recSourceEnabled
        ? SettingsService.recSourceOff
        : (providers.any((p) => p.id == settings.recProviderId)
            ? settings.recProviderId
            : providers.first.id);
    final sourceName = context.read<RecommendationService>().active.displayName;
    final s = AppStrings.of(context);

    return _SettingsPageScaffold(
      title: s.integrationsAndRecs,
      children: [
        _SettingsSection(
          title: 'Scrobbling & Accounts',
          isDark: isDark,
          children: [
            _LastFmTile(isDark: isDark),
            _ListenBrainzTile(isDark: isDark),
            if (!kIsWeb) _DiscordAccountTile(isDark: isDark),
          ],
        ),
        const SizedBox(height: 20),
        _SettingsSection(
          title: 'Recommendations',
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.explore_outlined),
              title: const Text('Discovery Page'),
              subtitle: const Text(
                'Show a dedicated Discover tab between Home and Search',
              ),
              trailing: _ThemedSwitch(
                value: settings.discoveryPageEnabled,
                onChanged: (val) => settings.setDiscoveryPageEnabled(val),
                activeThumbColor: AppTheme.primaryGreen,
              ),
            ),
            if (!kIsWeb && settings.discoveryPageEnabled)
              _buildResponsiveDropdownTile<String>(
                context: context,
                isDark: isDark,
                icon: Icons.storefront_outlined,
                title: 'Discovery Storefront',
                subtitle: 'Metadata provider for mood & chart browsing',
                value:
                    DiscoveryProviderId.fromString(settings.discoveryProvider)
                        .name,
                items: [
                  for (final p in DiscoveryProviderId.availableValues)
                    DropdownMenuItem<String>(
                      value: p.name,
                      child: Text(p.label),
                    ),
                ],
                onChanged: (val) async {
                  if (val == null) return;
                  await settings.setDiscoveryProvider(val);
                  if (context.mounted) {
                    context.read<DiscoveryService>().setProvider(
                          DiscoveryProviderId.fromString(val),
                        );
                  }
                },
              ),
            if (settings.discoveryPageEnabled)
              ListTile(
                leading: const Icon(Icons.search_rounded),
                title: const Text('Detach Search from dock'),
                subtitle: const Text(
                  'Float the Search button above the mobile dock & miniplayer',
                ),
                trailing: _ThemedSwitch(
                  value: settings.undockSearchButton,
                  onChanged: (val) => settings.setUndockSearchButton(val),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
            if (!kIsWeb) ...[
              if (!settings.simpleSettingsMode)
                ListTile(
                  leading: const Icon(Icons.search_rounded),
                  title: Text(s.searchSuggestions),
                  subtitle: Text(s.searchSuggestionsSub),
                  trailing: _ThemedSwitch(
                    value: settings.searchSuggestionsEnabled,
                    onChanged: (val) =>
                        settings.setSearchSuggestionsEnabled(val),
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
              _buildResponsiveDropdownTile<String>(
                context: context,
                isDark: isDark,
                icon: Icons.hub_outlined,
                title: s.homeRecSource,
                subtitle: s.homeRecSourceSub,
                value: selected,
                items: [
                  for (final p in providers)
                    DropdownMenuItem<String>(
                      value: p.id,
                      child: Text(p.displayName),
                    ),
                  const DropdownMenuItem<String>(
                    value: SettingsService.recSourceOff,
                    child: Text('Off'),
                  ),
                ],
                onChanged: (id) {
                  if (id != null) settings.setRecProviderId(id);
                },
              ),
              if (!settings.simpleSettingsMode)
                ListTile(
                  enabled: settings.recSourceEnabled,
                  leading: const Icon(Icons.recommend_outlined),
                  title: Text(s.personalRecs),
                  subtitle: Text(s.personalRecsSub(sourceName)),
                  trailing: _ThemedSwitch(
                    value: settings.useLastFmRecommendations,
                    onChanged: settings.recSourceEnabled
                        ? (val) => settings.setUseLastFmRecommendations(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
              ListTile(
                enabled: settings.recSourceEnabled,
                leading: const Icon(Icons.auto_awesome),
                title: Text(s.autoplaySimilar),
                subtitle: Text(s.autoplaySimilarSub),
                trailing: _ThemedSwitch(
                  value: settings.autoplaySimilar,
                  onChanged: settings.recSourceEnabled
                      ? (val) => settings.setAutoplaySimilar(val)
                      : null,
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              _buildResponsiveDropdownTile<String>(
                context: context,
                isDark: isDark,
                enabled: settings.recSourceEnabled && settings.autoplaySimilar,
                icon: Icons.queue_music_outlined,
                title: s.autoplayRadioSource,
                subtitle: s.autoplayRadioSourceSub,
                value: settings.autoplayProviderId ==
                            SettingsService.autoplayAuto ||
                        providers.any((p) =>
                            p.id == settings.autoplayProviderId &&
                            (!p.needsLogin || p.isLoggedIn) &&
                            p.capabilities
                                .contains(RecCapability.similarTracks))
                    ? settings.autoplayProviderId
                    : SettingsService.autoplayAuto,
                items: [
                  DropdownMenuItem(
                    value: SettingsService.autoplayAuto,
                    child: Text(s.autoLabel),
                  ),
                  for (final p in providers)
                    if ((!p.needsLogin || p.isLoggedIn) &&
                        p.capabilities.contains(RecCapability.similarTracks))
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(p.displayName),
                      ),
                ],
                onChanged: settings.recSourceEnabled && settings.autoplaySimilar
                    ? (id) {
                        if (id != null) {
                          settings.setAutoplayProviderId(id);
                        }
                      }
                    : null,
              ),
              if (!settings.simpleSettingsMode)
                _buildResponsiveDropdownTile<String>(
                  context: context,
                  isDark: isDark,
                  icon: Icons.manage_search_outlined,
                  title: s.primaryResolveMethod,
                  subtitle: s.primaryResolveMethodSub,
                  value: settings.primaryResolveMethod ==
                          SettingsService.resolveMethodTitleArtist
                      ? SettingsService.resolveMethodTitleArtist
                      : SettingsService.resolveMethodIsrc,
                  items: [
                    const DropdownMenuItem(
                      value: SettingsService.resolveMethodIsrc,
                      child: Text('ISRC'),
                    ),
                    DropdownMenuItem(
                      value: SettingsService.resolveMethodTitleArtist,
                      child: Text(s.titlePlusArtist),
                    ),
                  ],
                  onChanged: (method) {
                    if (method != null) {
                      settings.setPrimaryResolveMethod(method);
                    }
                  },
                ),
            ],
            if (!settings.simpleSettingsMode) ...[
              ListTile(
                leading: const Icon(Icons.extension_outlined),
                title: Text(s.addonRecommendations),
                subtitle: Text(s.addonRecommendationsSub),
                trailing: _ThemedSwitch(
                  value: settings.useAddonCatalogRecommendations,
                  onChanged: (val) =>
                      settings.setUseAddonCatalogRecommendations(val),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              if (settings.useAddonCatalogRecommendations)
                for (var i = 0; i < settings.addonCatalogShelfOrder.length; i++)
                  Builder(
                    builder: (context) {
                      final order = settings.addonCatalogShelfOrder;
                      final key = order[i];
                      final label = switch (key) {
                        'tracks' => 'Addon Tracks',
                        'albums' => s.albums,
                        'playlists' => s.playlists,
                        _ => key,
                      };
                      final icon = switch (key) {
                        'tracks' => Icons.music_note_outlined,
                        'albums' => Icons.album_outlined,
                        'playlists' => Icons.playlist_play_rounded,
                        _ => Icons.view_carousel_outlined,
                      };
                      final enabled = settings.isAddonCatalogShelfEnabled(key);
                      return ListTile(
                        leading: Icon(icon, size: 20),
                        title: Text(label),
                        subtitle: const Text('Reorder or toggle addon shelf'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Move up',
                              onPressed: i > 0
                                  ? () {
                                      final next = List<String>.from(order);
                                      final item = next.removeAt(i);
                                      next.insert(i - 1, item);
                                      settings.setAddonCatalogShelfOrder(next);
                                    }
                                  : null,
                              icon: const Icon(Icons.arrow_upward_rounded,
                                  size: 18),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Move down',
                              onPressed: i < order.length - 1
                                  ? () {
                                      final next = List<String>.from(order);
                                      final item = next.removeAt(i);
                                      next.insert(i + 1, item);
                                      settings.setAddonCatalogShelfOrder(next);
                                    }
                                  : null,
                              icon: const Icon(Icons.arrow_downward_rounded,
                                  size: 18),
                            ),
                            _ThemedSwitch(
                              value: enabled,
                              onChanged: (v) =>
                                  settings.setAddonCatalogShelfEnabled(key, v),
                              activeThumbColor: AppTheme.primaryGreen,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            ],
          ],
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 20),
          _SettingsSection(
            title: s.discordRpc,
            isDark: isDark,
            children: [
              ListTile(
                leading: const Icon(Icons.headset_mic_outlined),
                title: Text(s.enableDiscordRpc),
                subtitle: Text(s.discordRpcSub),
                trailing: _ThemedSwitch(
                  value: settings.discordRpcEnabled,
                  onChanged: (val) => settings.setDiscordRpcEnabled(val),
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              if (!settings.simpleSettingsMode) ...[
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.extension_rounded),
                  title: Text(s.showAddonName),
                  subtitle: Text(s.showAddonNameSub),
                  trailing: _ThemedSwitch(
                    value: settings.discordShowAddonName,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordShowAddonName(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                _buildResponsiveDropdownTile<String>(
                  context: context,
                  isDark: isDark,
                  enabled: settings.discordRpcEnabled,
                  icon: Icons.timer_outlined,
                  title: s.timerDisplay,
                  subtitle: s.timerDisplaySub,
                  value: const ['bar', 'elapsed', 'off']
                          .contains(settings.discordTimerMode)
                      ? settings.discordTimerMode
                      : 'bar',
                  items: [
                    DropdownMenuItem(value: 'bar', child: Text(s.progressBar)),
                    DropdownMenuItem(
                        value: 'elapsed', child: Text(s.basicTimer)),
                    DropdownMenuItem(value: 'off', child: Text(s.offLabel)),
                  ],
                  onChanged: settings.discordRpcEnabled
                      ? (mode) {
                          if (mode != null) settings.setDiscordTimerMode(mode);
                        }
                      : null,
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.album_outlined),
                  title: Text(s.showAlbumName),
                  subtitle: Text(s.showAlbumNameSub),
                  trailing: _ThemedSwitch(
                    value: settings.discordShowAlbum,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordShowAlbum(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.image_outlined),
                  title: Text(s.showCoverArt),
                  subtitle: Text(s.showCoverArtSub),
                  trailing: _ThemedSwitch(
                    value: settings.discordShowCoverArt,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordShowCoverArt(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.pause_circle_outline),
                  title: Text(s.showPlayPauseBadge),
                  subtitle: Text(s.showPlayPauseBadgeSub),
                  trailing: _ThemedSwitch(
                    value: settings.discordShowPauseState,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordShowPauseState(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(s.clearOnPause),
                  subtitle: Text(s.clearOnPauseSub),
                  trailing: _ThemedSwitch(
                    value: settings.discordClearOnPause,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordClearOnPause(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.link_rounded),
                  title: Text(s.showVisitButton),
                  trailing: _ThemedSwitch(
                    value: settings.discordShowButtons,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordShowButtons(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
                ListTile(
                  enabled: settings.discordRpcEnabled,
                  leading: const Icon(Icons.text_fields_rounded),
                  title: Text(s.titleArtistOnly),
                  subtitle: Text(s.titleArtistOnlySub),
                  trailing: _ThemedSwitch(
                    value: settings.discordTitleArtistOnly,
                    onChanged: settings.discordRpcEnabled
                        ? (val) => settings.setDiscordTitleArtistOnly(val)
                        : null,
                    activeThumbColor: AppTheme.primaryGreen,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

// ========== DOWNLOADS & STORAGE SUBPAGE ==========

class _BackupRestoreSettingsPage extends StatelessWidget {
  const _BackupRestoreSettingsPage();

  Future<void> _showExportBbdatDialog(BuildContext context) async {
    bool incLibs = true;
    bool incAddons = true;
    bool incUser = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Export Backup (.bbdat)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                value: incLibs,
                onChanged: (v) => setLocal(() => incLibs = v ?? false),
                title: const Text('Libraries'),
                subtitle: const Text('Playlists, folders, favourites & albums'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                value: incAddons,
                onChanged: (v) => setLocal(() => incAddons = v ?? false),
                title: const Text('Addons'),
                subtitle: const Text('Installed addons, plugins & settings'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                value: incUser,
                onChanged: (v) => setLocal(() => incUser = v ?? false),
                title: const Text('All Saved User Data'),
                subtitle: const Text('Theme, preferences, EQ & history'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (!incLibs && !incAddons && !incUser)
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Export .bbdat'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final history = context.read<HistoryService>();
      final bytes = await BackupService.instance.exportToBytes(
        includeLibraries: incLibs,
        includeAddons: incAddons,
        includeUserData: incUser,
        historyService: history,
      );
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final fileName = 'beatboss_backup_$stamp.bbdat';
      final isMobileOrWeb =
          kIsWeb || PlatformHelper.isAndroid || PlatformHelper.isIOS;
      final outPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Export BeatBoss Backup',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['bbdat'],
        bytes: isMobileOrWeb ? bytes : null,
      );
      if (outPath == null && !kIsWeb) return;
      if (!isMobileOrWeb && outPath != null) {
        final finalPath = outPath.toLowerCase().endsWith('.bbdat')
            ? outPath
            : '$outPath.bbdat';
        await PlatformHelper.writeBytesFile(finalPath, bytes);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported backup ($fileName)')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<({Uint8List? bytes, String? path})?> _pickBbdatBackup(
      BuildContext context) async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
      final picked = res?.files.singleOrNull;
      if (picked != null) {
        return (bytes: picked.bytes, path: picked.path);
      }
    } catch (_) {
      if (!PlatformHelper.isLinux) rethrow;
    }

    if (PlatformHelper.isLinux) {
      final linuxPicked =
          await PlatformHelper.pickLinuxFile('Import BeatBoss Backup');
      if (linuxPicked != null) {
        if (linuxPicked.isEmpty) return null; // cancelled
        return (bytes: null, path: linuxPicked);
      }
    }

    if (!context.mounted) return null;
    final ctrl = TextEditingController();
    final manualPath = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Backup (.bbdat)'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Path to .bbdat file',
            hintText: '/home/user/Downloads/beatboss_backup.bbdat',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    if (manualPath == null || manualPath.isEmpty) return null;
    return (bytes: null, path: manualPath);
  }

  Future<void> _showImportBbdatDialog(BuildContext context) async {
    try {
      final chosen = await _pickBbdatBackup(context);
      if (chosen == null || !context.mounted) return;
      Uint8List? bytes = chosen.bytes;
      if (bytes == null && chosen.path != null) {
        bytes = Uint8List.fromList(
            await PlatformHelper.readBytesFile(chosen.path!));
      }
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Could not read backup file');
      }
      final preview = BackupService.instance.parseBytes(bytes);
      if (!context.mounted) return;

      bool restLibs = preview.hasLibraries;
      bool restAddons = preview.hasAddons;
      bool restUser = preview.hasUserData;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Import Backup (.bbdat)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  value: restLibs,
                  onChanged: preview.hasLibraries
                      ? (v) => setLocal(() => restLibs = v ?? false)
                      : null,
                  title: const Text('Libraries'),
                  subtitle: Text(preview.hasLibraries
                      ? 'Playlists, folders, favourites & albums'
                      : 'Not included in this file'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                CheckboxListTile(
                  value: restAddons,
                  onChanged: preview.hasAddons
                      ? (v) => setLocal(() => restAddons = v ?? false)
                      : null,
                  title: const Text('Addons'),
                  subtitle: Text(preview.hasAddons
                      ? 'Installed addons, plugins & settings'
                      : 'Not included in this file'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                CheckboxListTile(
                  value: restUser,
                  onChanged: preview.hasUserData
                      ? (v) => setLocal(() => restUser = v ?? false)
                      : null,
                  title: const Text('All Saved User Data'),
                  subtitle: Text(preview.hasUserData
                      ? 'Theme, preferences, EQ & history'
                      : 'Not included in this file'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (!restLibs && !restAddons && !restUser)
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Import'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !context.mounted) return;

      await BackupService.instance.restoreFromPreview(
        preview,
        restoreLibraries: restLibs,
        restoreAddons: restAddons,
        restoreUserData: restUser,
        settingsService: context.read<SettingsService>(),
        localLibraryService: context.read<LocalLibraryService>(),
        addonService: context.read<AddonService>(),
        historyService: context.read<HistoryService>(),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup imported successfully')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Future<void> _showSendToTvDialog(BuildContext context) async {
    final codeCtrl = TextEditingController();
    bool includeLibraries = true;
    bool includeAddons = true;
    bool includeUserData = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Send over Internet'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enter the 6-character pairing code shown on the receiving device.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 12,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 3,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'ABC123',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (!kIsWeb &&
                      (PlatformHelper.isAndroid ||
                          PlatformHelper.isIOS ||
                          PlatformHelper.isMacOS)) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Scan QR code',
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      onPressed: () async {
                        final scanned = await showPairingQrScanner(ctx);
                        if (scanned != null && scanned.isNotEmpty) {
                          codeCtrl.text = scanned;
                        }
                      },
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: includeAddons,
                onChanged: (v) => setState(() => includeAddons = v ?? false),
                title: const Text('Addons & Plugins'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: includeLibraries,
                onChanged: (v) => setState(() => includeLibraries = v ?? false),
                title: const Text('Libraries & Playlists'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: includeUserData,
                onChanged: (v) => setState(() => includeUserData = v ?? false),
                title: const Text('Settings & User Data'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (includeLibraries || includeAddons || includeUserData)
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );

    final code = TvSyncService.normalizeCode(codeCtrl.text);
    codeCtrl.dispose();
    if (confirmed != true || !context.mounted) return;
    if (code.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Enter a valid pairing code from the receiving device.'),
        ),
      );
      return;
    }

    try {
      final bytes = await BackupService.instance.exportToBytes(
        includeLibraries: includeLibraries,
        includeAddons: includeAddons,
        includeUserData: includeUserData,
        historyService: context.read<HistoryService>(),
      );
      final result = await TvSyncService.instance.pushBackup(
        code: code,
        bytes: bytes,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.delivered
                  ? 'Backup sent successfully!'
                  : 'Uploaded! Open Receive over Internet with code $code.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Send over Internet failed: $e')),
        );
      }
    }
  }

  Future<void> _showReceiveOnTvDialog(BuildContext context) async {
    final code = TvSyncService.generatePairingCode();
    var status = 'Connecting...';
    var dialogOpen = true;
    StateSetter? dialogSetState;

    final settingsService = context.read<SettingsService>();
    final localLibraryService = context.read<LocalLibraryService>();
    final addonService = context.read<AddonService>();
    final historyService = context.read<HistoryService>();

    final future = TvSyncService.instance.waitForBackup(
      code,
      onConnected: () {
        if (dialogOpen) {
          dialogSetState?.call(() => status = 'Waiting for sender...');
        }
      },
    );

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          dialogSetState = setState;
          final isMonolith =
              context.read<SettingsService>().uiStyle == AppUiStyle.monolith;
          final radius = isMonolith ? 0.0 : 18.0;
          final theme = Theme.of(ctx);
          final scheme = theme.colorScheme;
          return Dialog(
            backgroundColor:
                theme.dialogTheme.backgroundColor ?? theme.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.35),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Builder(
                  builder: (ctx) {
                    final isPortrait = MediaQuery.sizeOf(ctx).width < 600;
                    final infoColumn = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: isPortrait
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMonolith
                              ? 'RECEIVE OVER INTERNET'
                              : 'Receive over Internet',
                          textAlign:
                              isPortrait ? TextAlign.center : TextAlign.start,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: isMonolith ? 1.0 : 0,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'On your other device, go to Settings > Devices & Backup > Connect a device to scan the QR code, or open beatboss-tv-sync.thevolecitor.qzz.io and enter:',
                          textAlign:
                              isPortrait ? TextAlign.center : TextAlign.start,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: scheme.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'PAIRING CODE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            color: scheme.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          code,
                          style: TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 5,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          status,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                        if (!isPortrait) ...[
                          const SizedBox(height: 18),
                          TextButton(
                            onPressed: () {
                              dialogOpen = false;
                              TvSyncService.instance.cancelWaiting();
                              Navigator.pop(ctx);
                            },
                            child: const Text('Cancel'),
                          ),
                        ],
                      ],
                    );

                    final qrCard = Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius:
                            BorderRadius.circular(isMonolith ? 0 : 14),
                      ),
                      child: QrImageView(
                        data:
                            'https://beatboss-tv-sync.thevolecitor.qzz.io?code=$code',
                        version: QrVersions.auto,
                        size: isPortrait ? 190 : 204,
                        backgroundColor: Colors.white,
                      ),
                    );

                    if (isPortrait) {
                      return SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            infoColumn,
                            const SizedBox(height: 20),
                            qrCard,
                            const SizedBox(height: 16),
                            TextButton(
                              onPressed: () {
                                dialogOpen = false;
                                TvSyncService.instance.cancelWaiting();
                                Navigator.pop(ctx);
                              },
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: infoColumn),
                        const SizedBox(width: 28),
                        qrCard,
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );

    try {
      final bytes = await future;
      final preview = BackupService.instance.parseBytes(bytes);
      await BackupService.instance.restoreFromPreview(
        preview,
        restoreLibraries: preview.hasLibraries,
        restoreAddons: preview.hasAddons,
        restoreUserData: preview.hasUserData,
        settingsService: settingsService,
        localLibraryService: localLibraryService,
        addonService: addonService,
        historyService: historyService,
      );
      if (dialogOpen && context.mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup received and restored!')),
        );
      }
    } catch (e) {
      if (dialogOpen && context.mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Receive over Internet failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<SettingsService>().isDarkMode;
    final s = AppStrings.of(context);
    return _SettingsPageScaffold(
      title: s.devicesAndBackup,
      children: [
        _SettingsSection(
          title: 'DEVICES',
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.phonelink_setup_outlined),
              title: Text(s.connectDevice),
              subtitle: Text(s.connectDeviceSub),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showSendToTvDialog(context),
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_2_rounded),
              title: Text(s.receiveConnectionData),
              subtitle: Text(s.receiveConnectionDataSub),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showReceiveOnTvDialog(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SettingsSection(
          title: 'BACKUP (.bbdat)',
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Export Backup (.bbdat)'),
              subtitle: const Text(
                'Save libraries, addons & user data to a .bbdat file',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showExportBbdatDialog(context),
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Import Backup (.bbdat)'),
              subtitle: const Text(
                'Restore libraries, addons & user data from a .bbdat file',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _showImportBbdatDialog(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SettingsSection(
          title: 'SETUP & RESET',
          isDark: isDark,
          children: [
            if (!DeviceSpec.isTv)
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('Run Setup Wizard'),
                subtitle: const Text(
                  'Re-open onboarding to pick look, 3D audio & discovery',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showOnboardingDialog(context),
              ),
            ListTile(
              leading: const Icon(
                Icons.delete_forever_outlined,
                color: Colors.redAccent,
              ),
              title: const Text(
                'Reset App Data',
                style: TextStyle(color: Colors.redAccent),
              ),
              subtitle: const Text(
                'Clear all settings, libraries, history & re-run setup',
              ),
              onTap: () => _confirmResetAppData(context),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmResetAppData(BuildContext context) async {
    final firstConfirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset App Data?'),
        content: const Text(
          'This will erase all local libraries, playlists, favourites, history, addons, and settings on this device. Downloaded audio files on disk are not deleted unless removed manually.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (firstConfirm != true || !context.mounted) return;

    final secondConfirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Are you sure?'),
        content: const Text(
          'This cannot be undone. Export a .bbdat backup first if you want to keep your data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, Reset Everything'),
          ),
        ],
      ),
    );
    if (secondConfirm != true || !context.mounted) return;

    final settings = context.read<SettingsService>();
    final localLib = context.read<LocalLibraryService>();
    final history = context.read<HistoryService>();
    final discovery = context.read<DiscoveryService>();

    for (final boxName in const [
      'beatboss_settings',
      'local_libraries',
      'dab_history',
      'beatboss_addons',
    ]) {
      try {
        if (Hive.isBoxOpen(boxName)) {
          await Hive.box(boxName).clear();
        }
      } catch (_) {}
    }
    discovery.clearCache();
    await settings.setOnboardingCompleted(false);
    await settings.setTvFirstBootPrompted(false);
    await localLib.init();
    await history.init();

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('App data reset.')),
    );
    if (!DeviceSpec.isTv) {
      await showOnboardingDialog(context);
    }
  }
}

/// Public helper so TV first-boot onboarding can launch the Receive QR dialog directly.
Future<void> showReceiveConnectionDialog(BuildContext context) {
  return const _BackupRestoreSettingsPage()._showReceiveOnTvDialog(context);
}

class _StorageSettingsPage extends StatefulWidget {
  const _StorageSettingsPage();

  @override
  State<_StorageSettingsPage> createState() => _StorageSettingsPageState();
}

class _StorageSettingsPageState extends State<_StorageSettingsPage> {
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatMb(int mb) => mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';

  void _clearStreamCache() {
    final s = AppStrings.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.clearCacheConfirmTitle),
        content: Text(s.clearCacheConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              final cache = context.read<StreamCacheService>();
              await cache.clear();
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cache cleared')),
                );
              }
            },
            child: Text(s.clearLabel),
          ),
        ],
      ),
    );
  }

  void _clearDownloads() {
    final s = AppStrings.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.clearDownloadsConfirmTitle),
        content: Text(s.clearDownloadsConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              final settings = context.read<SettingsService>();
              await settings.clearCache();
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Downloaded tracks cleared')),
                );
              }
            },
            child: Text(s.clearLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final downloadManager = context.watch<DownloadManagerService>();
    final streamCache = context.watch<StreamCacheService>();
    final isDark = settings.isDarkMode;
    final s = AppStrings.of(context);

    return _SettingsPageScaffold(
      title: s.downloadsAndStorage,
      children: [
        _SettingsSection(
          title: s.downloads,
          isDark: isDark,
          children: [
            if (!kIsWeb)
              ListTile(
                leading: const Icon(Icons.folder_open),
                title: Text(s.downloadLocation),
                subtitle: FutureBuilder<String>(
                  future: settings.getDownloadLocation(),
                  builder: (context, snapshot) => Text(
                    snapshot.data ?? 'Loading...',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (settings.hasCustomDownloadLocation)
                      IconButton(
                        tooltip: s.reset,
                        icon: const Icon(Icons.restart_alt_rounded, size: 20),
                        onPressed: () async {
                          await settings.resetDownloadLocation();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content:
                                  Text('Download location reset to default'),
                            ),
                          );
                        },
                      ),
                    const Icon(Icons.edit_outlined, size: 19),
                  ],
                ),
                onTap: () async {
                  final picked = PlatformHelper.isAndroid
                      ? await context
                          .read<DownloadManagerService>()
                          .pickAndroidDownloadDirectory()
                      : await FilePicker.platform.getDirectoryPath(
                          dialogTitle: s.downloadLocation,
                        );
                  if (picked == null || picked.trim().isEmpty) return;
                  await settings.setDownloadLocation(picked.trim());
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Download location set to $picked'),
                    ),
                  );
                },
              ),
            ListTile(
              leading: const Icon(Icons.download_done),
              title: Text(s.downloadedTracks),
              subtitle: Text('${settings.downloadedCount}'),
            ),
            ListTile(
              leading: const Icon(Icons.storage),
              title: Text(s.storageUsed),
              subtitle: FutureBuilder<int>(
                future: settings.getStorageSize(),
                builder: (context, snapshot) =>
                    Text(_formatBytes(snapshot.data ?? 0)),
              ),
            ),
            if (downloadManager.hasActiveDownloads)
              ListTile(
                leading: const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                title: Text(
                    '${downloadManager.activeDownloads.length} ${s.downloads}'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: Text(s.clearDownloads,
                  style: const TextStyle(
                      color: Colors.red, fontWeight: FontWeight.w600)),
              onTap: _clearDownloads,
            ),
          ],
        ),
        if (streamCache.isSupported) ...[
          const SizedBox(height: 20),
          _SettingsSection(
            title: s.localStreamCache,
            isDark: isDark,
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.cached),
                title: Text(s.enableLocalCache),
                subtitle: Text(s.enableLocalCacheSub),
                value: settings.localCacheEnabled,
                onChanged: (value) => settings.setLocalCacheEnabled(value),
              ),
              if (settings.localCacheEnabled)
                ListTile(
                  leading: const Icon(Icons.data_usage),
                  title: Text(s.cacheSizeLimit),
                  subtitle: Text(s.cacheSizeLimitSub),
                  trailing: DropdownButton<int>(
                    value:
                        kCacheSizeOptionsMb.contains(settings.localCacheMaxMb)
                            ? settings.localCacheMaxMb
                            : null,
                    hint: Text(_formatMb(settings.localCacheMaxMb)),
                    items: [
                      for (final mb in kCacheSizeOptionsMb)
                        DropdownMenuItem(value: mb, child: Text(_formatMb(mb))),
                    ],
                    onChanged: (mb) {
                      if (mb != null) settings.setLocalCacheMaxMb(mb);
                    },
                  ),
                ),
              if (settings.localCacheEnabled || streamCache.entryCount > 0)
                ListTile(
                  leading: const Icon(Icons.folder_zip_outlined),
                  title: Text(s.cacheUsed),
                  subtitle: Text(
                      '${_formatBytes(streamCache.usedBytes)} / ${_formatBytes(streamCache.maxBytes)} · ${streamCache.entryCount}'),
                ),
              if (streamCache.entryCount > 0)
                ListTile(
                  leading: const Icon(Icons.delete_sweep_outlined,
                      color: Colors.red),
                  title: Text(s.clearCache,
                      style: const TextStyle(
                          color: Colors.red, fontWeight: FontWeight.w600)),
                  onTap: _clearStreamCache,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _ThemedSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeThumbColor;

  const _ThemedSwitch({
    required this.value,
    required this.onChanged,
    this.activeThumbColor,
  });

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    Widget sw;
    if (uiStyle == AppUiStyle.monolith) {
      sw = MonolithSwitch(value: value, onChanged: onChanged);
    } else if (uiStyle == AppUiStyle.liquid) {
      sw = GlassSwitch(
        value: value,
        onChanged: onChanged,
      );
    } else {
      sw = Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: activeThumbColor,
      );
    }
    if (onChanged == null) return sw;
    if (DeviceSpec.isTv) {
      final outerRadius = BorderRadius.circular(
        uiStyle == AppUiStyle.monolith ? 0.0 : 20.0,
      );
      return Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onChanged!(!value);
              return null;
            },
          ),
        },
        child: Focus(
          canRequestFocus: true,
          child: Material(
            type: MaterialType.transparency,
            borderRadius: outerRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: ExcludeFocus(child: sw),
            ),
          ),
        ),
      );
    }
    return sw;
  }
}

class _TvHorizontalGroup extends StatelessWidget {
  final String groupId;
  final Widget child;

  const _TvHorizontalGroup({
    required this.groupId,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!DeviceSpec.isTv) return child;
    return Focus(
      debugLabel: '${_SettingsPageScaffoldState._hGroupPrefix}$groupId',
      canRequestFocus: false,
      child: child,
    );
  }
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final bool isDark;
  final List<Widget> children;

  const _SettingsSection({
    required this.title,
    required this.isDark,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final scheme = Theme.of(context).colorScheme;
    if (uiStyle == AppUiStyle.liquid) {
      return GlassGroupedSection(
        surfaceStyle: GlassSurfaceStyle.solid,
        margin: EdgeInsets.zero,
        header: Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: isDark ? Colors.white54 : Colors.black54,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
        children: children,
      );
    }

    final radius = switch (uiStyle) {
      AppUiStyle.aurora => 24.0,
      AppUiStyle.mornye => 12.0,
      AppUiStyle.beatboss => 16.0,
      AppUiStyle.monolith => 0.0,
      AppUiStyle.liquid => 16.0,
    };
    final cardColor = AppTheme.cardBackground(isDark, uiStyle);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: uiStyle == AppUiStyle.aurora ? 10 : 6,
            bottom: 8,
          ),
          child: Text(
            uiStyle == AppUiStyle.aurora ? title : title.toUpperCase(),
            style: TextStyle(
              color: uiStyle == AppUiStyle.aurora
                  ? scheme.primary
                  : (isDark ? Colors.white54 : Colors.black54),
              fontSize: uiStyle == AppUiStyle.aurora ? 14 : 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: uiStyle == AppUiStyle.aurora ? 0 : 1.1,
            ),
          ),
        ),
        Material(
          color: cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: uiStyle == AppUiStyle.aurora
                ? BorderSide.none
                : BorderSide(
                    color: uiStyle == AppUiStyle.mornye
                        ? MornyeTheme.hairlineBorder(isDark)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.06)),
                    width: uiStyle == AppUiStyle.mornye ? 0.5 : 1,
                  ),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTileTheme(
            data: const ListTileThemeData(
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            ),
            child: Column(
              children: [
                for (int i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: uiStyle == AppUiStyle.mornye ? 56 : 56,
                      endIndent: uiStyle == AppUiStyle.mornye ? 0 : 16,
                      color: uiStyle == AppUiStyle.mornye
                          ? MornyeTheme.hairlineBorder(isDark)
                          : uiStyle == AppUiStyle.aurora
                              ? scheme.outlineVariant.withValues(alpha: 0.25)
                              : (isDark
                                  ? Colors.white10
                                  : Colors.black.withValues(alpha: 0.05)),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LastFmTile extends StatefulWidget {
  final bool isDark;
  const _LastFmTile({required this.isDark});

  @override
  State<_LastFmTile> createState() => _LastFmTileState();
}

class _LastFmTileState extends State<_LastFmTile> {
  String? _pendingToken;
  bool _isLoading = false;

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _start(LastFmService lastFm) async {
    setState(() => _isLoading = true);
    final token = await lastFm.startAuth();
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _pendingToken = token;
    });
    if (token == null) {
      _showMessage(
          lastFm.lastAuthError ?? 'Could not start Last.fm authorization');
    }
  }

  Future<void> _finish(LastFmService lastFm) async {
    setState(() => _isLoading = true);
    final success = await lastFm.completeAuth(_pendingToken!);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (success) _pendingToken = null;
    });
    if (!success) {
      _showMessage('Not authorized yet. Approve access in your browser, '
          'then try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lastFm = context.watch<LastFmService>();

    if (lastFm.isAuthenticated) {
      return ListTile(
        leading: const Icon(Icons.radio, color: Colors.blue),
        title: const Text('Last.fm'),
        subtitle: Text('Connected as ${lastFm.username}'),
        trailing: TextButton(
          onPressed: () async => await lastFm.logout(),
          child: const Text('Disconnect', style: TextStyle(color: Colors.red)),
        ),
      );
    }

    return ExpansionTile(
      leading: const Icon(Icons.radio, color: Colors.blue),
      title: const Text('Connect Last.fm'),
      subtitle: const Text('Scrobble your music history'),
      childrenPadding: const EdgeInsets.all(20),
      children: [
        Text(
          _pendingToken == null
              ? 'You will sign in on the Last.fm website. BeatBoss never sees '
                  'your password.'
              : 'Approve access in your browser, then come back and tap '
                  '"I\'ve authorized".',
        ),
        const SizedBox(height: 15),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isLoading
                ? null
                : () =>
                    _pendingToken == null ? _start(lastFm) : _finish(lastFm),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.black,
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(color: Colors.black))
                : Text(
                    _pendingToken == null
                        ? 'Connect with Last.fm'
                        : "I've authorized",
                    style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
        if (_pendingToken != null)
          TextButton(
            onPressed:
                _isLoading ? null : () => setState(() => _pendingToken = null),
            child: const Text('Cancel'),
          ),
      ],
    );
  }
}

class _ListenBrainzTile extends StatefulWidget {
  final bool isDark;
  const _ListenBrainzTile({required this.isDark});

  @override
  State<_ListenBrainzTile> createState() => _ListenBrainzTileState();
}

class _ListenBrainzTileState extends State<_ListenBrainzTile> {
  final _tokenCtrl = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _connect(ListenBrainzService lb) async {
    setState(() => _isLoading = true);
    final ok = await lb.connect(_tokenCtrl.text);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      _tokenCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Connected to ListenBrainz as ${lb.username}')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(lb.lastAuthError ?? 'Could not connect ListenBrainz'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lb = context.watch<ListenBrainzService>();

    if (lb.isAuthenticated) {
      return ListTile(
        leading: const Icon(Icons.graphic_eq, color: Color(0xFFEB743B)),
        title: const Text('ListenBrainz'),
        subtitle: Text('Connected as ${lb.username}'),
        trailing: TextButton(
          onPressed: () async => await lb.logout(),
          child: const Text('Disconnect', style: TextStyle(color: Colors.red)),
        ),
      );
    }

    return ExpansionTile(
      leading: const Icon(Icons.graphic_eq, color: Color(0xFFEB743B)),
      title: const Text('Connect ListenBrainz'),
      subtitle: const Text('Open-source scrobbling & recommendations'),
      childrenPadding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        const Text(
          'Paste your User Token from ListenBrainz settings. BeatBoss uses it to submit listens and power recommendations.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tokenCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'ListenBrainz User Token',
            filled: true,
            fillColor: (widget.isDark ? Colors.white : Colors.black)
                .withValues(alpha: 0.04),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          onSubmitted: (_) => _isLoading ? null : _connect(lb),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => lb.openTokenPage(),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Get Token'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: _isLoading ? null : () => _connect(lb),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.black,
                ),
                child: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Text('Connect',
                        style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DiscordAccountTile extends StatefulWidget {
  final bool isDark;
  const _DiscordAccountTile({required this.isDark});

  @override
  State<_DiscordAccountTile> createState() => _DiscordAccountTileState();
}

class _DiscordAccountTileState extends State<_DiscordAccountTile> {
  final _tokenCtrl = TextEditingController();
  bool _isLoading = false;
  bool _showManualToken = false;

  bool get _supportsWebViewLogin =>
      !kIsWeb &&
      (PlatformHelper.isAndroid ||
          PlatformHelper.isIOS ||
          PlatformHelper.isMacOS ||
          PlatformHelper.isWindows);

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<bool> _showTosWarning() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discord Terms of Service Notice'),
        content: const Text(
          'Using this may violate Discord ToS. Although people have been '
          'using this for 4-5 years regularly and there are no confirmed '
          'cases of people being actually affected, you still bear any '
          'consequences that follow BeatBoss is not responsible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.black,
            ),
            child: const Text(
              'I Agree',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
    return agreed == true;
  }

  Future<void> _loginWithWebView(DiscordAuthService discord) async {
    final agreed = await _showTosWarning();
    if (!agreed || !mounted) return;

    final token = await Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(builder: (_) => const DiscordLoginScreen()),
    );
    if (token == null || token.isEmpty || !mounted) return;

    await _finishConnect(discord, token);
  }

  Future<void> _connectManualToken(DiscordAuthService discord) async {
    if (_tokenCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your Discord token'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final agreed = await _showTosWarning();
    if (!agreed || !mounted) return;

    await _finishConnect(discord, _tokenCtrl.text);
  }

  Future<void> _finishConnect(DiscordAuthService discord, String token) async {
    setState(() => _isLoading = true);
    final ok = await discord.connect(token);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      _tokenCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Connected to Discord as ${discord.displayName ?? discord.username}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(discord.lastAuthError ?? 'Could not connect Discord'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final discord = context.watch<DiscordAuthService>();

    if (discord.isAuthenticated) {
      final avatar = discord.avatarUrl;
      return ListTile(
        leading: avatar != null
            ? CircleAvatar(
                radius: 14,
                backgroundImage: NetworkImage(avatar),
                backgroundColor: const Color(0xFF5865F2),
              )
            : const Icon(Icons.discord, color: Color(0xFF5865F2)),
        title: const Text('Discord (RPC)'),
        subtitle: Text(
          'Connected as ${discord.displayName ?? discord.username ?? 'User'}',
        ),
        trailing: TextButton(
          onPressed: () async => await discord.logout(),
          child: const Text('Disconnect', style: TextStyle(color: Colors.red)),
        ),
      );
    }

    return ExpansionTile(
      leading: const Icon(Icons.discord, color: Color(0xFF5865F2)),
      title: const Text('Connect Discord (RPC)'),
      subtitle: const Text(
        'Optional if Discord is installed (required on iOS)',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        const Text(
          'If you have the Discord app installed, you don\'t need to sign in (except on iOS). Sign in only if you are on iOS or want Rich Presence without Discord installed on this device.',
        ),
        const SizedBox(height: 12),
        if (_supportsWebViewLogin) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isLoading ? null : () => _loginWithWebView(discord),
              icon: _isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.discord),
              label: const Text(
                'Login with Discord',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF5865F2),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () =>
                setState(() => _showManualToken = !_showManualToken),
            child: Text(
              _showManualToken
                  ? 'Hide manual token'
                  : 'Or paste token manually',
            ),
          ),
        ],
        if (!_supportsWebViewLogin || _showManualToken) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _tokenCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'Discord Token',
              filled: true,
              fillColor: (widget.isDark ? Colors.white : Colors.black)
                  .withValues(alpha: 0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (_) =>
                _isLoading ? null : _connectManualToken(discord),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isLoading ? null : () => _connectManualToken(discord),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryGreen,
                foregroundColor: Colors.black,
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : const Text(
                      'Connect',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FontOptionCard extends StatelessWidget {
  final String label;
  final String? fontFamily;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const _FontOptionCard({
    required this.label,
    required this.fontFamily,
    required this.selected,
    required this.isDark,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primaryGreen;
    final bg = selected
        ? accent.withValues(alpha: isDark ? 0.16 : 0.12)
        : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04);
    final border = selected
        ? accent.withValues(alpha: 0.7)
        : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.fromLTRB(12, 8, onDelete != null ? 6 : 12, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: selected ? 1.5 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Aa',
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? accent
                      : (isDark ? Colors.white70 : Colors.black87),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? accent
                      : (isDark ? Colors.white : Colors.black87),
                ),
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: onDelete,
                  borderRadius: BorderRadius.circular(999),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EqualizerSettingsPage extends StatelessWidget {
  const _EqualizerSettingsPage();

  static String _formatFreq(double hz) {
    if (hz >= 1000) {
      final k = hz / 1000;
      return '${k == k.roundToDouble() ? k.toInt() : k}k';
    }
    return '${hz.toInt()}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final bands = settings.equalizerBands;
    const freqs = SettingsService.equalizerFrequencies;
    final active = settings.equalizerEnabled && !settings.bitPerfectMode;

    return _SettingsPageScaffold(
      title: 'Equalizer',
      children: [
        if (settings.bitPerfectMode)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: Colors.amber, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Bit-Perfect Mode is active, so Equalizer DSP is bypassed until Bit-Perfect Mode is turned off.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        _SettingsSection(
          title: 'Equalizer',
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.equalizer),
              title: const Text('Enable Equalizer'),
              subtitle: Text(
                active
                    ? 'Preset: ${settings.equalizerPreset}'
                    : 'Flat / Bypassed',
              ),
              trailing: _ThemedSwitch(
                value: settings.equalizerEnabled,
                onChanged: settings.bitPerfectMode
                    ? null
                    : (val) => settings.setEqualizerEnabled(val),
                activeThumbColor: AppTheme.primaryGreen,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _TvHorizontalGroup(
          groupId: 'eq_presets',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in SettingsService.equalizerPresets.keys)
                ChoiceChip(
                  label: Text(preset),
                  selected: settings.equalizerPreset == preset,
                  selectedColor: AppTheme.primaryGreen.withValues(alpha: 0.25),
                  onSelected: settings.bitPerfectMode
                      ? null
                      : (_) {
                          if (!settings.equalizerEnabled) {
                            settings.setEqualizerEnabled(true);
                          }
                          settings.applyEqualizerPreset(preset);
                        },
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.black.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              _TvHorizontalGroup(
                groupId: 'eq_bands',
                child: SizedBox(
                  height: 220,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (int i = 0; i < freqs.length; i++)
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                '${bands[i] >= 0 ? '+' : ''}${bands[i].toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color:
                                      isDark ? Colors.white70 : Colors.black54,
                                ),
                              ),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Slider(
                                    value: bands[i],
                                    min: -12.0,
                                    max: 12.0,
                                    divisions: 48,
                                    activeColor: active
                                        ? AppTheme.primaryGreen
                                        : Colors.grey,
                                    onChanged: settings.bitPerfectMode
                                        ? null
                                        : (val) {
                                            if (!settings.equalizerEnabled) {
                                              settings
                                                  .setEqualizerEnabled(true);
                                            }
                                            final updated =
                                                List<double>.from(bands);
                                            updated[i] = val;
                                            settings.setEqualizerBands(updated);
                                          },
                                  ),
                                ),
                              ),
                              Text(
                                _formatFreq(freqs[i]),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: settings.bitPerfectMode
                      ? null
                      : () => settings.applyEqualizerPreset('Flat'),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reset to Flat'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showPresetPicker(
    BuildContext context,
    SettingsService settings,
    bool isDark,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Equalizer Presets',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final preset in SettingsService.equalizerPresets.keys)
                      ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(preset),
                        trailing: settings.equalizerPreset == preset
                            ? Icon(Icons.check_rounded,
                                color: AppTheme.primaryGreen)
                            : null,
                        onTap: () {
                          if (!settings.equalizerEnabled) {
                            settings.setEqualizerEnabled(true);
                          }
                          settings.applyEqualizerPreset(preset);
                          Navigator.pop(ctx);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ========== BINAURAL CONVOLVER (HRIR) SUBPAGE ==========

class HrirSettingsPage extends StatefulWidget {
  const HrirSettingsPage({super.key});

  @override
  State<HrirSettingsPage> createState() => _HrirSettingsPageState();
}

class _HrirSettingsPageState extends State<HrirSettingsPage> {
  List<HrirInfo> _installed = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refreshInstalled();
  }

  Future<void> _refreshInstalled() async {
    final list = await HrirService.instance.listInstalledHrirs();
    if (!mounted) return;
    setState(() {
      _installed = list;
      _loading = false;
    });
  }

  Future<void> _importWav(SettingsService settings) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav'],
    );
    final file = picked?.files.firstOrNull;
    final path = file?.path;
    if (path == null) return;
    try {
      final info = await HrirService.instance.importHrirFile(
        path,
        fileName: file?.name,
      );
      await settings.setHrirProfile(
        path: info.path,
        name: info.name,
        channels: info.channels,
        sampleRate: info.sampleRate,
      );
      await _refreshInstalled();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Loaded ${info.name} (${info.channels}ch, ${info.sampleRate} Hz)',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('HRIR import failed: $e')),
        );
      }
    }
  }

  Future<void> _deleteHrir(SettingsService settings, HrirInfo item) async {
    final wasActive = settings.hrirPath == item.path;
    await HrirService.instance.removeHrirFile(item.path);
    await _refreshInstalled();
    if (wasActive) {
      final fallback = _installed.firstOrNull;
      if (fallback != null) {
        await settings.setHrirProfile(
          path: fallback.path,
          name: fallback.name,
          channels: fallback.channels,
          sampleRate: fallback.sampleRate,
        );
      } else {
        await settings.clearHrirProfile();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final active = settings.hrirEnabled && !settings.bitPerfectMode;

    return _SettingsPageScaffold(
      title: 'Binaural Convolver (HRIR)',
      children: [
        if (settings.bitPerfectMode)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: Colors.amber, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Bit-Perfect Mode is active, so Binaural Convolver DSP is bypassed until Bit-Perfect Mode is turned off.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        _SettingsSection(
          title: 'Convolver',
          isDark: isDark,
          children: [
            ListTile(
              enabled: !settings.bitPerfectMode && settings.hrirPath != null,
              leading: const Icon(Icons.surround_sound_outlined),
              title: const Text('Enable Binaural Convolver'),
              subtitle: Text(
                active
                    ? 'Active · ${settings.hrirName ?? 'oal_dflt.wav'}'
                    : 'Bypassed',
              ),
              trailing: _ThemedSwitch(
                value: settings.hrirEnabled && !settings.bitPerfectMode,
                onChanged:
                    (!settings.bitPerfectMode && settings.hrirPath != null)
                        ? (val) => settings.setHrirEnabled(val)
                        : null,
                activeThumbColor: AppTheme.primaryGreen,
              ),
            ),
            ListTile(
              enabled: !settings.bitPerfectMode && settings.hrirEnabled,
              leading: const Icon(Icons.spatial_audio_off_outlined),
              title: const Text('Only for Spatial Audio'),
              subtitle: const Text(
                'Apply only to multichannel tracks (skip stereo)',
              ),
              trailing: _ThemedSwitch(
                value: settings.hrirSpatialOnly,
                onChanged: (!settings.bitPerfectMode && settings.hrirEnabled)
                    ? (val) => settings.setHrirSpatialOnly(val)
                    : null,
                activeThumbColor: AppTheme.primaryGreen,
              ),
            ),
            ListTile(
              enabled: !settings.bitPerfectMode && settings.hrirEnabled,
              leading: const Icon(Icons.volume_up_outlined),
              title: const Text('Makeup Gain'),
              subtitle: _TvSafeSlider(
                value: settings.hrirGainDb.clamp(0.0, 15.0),
                min: 0.0,
                max: 15.0,
                divisions: 30,
                activeColor: AppTheme.primaryGreen,
                onChanged: (!settings.bitPerfectMode && settings.hrirEnabled)
                    ? (val) => settings.setHrirGainDb(val)
                    : null,
              ),
              trailing: Text(
                '+${settings.hrirGainDb.toStringAsFixed(1)} dB',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (!settings.simpleSettingsMode) ...[
              ListTile(
                enabled: !settings.bitPerfectMode && settings.hrirEnabled,
                leading: const Icon(Icons.graphic_eq_rounded),
                title: const Text('Auto Loudness Normalizer (Spatial)'),
                subtitle: const Text(
                  'Normalize spatial tracks automatically when HRIR is active',
                ),
                trailing: _ThemedSwitch(
                  value: settings.hrirSpatialAutoLoudnorm,
                  onChanged: (!settings.bitPerfectMode && settings.hrirEnabled)
                      ? (val) => settings.setHrirSpatialAutoLoudnorm(val)
                      : null,
                  activeThumbColor: AppTheme.primaryGreen,
                ),
              ),
              if (!settings.hrirSpatialAutoLoudnorm)
                ListTile(
                  enabled: !settings.bitPerfectMode && settings.hrirEnabled,
                  leading: const Icon(Icons.graphic_eq_outlined),
                  title: const Text('Spatial Extra Gain'),
                  subtitle: _TvSafeSlider(
                    value: settings.hrirSpatialBoostDb.clamp(0.0, 12.0),
                    min: 0.0,
                    max: 12.0,
                    divisions: 24,
                    activeColor: AppTheme.primaryGreen,
                    onChanged:
                        (!settings.bitPerfectMode && settings.hrirEnabled)
                            ? (val) => settings.setHrirSpatialBoostDb(val)
                            : null,
                  ),
                  trailing: Text(
                    '+${settings.hrirSpatialBoostDb.toStringAsFixed(1)} dB',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ListTile(
                enabled: !settings.bitPerfectMode && settings.hrirEnabled,
                leading: const Icon(Icons.width_wide_outlined),
                title: const Text('Soundstage Width'),
                subtitle: _TvSafeSlider(
                  value: settings.hrirWidth.clamp(1.0, 2.0),
                  min: 1.0,
                  max: 2.0,
                  divisions: 20,
                  activeColor: AppTheme.primaryGreen,
                  onChanged: (!settings.bitPerfectMode && settings.hrirEnabled)
                      ? (val) => settings.setHrirWidth(val)
                      : null,
                ),
                trailing: Text(
                  '${settings.hrirWidth.toStringAsFixed(2)}x',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              ListTile(
                enabled: !settings.bitPerfectMode && settings.hrirEnabled,
                leading: const Icon(Icons.headphones_outlined),
                title: const Text('Crossfeed'),
                subtitle: _TvSafeSlider(
                  value: settings.hrirCrossfeed.clamp(0.0, 0.7),
                  min: 0.0,
                  max: 0.7,
                  divisions: 14,
                  activeColor: AppTheme.primaryGreen,
                  onChanged: (!settings.bitPerfectMode && settings.hrirEnabled)
                      ? (val) => settings.setHrirCrossfeed(val)
                      : null,
                ),
                trailing: Text(
                  '${(settings.hrirCrossfeed * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 20),
        _SettingsSection(
          title: 'Installed HRIRs',
          isDark: isDark,
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_installed.isEmpty)
              const ListTile(
                title: Text('No HRIR files found'),
                subtitle: Text('Import a 48 kHz .wav HRIR below'),
              )
            else
              for (final item in _installed)
                ListTile(
                  leading: Icon(
                    settings.hrirPath == item.path
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: settings.hrirPath == item.path
                        ? AppTheme.primaryGreen
                        : null,
                  ),
                  title: Text(item.name),
                  subtitle: Text(
                    '${item.channels}ch · ${(item.sampleRate / 1000).toStringAsFixed(item.sampleRate % 1000 == 0 ? 0 : 1)} kHz',
                  ),
                  trailing: item.name == 'oal_dflt.wav'
                      ? const Text(
                          'Default',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        )
                      : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Remove HRIR',
                          onPressed: () => _deleteHrir(settings, item),
                        ),
                  onTap: () => settings.setHrirProfile(
                    path: item.path,
                    name: item.name,
                    channels: item.channels,
                    sampleRate: item.sampleRate,
                  ),
                ),
          ],
        ),
        const SizedBox(height: 20),
        _SettingsSection(
          title: 'Add HRIR',
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Import HRIR'),
              subtitle: const Text('Load a local .wav impulse file'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _importWav(settings),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Get HRIR Packs'),
              subtitle: const Text('Browse & download HRIR .wav packs'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => launchUrl(
                Uri.parse(HrirService.airtableUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Visual silhouette picker replacing the UI Theme dropdown across desktop, TV,
/// and mobile portrait layouts (zero image assets, pure geometric wireframes).
/// TV-safe wrapper around [Slider]: completely excludes the inner Material
/// [Slider] from the focus tree so its built-in Up/Down shortcuts can never
/// hijack D-pad navigation or leak `+1`/`-1` ticks. Left/Right adjust value.
class _TvSafeSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final Color? activeColor;
  final ValueChanged<double>? onChanged;

  const _TvSafeSlider({
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final slider = Slider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      activeColor: activeColor,
      onChanged: onChanged,
    );
    if (!DeviceSpec.isTv) return slider;

    final step = divisions != null && divisions! > 0
        ? (max - min) / divisions!
        : (max - min) / 20.0;

    return Focus(
      canRequestFocus: onChanged != null,
      onKeyEvent: (_, event) {
        final cb = onChanged;
        if (cb == null ||
            (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          cb((value - step).clamp(min, max));
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          cb((value + step).clamp(min, max));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ExcludeFocus(child: slider),
    );
  }
}

class _SettingsModeSwitcher extends StatelessWidget {
  final bool isSimple;
  final bool isDark;
  final bool isMonolith;
  final ValueChanged<bool> onSelect;

  const _SettingsModeSwitcher({
    required this.isSimple,
    required this.isDark,
    required this.isMonolith,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final radius = isMonolith ? 0.0 : 14.0;
    final bg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.05);

    Widget pill({
      required bool selected,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                color: selected
                    ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
                    : Colors.transparent,
                border: Border.all(
                  color: selected ? accent : Colors.transparent,
                  width: 1.4,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected
                        ? accent
                        : (isDark ? Colors.white60 : Colors.black54),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: selected ? accent : null,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white54 : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(isMonolith ? 0 : 18),
        border: Border.all(
          color: isDark ? Colors.white12 : Colors.black12,
        ),
      ),
      child: Row(
        children: [
          pill(
            selected: isSimple,
            icon: Icons.auto_awesome_rounded,
            title: 'Simple',
            subtitle: 'Essential controls',
            onTap: () => onSelect(true),
          ),
          const SizedBox(width: 6),
          pill(
            selected: !isSimple,
            icon: Icons.tune_rounded,
            title: 'Advanced',
            subtitle: 'All pro options',
            onTap: () => onSelect(false),
          ),
        ],
      ),
    );
  }
}

class _OpenSourceLicensesPage extends StatefulWidget {
  const _OpenSourceLicensesPage();

  @override
  State<_OpenSourceLicensesPage> createState() =>
      _OpenSourceLicensesPageState();
}

class _OpenSourceLicensesPageState extends State<_OpenSourceLicensesPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  Map<String, List<LicenseEntry>> _grouped = const {};
  List<String> _packages = const [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadLicenses();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLicenses() async {
    final map = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final pkg in entry.packages) {
        map.putIfAbsent(pkg, () => []).add(entry);
      }
    }
    final keys = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _grouped = map;
      _packages = keys;
      _loading = false;
    });
  }

  bool _isPubPackage(String pkg) {
    const nonPub = {'flutter', 'dart', 'skia', 'engine', 'impeller', 'angle'};
    return !nonPub.contains(pkg.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final filtered = _query.isEmpty
        ? _packages
        : _packages
            .where((p) => p.toLowerCase().contains(_query.toLowerCase()))
            .toList(growable: false);

    return Scaffold(
      backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _loading
              ? 'Open Source Licenses'
              : 'Open Source Licenses (${filtered.length})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Filter packages...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (v) => setState(() => _query = v.trim()),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final pkg = filtered[idx];
                      final entries = _grouped[pkg] ?? const [];
                      final showPubDev = _isPubPackage(pkg);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ExpansionTile(
                          title: Text(
                            pkg,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14.5,
                            ),
                          ),
                          subtitle: Text(
                            '${entries.length} ${entries.length == 1 ? 'license' : 'licenses'}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.white54 : Colors.black54,
                            ),
                          ),
                          trailing: showPubDev
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => launchUrl(
                                        Uri.parse(
                                            'https://pub.dev/packages/$pkg'),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                      icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 14,
                                      ),
                                      label: const Text(
                                        'pub.dev',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    const Icon(Icons.expand_more_rounded),
                                  ],
                                )
                              : null,
                          children: entries.map((entry) {
                            final text = entry.paragraphs
                                .map((p) => p.text)
                                .join('\n\n');
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                              child: SelectableText(
                                text,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color:
                                      isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
