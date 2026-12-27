import 'package:flutter/foundation.dart'; // kIsWeb
import '../core/utils/platform_helper.dart'; // compile-time conditional

import 'dart:async';
import 'dart:ui' as ui;
import 'package:app_links/app_links.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../core/l10n/app_strings.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/aurora_icons.dart';
import '../core/theme/fluid_motion.dart';
import '../core/theme/liquid_theme.dart';
import '../core/theme/monolith_theme.dart';
import '../core/theme/mornye_theme.dart';
import '../core/utils/app_toast.dart';
import '../core/services/audio_player_service.dart';
import '../core/services/settings_service.dart';
import '../core/services/addon_service.dart';
import '../core/services/download_manager_service.dart';
import '../core/services/history_service.dart';
import '../core/services/import_service.dart';
import '../core/services/local_library_service.dart';
import '../core/services/navigation_service.dart';
import '../core/services/share_service.dart';
import '../core/services/update_service.dart';
import '../core/utils/device_spec.dart';
import 'home/home_screen.dart';
import 'library/library_screen.dart';
import 'settings/settings_screen.dart';
import 'search/search_screen.dart';
import 'addons/addons_screen.dart';
import 'discovery/discovery_screen.dart';
import 'player/desktop_fullscreen_player.dart';
import 'player/player_bar.dart';
import 'player/styles/liquid_players.dart';
import 'shared/batch_download_dialog.dart';
import 'shared/onboarding_dialog.dart';
import 'shared/shared_receiver_screen.dart';
import 'shared/universal_image.dart';
import 'shared/update_dialog.dart';
import 'tv/tv_mini_player_sidebar.dart';
import 'tv/tv_top_nav_bar.dart';

/// Main App Shell - responsive layout with sidebar + viewport + player bar
/// Mirrors original DabFletApp layout exactly
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  final List<Widget> _screens = [];
  final GlobalKey<SearchScreenState> _searchKey =
      GlobalKey<SearchScreenState>();
  final GlobalKey<DiscoveryScreenState> _discoveryKey =
      GlobalKey<DiscoveryScreenState>();
  late FocusNode _appFocusNode;
  StreamSubscription? _noticeSub;
  StreamSubscription<Uri>? _deepLinkSub;
  String? _lastHandledDeepLink;
  DateTime? _lastHandledDeepLinkAt;
  final ValueNotifier<bool> _liquidDockMinimized = ValueNotifier<bool>(false);
  Timer? _liquidDockIdleTimer;
  DateTime? _lastBackExitAttempt;

  // Responsive breakpoint
  static const double _mobileBreakpoint = 768;

  @override
  void initState() {
    super.initState();
    _appFocusNode = FocusNode();
    _requestNotificationPermission();
    _noticeSub = context.read<AddonService>().onNotice.listen((event) {
      if (!mounted) return;
      AppToast.showNotice(
        context,
        addonName: context.read<AddonService>().displayNameFor(event.addon),
        notice: event.notice,
      );
    });

    _screens.addAll([
      HomeScreen(onNavigate: _onNavTap),
      const LibraryScreen(),
      const SettingsScreen(),
      SearchScreen(key: _searchKey, onNavigate: _onNavTap),
      const AddonsScreen(), // Index 4
      DiscoveryScreen(key: _discoveryKey, onNavigate: _onNavTap), // Index 5
    ]);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdatesOnStartup();
      _maybeShowTvFirstBootPrompt();
      _maybeShowFirstRunOnboarding();
      _initDeepLinks();
      if (!kIsWeb && PlatformHelper.isWindows) {
        context
            .read<AudioPlayerService>()
            .restoreWindowsGpuRecoveryState()
            .then((restored) {
          if (restored && mounted) {
            AppToast.show(context, 'Recovered from GPU reset');
          }
        });
      }
    });
  }

  void _initDeepLinks() {
    if (!kIsWeb && PlatformHelper.isLinux) {
      ShareService.registerLinuxAppImageSchemeIfNeeded();
    }
    try {
      _deepLinkSub = AppLinks().uriLinkStream.listen(_handleIncomingDeepLink);
    } catch (_) {}

    if (!kIsWeb &&
        (PlatformHelper.isAndroid ||
            PlatformHelper.isWindows ||
            PlatformHelper.isLinux)) {
      ShareService.deepLinkChannel.setMethodCallHandler((call) async {
        if (call.method == 'onDeepLink' && call.arguments is String) {
          final uri = Uri.tryParse(call.arguments as String);
          if (uri != null) {
            _handleIncomingDeepLink(uri);
          }
        }
      });
    }

    final cliUri = ShareService.pendingInitialUri;
    if (cliUri != null) {
      ShareService.pendingInitialUri = null;
      _handleIncomingDeepLink(cliUri);
    } else if (!kIsWeb && PlatformHelper.isAndroid) {
      ShareService.deepLinkChannel
          .invokeMethod<String>('getInitialLink')
          .then((raw) {
        if (raw != null && raw.isNotEmpty) {
          final uri = Uri.tryParse(raw);
          if (uri != null) {
            _handleIncomingDeepLink(uri);
          }
        }
      }).catchError((_) {});
    }
  }

  void _handleIncomingDeepLink(Uri uri) {
    if (!mounted) return;
    final raw = uri.toString();
    final now = DateTime.now();
    if (_lastHandledDeepLink == raw &&
        _lastHandledDeepLinkAt != null &&
        now.difference(_lastHandledDeepLinkAt!).inSeconds < 2) {
      return;
    }
    final payload = ShareService.parseUri(uri);
    if (payload == null) return;
    _lastHandledDeepLink = raw;
    _lastHandledDeepLinkAt = now;
    openSharedPayload(
      context,
      payload,
      onSearchQuery: (query, {addonId}) {
        _onNavTap(3);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _searchKey.currentState?.searchForQuery(query, addonId: addonId);
        });
      },
    );
  }

  Future<void> _maybeShowTvFirstBootPrompt() async {
    if (!DeviceSpec.isTv || !mounted) return;
    final settings = context.read<SettingsService>();
    if (settings.tvFirstBootPrompted) return;

    final localLib = context.read<LocalLibraryService>();
    final history = context.read<HistoryService>();
    final hasAnyData = localLib.getLibraries().isNotEmpty ||
        localLib.getFavourites().isNotEmpty ||
        history.recentlyPlayed.isNotEmpty ||
        history.recentSearches.isNotEmpty;
    if (hasAnyData) {
      await settings.setTvFirstBootPrompted(true);
      return;
    }

    await settings.setTvFirstBootPrompted(true);
    if (!mounted) return;

    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final radius = isMonolith ? 0.0 : 18.0;
    final s = AppStrings.of(context);
    final connect = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        title: Text(
          isMonolith
              ? s.welcomeToBeatBossTv.toUpperCase()
              : s.welcomeToBeatBossTv,
        ),
        content: const SizedBox(
          width: 420,
          child: Text(
            'Set up quickly by importing your addons, playlists, and settings from your phone or PC.\n\n'
            'On your other device, open:\n'
            'Settings → Devices & Backup → Connect a device\n\n'
            'Then scan the QR code or enter the pairing code.',
            style: TextStyle(fontSize: 13.5, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Skip'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: Text(s.connectDeviceLabel),
          ),
        ],
      ),
    );

    if (connect == true && mounted) {
      await showReceiveConnectionDialog(context);
    }
  }

  Future<void> _maybeShowFirstRunOnboarding() async {
    if (DeviceSpec.isTv || !mounted) return;
    final settings = context.read<SettingsService>();
    if (settings.onboardingCompleted) return;

    final localLib = context.read<LocalLibraryService>();
    final history = context.read<HistoryService>();
    final hasAnyData = localLib.getLibraries().isNotEmpty ||
        localLib.getFavourites().isNotEmpty ||
        history.recentlyPlayed.isNotEmpty ||
        history.recentSearches.isNotEmpty;
    if (hasAnyData) {
      await settings.setOnboardingCompleted(true);
      return;
    }

    if (!mounted) return;
    final choice = await showOnboardingDialog(context);
    if (!mounted || choice == null) return;
    switch (choice) {
      case OnboardingMusicChoice.discover:
        _onNavTap(3);
        break;
      case OnboardingMusicChoice.localFolder:
      case OnboardingMusicChoice.importPlaylist:
        _onNavTap(1);
        break;
    }
  }

  Future<void> _checkForUpdatesOnStartup() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    final updateService = context.read<UpdateService>();
    final info =
        await updateService.checkForUpdates(force: false, silent: true);
    if (!mounted || info == null) return;
    await showUpdateDialog(context);
  }

  Future<void> _requestNotificationPermission() async {
    if (kIsWeb) return; // No permissions needed on web
    if (!PlatformHelper.isAndroid) return;
    // Android 13+ requires this for notifications
    // Use the native helper which is compiled only on native targets
    await _requestAndroidPermissions();
  }

  Future<void> _requestAndroidPermissions() async {
    try {
      if (await Permission.notification.isDenied) {
        await Permission.notification.request();
      }
    } catch (_) {}
  }

  void _onNavTap(int index) {
    _resetLiquidDockIdleTimer();
    setState(() {
      _selectedIndex = index;
    });
    _liquidDockMinimized.value = false;

    // Auto-focus search field if navigating to search tab (not on TV so D-pad doesn't get trapped)
    if (index == 3 && !DeviceSpec.isTv) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _searchKey.currentState?.focusSearch();
      });
    }
  }

  void _handleBack() {
    if (Navigator.of(context).canPop()) {
      _lastBackExitAttempt = null;
      Navigator.of(context).maybePop();
      return;
    }

    final navService = context.read<NavigationService>();
    if (navService.canGoBack) {
      _lastBackExitAttempt = null;
      navService.handleBack();
      return;
    }

    if (_selectedIndex == 5 &&
        (_discoveryKey.currentState?.handleBack() ?? false)) {
      _lastBackExitAttempt = null;
      return;
    }

    if (_selectedIndex != 0) {
      _lastBackExitAttempt = null;
      setState(() {
        _selectedIndex = 0;
      });
      return;
    }

    if (PlatformHelper.isAndroid) {
      final now = DateTime.now();
      if (_lastBackExitAttempt == null ||
          now.difference(_lastBackExitAttempt!) > const Duration(seconds: 2)) {
        _lastBackExitAttempt = now;
        AppToast.show(context, 'Press back again to exit');
        return;
      }
      _lastBackExitAttempt = null;
      SystemNavigator.pop();
    }
  }

  // ... rest of class ...

  void _resetLiquidDockIdleTimer() {
    _liquidDockIdleTimer?.cancel();
    final settings = context.read<SettingsService>();
    if (!settings.hideDockOnScroll) return;
    if (context.read<AudioPlayerService>().currentTrack == null) return;
    _liquidDockIdleTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      final s = context.read<SettingsService>();
      final hasTrack = context.read<AudioPlayerService>().currentTrack != null;
      if (s.hideDockOnScroll &&
          s.uiStyle == AppUiStyle.liquid &&
          hasTrack &&
          !_liquidDockMinimized.value) {
        _liquidDockMinimized.value = true;
      }
    });
  }

  bool _handleMobileScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final settings = context.read<SettingsService>();
    if (!settings.hideDockOnScroll) {
      if (_liquidDockMinimized.value) {
        _liquidDockMinimized.value = false;
      }
      return false;
    }
    if (settings.uiStyle == AppUiStyle.liquid) {
      _resetLiquidDockIdleTimer();
    }
    if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null) {
      final delta = notification.scrollDelta!;
      if (delta > 5.0 &&
          notification.metrics.pixels > 24.0 &&
          !_liquidDockMinimized.value) {
        _liquidDockMinimized.value = true;
      } else if ((delta < -7.0 || notification.metrics.pixels <= 8.0) &&
          _liquidDockMinimized.value) {
        _liquidDockMinimized.value = false;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _liquidDockIdleTimer?.cancel();
    _liquidDockMinimized.dispose();
    _noticeSub?.cancel();
    _deepLinkSub?.cancel();
    _appFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = !DeviceSpec.isTv && screenWidth < _mobileBreakpoint;

    return Focus(
      focusNode: _appFocusNode,
      autofocus: !DeviceSpec.isTv,
      canRequestFocus: !DeviceSpec.isTv,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;

        // 1. If typing in a text field, let it handle the key
        if (_isTextInputFocused()) {
          return KeyEventResult.ignored;
        }

        // 2. Otherwise, handle shortcuts
        final player = context.read<AudioPlayerService>();

        if (DeviceSpec.isTv) {
          switch (event.logicalKey) {
            case LogicalKeyboardKey.mediaPlayPause:
              player.togglePlayPause();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.mediaTrackNext:
              player.nextTrack();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.mediaTrackPrevious:
              player.previousTrack();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.escape:
              _handleBack();
              return KeyEventResult.handled;
          }
          // Let arrows/enter/space drive D-pad focus traversal in TV mode.
          return KeyEventResult.ignored;
        }

        switch (event.logicalKey) {
          case LogicalKeyboardKey.space:
            player.togglePlayPause();
            return KeyEventResult.handled;

          case LogicalKeyboardKey.arrowRight:
            player.nextTrack();
            return KeyEventResult.handled;

          case LogicalKeyboardKey.arrowLeft:
            player.previousTrack();
            return KeyEventResult.handled;

          case LogicalKeyboardKey.escape:
            _handleBack();
            return KeyEventResult.handled;
        }

        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () {
          // Ensure we regain focus if clicking background
          if (!_appFocusNode.hasFocus) {
            FocusScope.of(context).requestFocus(_appFocusNode);
          }
        },
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handleBack();
          },
          child: Scaffold(
            extendBody: isMobile && settings.uiStyle == AppUiStyle.liquid,
            backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
            body: Stack(
              children: [
                Column(
                  children: [
                    // Main content area with SafeArea (mobile wraps full body;
                    // desktop applies SafeArea only to the right-hand viewport
                    // so the left sidebar fills flush to the top edge).
                    Expanded(
                      child: isMobile
                          ? SafeArea(
                              bottom: false, // Don't add padding below content
                              child: NotificationListener<ScrollNotification>(
                                onNotification: _handleMobileScrollNotification,
                                child: _buildMobileLayout(isDark),
                              ),
                            )
                          : _buildDesktopLayout(isDark),
                    ),
                    // Player bar at bottom - sits flush (Liquid mobile uses dynamic dock;
                    // TV mode uses the top pill nav bar "Now Playing" button instead)
                    if (!DeviceSpec.isTv &&
                        !(isMobile && settings.uiStyle == AppUiStyle.liquid))
                      ValueListenableBuilder<bool>(
                        valueListenable: _liquidDockMinimized,
                        builder: (context, dockHidden, _) => PlayerBar(
                          avoidBottomInset: !isMobile ||
                              (settings.hideDockOnScroll && dockHidden),
                        ),
                      ),
                  ],
                ),
                // Overlay for Background Imports
                _buildBackgroundImportOverlay(),
                // Overlay for Background Batch Downloads
                _buildBackgroundBatchDownloadOverlay(),
                // Liquid Glass mobile dock floats in Stack so its collapse/expand
                // animation never mutates Scaffold bottom inset or interrupts scroll.
                if (isMobile && settings.uiStyle == AppUiStyle.liquid)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child:
                        _buildBottomNav(context, isDark) ??
                        const SizedBox.shrink(),
                  ),
                if (isMobile &&
                    !DeviceSpec.isTv &&
                    settings.searchDetachedFromDock &&
                    settings.uiStyle != AppUiStyle.liquid &&
                    _selectedIndex != 3)
                  _buildDetachedSearchButton(context, isDark, settings),
              ],
            ),
            // Bottom nav for non-Liquid mobile only (collapses on scroll when enabled)
            bottomNavigationBar:
                (isMobile && settings.uiStyle != AppUiStyle.liquid)
                    ? ValueListenableBuilder<bool>(
                        valueListenable: _liquidDockMinimized,
                        child: _buildBottomNav(context, isDark),
                        builder: (_, dockHidden, nav) {
                          if (nav == null) return const SizedBox.shrink();
                          final hidden =
                              settings.hideDockOnScroll && dockHidden;
                          return ClipRect(
                            child: AnimatedAlign(
                              alignment: Alignment.topCenter,
                              heightFactor: hidden ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.easeInOutCubicEmphasized,
                              child: AnimatedOpacity(
                                opacity: hidden ? 0.0 : 1.0,
                                duration: const Duration(milliseconds: 220),
                                child: nav,
                              ),
                            ),
                          );
                        },
                      )
                    : null,
          ),
        ),
      ),
    );
  }

  Widget _buildBackgroundBatchDownloadOverlay() {
    return Consumer2<DownloadManagerService, ImportService>(
      builder: (context, dl, importService, child) {
        if (!dl.isBatchBackgrounded ||
            (!dl.isBatchDownloading && dl.batchTotal == 0)) {
          return const SizedBox.shrink();
        }
        final topOffset =
            (importService.isImporting && importService.isBackgrounded)
                ? 110.0
                : 12.0;
        final isMonolith =
            context.select<SettingsService, AppUiStyle>((s) => s.uiStyle) ==
                AppUiStyle.monolith;
        final radius = isMonolith ? 0.0 : 12.0;

        return Positioned(
          top: topOffset,
          right: 12,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(radius),
            color: Theme.of(context).cardColor,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              width: 300,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        dl.isBatchDownloading
                            ? Icons.downloading_rounded
                            : Icons.download_done_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          dl.isBatchDownloading
                              ? 'Downloading (${dl.batchCompleted}/${dl.batchTotal})'
                              : dl.batchStatus,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      if (dl.isBatchDownloading)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          tooltip: 'Open progress',
                          onPressed: () {
                            showDialog(
                              context: context,
                              builder: (_) => const BatchDownloadDialog(
                                tracks: [],
                                attachToRunning: true,
                              ),
                            );
                          },
                        ),
                      const SizedBox(width: 6),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          dl.isBatchDownloading
                              ? Icons.stop_rounded
                              : Icons.close_rounded,
                          size: 17,
                        ),
                        tooltip: dl.isBatchDownloading ? 'Stop' : 'Dismiss',
                        onPressed: dl.isBatchDownloading
                            ? dl.stopBatchDownload
                            : dl.dismissBatchStatus,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: dl.batchProgress,
                    minHeight: 4,
                    backgroundColor: Colors.grey.withValues(alpha: 0.25),
                    valueColor: AlwaysStoppedAnimation(
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  if (dl.isBatchDownloading && dl.batchStatus.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      dl.batchStatus,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.color
                            ?.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBackgroundImportOverlay() {
    return Consumer<ImportService>(
      builder: (context, importService, child) {
        if (!importService.isImporting || !importService.isBackgrounded) {
          return const SizedBox.shrink();
        }

        return Positioned(
          top: 10,
          right: 10,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(12),
            color: Theme.of(context).cardColor,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              width: 300,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.3)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        AppStrings.of(context).importingPlaylist,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        onPressed: () => importService.stopImport(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: importService.progress,
                    backgroundColor: Colors.grey[800],
                    color: AppTheme.primaryGreen,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    importService.statusMessage,
                    style: const TextStyle(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    AppStrings.of(context).nOfTotalTracks(
                      importService.importedCount,
                      importService.totalTracks,
                    ),
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus.context != null) {
      // Check if the focused widget is inside an EditableText (TextField, TextFormField)
      // The Focus widget is usually a child of EditableText, so we look up the tree
      if (!focus.context!.mounted) return false; // Safety
      final editable =
          focus.context!.findAncestorWidgetOfExactType<EditableText>();
      return editable != null;
    }
    return false;
  }

  Widget _buildDesktopLayout(bool isDark) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    if (DeviceSpec.isTv) {
      // Deezer TV-inspired top-down layout with restored RHS mini-player sidebar.
      // "Now Playing" (and the sidebar Fullscreen button) open the real existing
      // DesktopFullscreenPlayer (all 5 themes preserved).
      final tvBody = Column(
        children: [
          TvTopNavBar(
            selectedIndex: _selectedIndex,
            onSelect: _onNavTap,
            onOpenNowPlaying: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DesktopFullscreenPlayer(),
                ),
              );
            },
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: ClipRect(
                    child: SlideIndexedStack(
                      index: _selectedIndex,
                      children: _screens,
                    ),
                  ),
                ),
                const TvMiniPlayerSidebar(),
              ],
            ),
          ),
        ],
      );

      final isLiquid = uiStyle == AppUiStyle.liquid;
      return Container(
        color: AppTheme.shellBackground(isDark, uiStyle),
        child: isLiquid
            ? Selector<AudioPlayerService, String>(
                selector: (_, p) => p.currentTrack?.displayImage ?? '',
                builder: (_, bleedUrl, child) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (bleedUrl.isNotEmpty)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: (DeviceSpec.isTv ||
                                  (!kIsWeb &&
                                      (PlatformHelper.isWindows ||
                                          PlatformHelper.isLinux)))
                              ? Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Opacity(
                                      opacity: isDark ? 0.30 : 0.18,
                                      child: AppArtworkImage(
                                        imageUrl: bleedUrl,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 128,
                                        errorWidget: (_, __, ___) =>
                                            const SizedBox.shrink(),
                                      ),
                                    ),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            Colors.transparent,
                                            AppTheme.shellBackground(
                                                    isDark, uiStyle)
                                                .withValues(alpha: 0.45),
                                            AppTheme.shellBackground(
                                                isDark, uiStyle),
                                          ],
                                          stops: const [0.0, 0.45, 1.0],
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ShaderMask(
                                  shaderCallback: (rect) =>
                                      const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white,
                                      Color(0xAAFFFFFF),
                                      Colors.transparent,
                                    ],
                                    stops: [0.0, 0.45, 1.0],
                                  ).createShader(rect),
                                  blendMode: BlendMode.dstIn,
                                  child: Opacity(
                                    opacity: isDark ? 0.30 : 0.18,
                                    child: AppArtworkImage(
                                      imageUrl: bleedUrl,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 128,
                                      errorWidget: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    child!,
                  ],
                ),
                child: tvBody,
              )
            : tvBody,
      );
    }

    return Container(
      color: AppTheme.shellBackground(isDark, uiStyle),
      child: Row(
        children: [
          // Sidebar (isolated repaint boundary so static nav doesn't repaint on scroll)
          RepaintBoundary(
            child: _buildSidebar(isDark, uiStyle),
          ),
          // Main viewport (backgrounds/blooms fill to y=0; individual headers/controls
          // use MediaQuery.padding.top / SafeArea to clear the caption buttons)
          Expanded(
            child: RepaintBoundary(
              child: SlideIndexedStack(
                index: _selectedIndex,
                children: _screens,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(bool isDark) {
    return SlideIndexedStack(
      index: _selectedIndex,
      children: _screens,
    );
  }

  Widget _buildSidebar(bool isDark, AppUiStyle uiStyle) {
    final isAurora = uiStyle == AppUiStyle.aurora;
    final isMornye = uiStyle == AppUiStyle.mornye;
    final isMonolith = uiStyle == AppUiStyle.monolith;
    final isLiquid = uiStyle == AppUiStyle.liquid;
    final sidebarContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Brand Header with BeatBoss Logo
        Padding(
          padding: EdgeInsets.fromLTRB(
            isMornye ? 16 : 18,
            22,
            18,
            16,
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(
                    isMonolith ? 0 : (isAurora ? 14 : 10)),
                child: Image.asset(
                  'assets/icon.png',
                  width: isMornye ? 34 : 38,
                  height: isMornye ? 34 : 38,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: isMornye ? 34 : 38,
                    height: isMornye ? 34 : 38,
                    color: AppTheme.primaryGreen,
                    child: const Icon(Icons.music_note, color: Colors.black),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                isMonolith ? 'BEATBOSS' : 'BeatBoss',
                style: isMonolith
                    ? MonolithTheme.displayStyle(
                        isDark: isDark,
                        fontSize: 19,
                        letterSpacing: 1.2,
                      )
                    : TextStyle(
                        fontFamily: isMornye ? 'Google Sans Flex' : null,
                        color: isDark ? Colors.white : Colors.black,
                        fontSize: isMornye ? 20 : 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
              ),
            ],
          ),
        ),

        // Nav Items
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: _buildNavItems(isDark),
          ),
        ),
      ],
    );

    if (isMonolith) {
      return Container(
        width: 240,
        decoration: BoxDecoration(
          color: MonolithTheme.sidebarBackground(isDark),
          border: Border(
            right: BorderSide(
              color: MonolithTheme.border(isDark),
              width: 1,
            ),
          ),
        ),
        child: sidebarContent,
      );
    }

    if (isLiquid) {
      final useLightweightGlass = DeviceSpec.isTv ||
          (!kIsWeb && (PlatformHelper.isWindows || PlatformHelper.isLinux));
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
        child: RepaintBoundary(
          child: useLightweightGlass
              ? SizedBox(
                  width: 232,
                  child: LiquidGlassTheme.glassSurface(
                    radius: 24.0,
                    child: sidebarContent,
                  ),
                )
              : GlassContainer(
                  width: 232,
                  quality: GlassQuality.minimal,
                  useOwnLayer: true,
                  child: sidebarContent,
                ),
        ),
      );
    }

    if (isAurora) {
      return Container(
        width: 244,
        margin: const EdgeInsets.fromLTRB(10, 10, 0, 10),
        decoration: BoxDecoration(
          color: AppTheme.sidebarBackground(isDark, uiStyle),
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: sidebarContent,
      );
    }

    if (isMornye) {
      return ClipRect(
        child: MornyeTheme.glassBlur(
          sigma: 24,
          child: Container(
            width: 224,
            decoration: BoxDecoration(
              color: MornyeTheme.glassFill(isDark),
              border: Border(
                right: BorderSide(
                  color: MornyeTheme.hairlineBorder(isDark),
                  width: 0.6,
                ),
              ),
            ),
            child: sidebarContent,
          ),
        ),
      );
    }

    if (isMonolith) {
      return Container(
        width: 240,
        decoration: BoxDecoration(
          color: MonolithTheme.sidebarBackground(isDark),
          border: Border(
            right: BorderSide(
              color: MonolithTheme.border(isDark),
              width: 1,
            ),
          ),
        ),
        child: sidebarContent,
      );
    }

    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: AppTheme.sidebarBackground(isDark, uiStyle),
        border: Border(
          right: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.06),
            width: 1,
          ),
        ),
      ),
      child: sidebarContent,
    );
  }

  Widget _sidebarSectionLabel(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          color: isDark ? Colors.white38 : Colors.black38,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  List<Widget> _buildNavItems(bool isDark) {
    final s = AppStrings.of(context);
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final homeIcon = switch (uiStyle) {
      AppUiStyle.aurora => Broken.home_2,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.house,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.home_outlined,
    };
    final homeActive = switch (uiStyle) {
      AppUiStyle.aurora => Broken.home_2,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.house_fill,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.home_rounded,
    };
    final searchIcon = switch (uiStyle) {
      AppUiStyle.aurora => Broken.search_normal_1,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.search,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.search_rounded,
    };
    final libIcon = switch (uiStyle) {
      AppUiStyle.aurora => Broken.music_library_2,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.music_albums,
      AppUiStyle.beatboss ||
      AppUiStyle.monolith =>
        Icons.library_music_outlined,
    };
    final libActive = switch (uiStyle) {
      AppUiStyle.aurora => Broken.music_library_2,
      AppUiStyle.mornye ||
      AppUiStyle.liquid =>
        CupertinoIcons.music_albums_fill,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.library_music_rounded,
    };
    final addIcon = switch (uiStyle) {
      AppUiStyle.aurora => Broken.add_square,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.plus_square,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.add_box_outlined,
    };
    final settingsIcon = switch (uiStyle) {
      AppUiStyle.aurora => Broken.setting_2,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.gear_alt,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.settings_outlined,
    };
    final settingsActive = switch (uiStyle) {
      AppUiStyle.aurora => Broken.setting_2,
      AppUiStyle.mornye || AppUiStyle.liquid => CupertinoIcons.gear_alt_fill,
      AppUiStyle.beatboss || AppUiStyle.monolith => Icons.settings_rounded,
    };

    final discoveryEnabled =
        context.select<SettingsService, bool>((s) => s.discoveryPageEnabled);

    return [
      _sidebarSectionLabel(s.discover, isDark),
      _buildNavItem(0, homeIcon, homeActive, s.home, isDark),
      if (discoveryEnabled)
        _buildNavItem(
          5,
          Icons.explore_outlined,
          Icons.explore_rounded,
          s.discover,
          isDark,
        ),
      _buildNavItem(3, searchIcon, searchIcon, s.search, isDark),
      _sidebarSectionLabel(s.librarySection, isDark),
      _buildNavItem(1, libIcon, libActive, s.library, isDark),
      _buildActionItem(addIcon, s.createLibrary, isDark,
          onTap: _showCreateLibraryDialog),
      _sidebarSectionLabel(s.systemSection, isDark),
      _buildNavItem(2, settingsIcon, settingsActive, s.settings, isDark),
    ];
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon,
      String label, bool isDark) {
    final isSelected = _selectedIndex == index;
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final navRadius = switch (uiStyle) {
      AppUiStyle.aurora || AppUiStyle.liquid => 14.0,
      AppUiStyle.monolith => 0.0,
      AppUiStyle.beatboss || AppUiStyle.mornye => 10.0,
    };
    final selectedBg = switch (uiStyle) {
      AppUiStyle.beatboss =>
        AppTheme.primaryGreen.withValues(alpha: isDark ? 0.16 : 0.12),
      AppUiStyle.aurora => Theme.of(context)
          .colorScheme
          .primary
          .withValues(alpha: isDark ? 0.22 : 0.15),
      AppUiStyle.mornye ||
      AppUiStyle.liquid =>
        (isDark ? Colors.white : Colors.black)
            .withValues(alpha: isDark ? 0.11 : 0.07),
      AppUiStyle.monolith =>
        AppTheme.primaryGreen.withValues(alpha: isDark ? 0.14 : 0.10),
    };

    return FluidPressScale(
      pressScale: 0.96,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: isSelected ? selectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(navRadius),
          child: InkWell(
            borderRadius: BorderRadius.circular(navRadius),
            onTap: () => _onNavTap(index),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  if (uiStyle == AppUiStyle.beatboss)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: FluidMotion.springSnappy,
                      width: 3,
                      height: isSelected ? 18 : 0,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryGreen,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    )
                  else
                    const SizedBox(width: 4),
                  FluidIconSwitcher(
                    child: Icon(
                      isSelected ? activeIcon : icon,
                      key: ValueKey<bool>(isSelected),
                      color: isSelected
                          ? AppTheme.primaryGreen
                          : (isDark ? Colors.white70 : Colors.black54),
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSelected
                            ? (isDark ? Colors.white : Colors.black)
                            : (isDark ? Colors.white70 : Colors.black54),
                        fontSize: 14,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionItem(IconData icon, String label, bool isDark,
      {required VoidCallback onTap, Color? color}) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final navRadius = uiStyle == AppUiStyle.aurora ? 14.0 : 10.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(navRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(navRadius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                SizedBox(width: uiStyle == AppUiStyle.beatboss ? 13 : 4),
                Icon(
                  icon,
                  color: color ?? (isDark ? Colors.white70 : Colors.black54),
                  size: 21,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          color ?? (isDark ? Colors.white70 : Colors.black54),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCreateLibraryDialog() {
    final controller = TextEditingController();
    final s = AppStrings.of(context);

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.add_box, color: AppTheme.primaryGreen),
            const SizedBox(width: 10),
            Text(s.newLibrary),
          ],
        ),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: s.libraryNameLabel,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              if (controller.text.isNotEmpty) {
                final name = controller.text;
                final addonService = context.read<AddonService>();
                final success = await addonService.createLibrary(name);

                if (mounted) {
                  Navigator.pop(dialogContext);
                  if (success) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.createdLibraryToast(name))));
                    // Navigate to Library screen to see it
                    setState(() => _selectedIndex = 1);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.createLibraryAddonError)));
                  }
                }
              }
            },
            child: Text(s.createLabel),
          ),
        ],
      ),
    );
  }

  Widget? _buildBottomNav(BuildContext ctx, bool isDark) {
    final uiStyle =
        ctx.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final discoveryEnabled =
        ctx.select<SettingsService, bool>((s) => s.discoveryPageEnabled);
    final searchDetached =
        ctx.select<SettingsService, bool>((s) => s.searchDetachedFromDock);
    final activeIndex =
        (_selectedIndex > 3 && _selectedIndex != 5) ? 0 : _selectedIndex;
    // Keep the nav items clear of the system navigation bar (gesture pill or
    // 3-button bar) when the app is drawn edge-to-edge.
    final viewBottom = MediaQuery.viewPaddingOf(ctx).bottom;
    final padBottom = MediaQuery.paddingOf(context).bottom;
    final bottomInset = viewBottom > padBottom ? viewBottom : padBottom;
    if (uiStyle == AppUiStyle.mornye) {
      return _buildMornyeFloatingBottomBar(isDark, activeIndex, bottomInset);
    }
    if (uiStyle == AppUiStyle.aurora) {
      return _buildAuroraBottomBar(isDark, activeIndex, bottomInset);
    }
    if (uiStyle == AppUiStyle.monolith) {
      return _buildMonolithBottomBar(isDark, activeIndex, bottomInset);
    }
    if (uiStyle == AppUiStyle.liquid) {
      return _buildLiquidBottomBar(isDark, activeIndex, bottomInset);
    }
    final navBg = isDark
        ? AppTheme.darkBackground.withOpacity(0.9)
        : Colors.white.withOpacity(0.9);
    return Container(
      height: 80 + bottomInset,
      decoration: BoxDecoration(
        color: navBg,
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withOpacity(0.08)
                : Colors.black.withOpacity(0.05),
            width: 1,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.zero,
        child: MornyeTheme.glassBlur(
          sigma: 20,
          child: Container(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomInset),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildModernNavItem(0, Icons.home_rounded, Icons.home_rounded,
                    AppStrings.of(context).home, activeIndex == 0, isDark),
                if (discoveryEnabled)
                  _buildModernNavItem(
                      5,
                      Icons.explore_outlined,
                      Icons.explore_rounded,
                      AppStrings.of(context).discover,
                      activeIndex == 5,
                      isDark),
                _buildModernNavItem(
                    1,
                    Icons.library_music_rounded,
                    Icons.library_music_rounded,
                    AppStrings.of(context).library,
                    activeIndex == 1,
                    isDark),
                if (!searchDetached)
                  _buildModernNavItem(
                      3,
                      Icons.search_rounded,
                      Icons.search_rounded,
                      AppStrings.of(context).search,
                      activeIndex == 3,
                      isDark),
                _buildModernNavItem(
                    2,
                    Icons.settings_rounded,
                    Icons.settings_rounded,
                    AppStrings.of(context).settings,
                    activeIndex == 2,
                    isDark),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiquidBottomBar(
      bool isDark, int activeIndex, double bottomInset) {
    final s = AppStrings.of(context);
    final player = context.read<AudioPlayerService>();
    final discoveryEnabled =
        context.select<SettingsService, bool>((s) => s.discoveryPageEnabled);
    final searchDetached =
        context.select<SettingsService, bool>((s) => s.searchDetachedFromDock);
    final currentTrack =
        context.select<AudioPlayerService, dynamic>((p) => p.currentTrack);
    final navIndices = <int>[
      0,
      if (discoveryEnabled) 5,
      1,
      if (!searchDetached) 3,
      2,
    ];
    final currentTab = navIndices.indexOf(activeIndex);
    final safeTab = currentTab < 0 ? 0 : currentTab;

    final tabIcons = [
      CupertinoIcons.house_fill,
      if (discoveryEnabled) CupertinoIcons.compass_fill,
      CupertinoIcons.music_albums_fill,
      if (!searchDetached) CupertinoIcons.search,
      CupertinoIcons.gear_alt_fill,
    ];

    final hasTrack = currentTrack != null;
    final expandedHeight = searchDetached
        ? (hasTrack ? 194.0 : 128.0)
        : (hasTrack ? 128.0 : 62.0);
    const minimizedHeight = 58.0;

    final hideDockOnScroll =
        context.select<SettingsService, bool>((s) => s.hideDockOnScroll);

    return ValueListenableBuilder<bool>(
      valueListenable: _liquidDockMinimized,
      builder: (context, isMinimized, _) => TweenAnimationBuilder<double>(
        tween: Tween<double>(
            end: (hideDockOnScroll && isMinimized) ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeInOutCubicEmphasized,
        builder: (context, t, _) {
          final dockHeight =
              ui.lerpDouble(expandedHeight, minimizedHeight, t) ??
                  expandedHeight;
          final miniLeft =
              hasTrack ? (ui.lerpDouble(0.0, 68.0, t) ?? 0.0) : 0.0;
          final miniRight = (hasTrack && searchDetached)
              ? (ui.lerpDouble(0.0, 68.0, t) ?? 0.0)
              : 0.0;
          final miniBottom =
              hasTrack ? (ui.lerpDouble(70.0, 0.0, t) ?? 0.0) : 0.0;
          final searchBottom = searchDetached
              ? (ui.lerpDouble(hasTrack ? 136.0 : 70.0, 0.0, t) ?? 0.0)
              : 0.0;
          final searchSize = ui.lerpDouble(54.0, 58.0, t) ?? 58.0;
          final showCompactBtn = t >= 0.85;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 6, 12, bottomInset + 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxWidth = constraints.maxWidth;
                  final pillWidth =
                      ui.lerpDouble(maxWidth, 58.0, t) ?? maxWidth;
                  final pillHeight = ui.lerpDouble(62.0, 58.0, t) ?? 62.0;
                  final pillRadius = ui.lerpDouble(31.0, 29.0, t) ?? 31.0;

                  final tabBar = GlassTabBar.bottom(
                    verticalPadding: 0,
                    horizontalPadding: 0,
                    selectedIndex: safeTab,
                    onTabSelected: (tabIdx) => _onNavTap(navIndices[tabIdx]),
                    tabs: [
                      GlassTab(
                        icon: const Icon(CupertinoIcons.house_fill),
                        label: s.home,
                      ),
                      if (discoveryEnabled)
                        GlassTab(
                          icon: const Icon(CupertinoIcons.compass_fill),
                          label: s.discover,
                        ),
                      GlassTab(
                        icon: const Icon(CupertinoIcons.music_albums_fill),
                        label: s.library,
                      ),
                      if (!searchDetached)
                        GlassTab(
                          icon: const Icon(CupertinoIcons.search),
                          label: s.search,
                        ),
                      GlassTab(
                        icon: const Icon(CupertinoIcons.gear_alt_fill),
                        label: s.settings,
                      ),
                    ],
                  );

                  return SizedBox(
                    height: dockHeight,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          bottom: 0,
                          width: pillWidth,
                          height: pillHeight,
                          child: showCompactBtn
                              ? GlassButton(
                                  width: pillWidth,
                                  height: pillHeight,
                                  icon: Icon(tabIcons[safeTab]),
                                  onTap: () {
                                    _resetLiquidDockIdleTimer();
                                    _liquidDockMinimized.value = false;
                                  },
                                )
                              : (t <= 0.001
                                  ? tabBar
                                  : ClipRRect(
                                      borderRadius:
                                          BorderRadius.circular(pillRadius),
                                      child: OverflowBox(
                                        minWidth: maxWidth,
                                        maxWidth: maxWidth,
                                        minHeight: 62,
                                        maxHeight: 62,
                                        alignment: Alignment.centerLeft,
                                        child: tabBar,
                                      ),
                                    )),
                        ),
                        if (searchDetached)
                          Positioned(
                            right: 0,
                            bottom: searchBottom,
                            width: searchSize,
                            height: searchSize,
                            child: GlassButton(
                              width: searchSize,
                              height: searchSize,
                              icon: const Icon(CupertinoIcons.search),
                              onTap: () => _onNavTap(3),
                            ),
                          ),
                        if (hasTrack)
                          Positioned(
                            left: miniLeft,
                            right: miniRight,
                            bottom: miniBottom,
                            height: 58,
                            child: LiquidMobileMiniBar(
                              track: currentTrack,
                              player: player,
                              isDark: isDark,
                              compact: t > 0.65 || (searchDetached && t > 0.45),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMonolithBottomBar(
      bool isDark, int activeIndex, double bottomInset) {
    final s = AppStrings.of(context);
    final discoveryEnabled =
        context.select<SettingsService, bool>((s) => s.discoveryPageEnabled);
    final searchDetached =
        context.select<SettingsService, bool>((s) => s.searchDetachedFromDock);
    final accent = Theme.of(context).colorScheme.primary;
    final borderCol = MonolithTheme.border(isDark);
    final muted = MonolithTheme.mutedText(isDark);
    final items = [
      (0, Icons.home_outlined, Icons.home, s.home),
      if (discoveryEnabled)
        (5, Icons.explore_outlined, Icons.explore, s.discover),
      (1, Icons.library_music_outlined, Icons.library_music, s.library),
      if (!searchDetached) (3, Icons.search, Icons.search, s.search),
      (2, Icons.tune, Icons.tune, s.settings),
    ];
    return Container(
      height: 62 + bottomInset,
      decoration: BoxDecoration(
        color: MonolithTheme.sidebarBackground(isDark),
        border: Border(top: BorderSide(color: borderCol, width: 1)),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Row(
        children: [
          for (final (idx, icon, activeIcon, label) in items)
            Expanded(
              child: InkWell(
                onTap: () => _onNavTap(idx),
                child: Container(
                  decoration: BoxDecoration(
                    border: activeIndex == idx
                        ? Border(top: BorderSide(color: accent, width: 2))
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        activeIndex == idx ? activeIcon : icon,
                        size: 20,
                        color: activeIndex == idx ? accent : muted,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MonolithTheme.monoStyle(
                          isDark: isDark,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: activeIndex == idx ? accent : muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Aurora's rounded tonal bottom bar using Broken icon font + pill indicator.
  Widget _buildAuroraBottomBar(
      bool isDark, int activeIndex, double bottomInset) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final discoveryEnabled =
        context.select<SettingsService, bool>((s) => s.discoveryPageEnabled);
    final searchDetached =
        context.select<SettingsService, bool>((s) => s.searchDetachedFromDock);
    final items = [
      (0, Broken.home_2, s.home),
      if (discoveryEnabled) (5, Icons.explore_rounded, s.discover),
      (1, Broken.music_library_2, s.library),
      if (!searchDetached) (3, Broken.search_normal_1, s.search),
      (2, Broken.setting_2, s.settings),
    ];
    return Container(
      height: 68 + bottomInset,
      decoration: BoxDecoration(
        color: AppTheme.sidebarBackground(isDark, AppUiStyle.aurora),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(12, 4, 12, 4 + bottomInset),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final (idx, icon, label) in items)
            Expanded(
              child: InkWell(
                onTap: () => _onNavTap(idx),
                borderRadius: BorderRadius.circular(18),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: activeIndex == idx ? 16 : 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: activeIndex == idx
                            ? scheme.primaryContainer.withValues(alpha: 0.72)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: AnimatedScale(
                        scale: activeIndex == idx ? 1.05 : 1.0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutBack,
                        child: Icon(
                          icon,
                          size: 20,
                          color: activeIndex == idx
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: activeIndex == idx
                          ? Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Mornye's floating Liquid Glass capsule bar + separate circular Search capsule.
  Widget _buildMornyeFloatingBottomBar(
      bool isDark, int activeIndex, double bottomInset) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final discoveryEnabled =
        context.select<SettingsService, bool>((s) => s.discoveryPageEnabled);
    final searchDetached =
        context.select<SettingsService, bool>((s) => s.searchDetachedFromDock);
    final items = [
      (0, CupertinoIcons.house, CupertinoIcons.house_fill, s.home),
      if (discoveryEnabled)
        (5, CupertinoIcons.compass, CupertinoIcons.compass_fill, s.discover),
      (
        1,
        CupertinoIcons.music_albums,
        CupertinoIcons.music_albums_fill,
        s.library
      ),
      (2, CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill, s.settings),
    ];

    return Container(
      color: Colors.transparent,
      padding: EdgeInsets.fromLTRB(16, 4, 16, 10 + bottomInset),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: MornyeTheme.glassBlur(
                sigma: 28,
                child: Container(
                  height: 56,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: MornyeTheme.glassFill(isDark),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: MornyeTheme.hairlineBorder(isDark),
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    children: [
                      for (final (idx, icon, activeIcon, label) in items)
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _onNavTap(idx),
                            behavior: HitTestBehavior.opaque,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.symmetric(
                                  vertical: 4, horizontal: 2),
                              decoration: BoxDecoration(
                                color: activeIndex == idx
                                    ? (isDark
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : Colors.black.withValues(alpha: 0.08))
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(22),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    activeIndex == idx ? activeIcon : icon,
                                    size: 20,
                                    color: activeIndex == idx
                                        ? scheme.primary
                                        : (isDark
                                            ? Colors.white70
                                            : Colors.black54),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: activeIndex == idx
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: activeIndex == idx
                                          ? (isDark
                                              ? Colors.white
                                              : Colors.black)
                                          : (isDark
                                              ? Colors.white60
                                              : Colors.black54),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!searchDetached) ...[
            const SizedBox(width: 10),
            // Separate circular Search capsule
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: MornyeTheme.glassBlur(
                sigma: 28,
                child: GestureDetector(
                  onTap: () => _onNavTap(3),
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: activeIndex == 3
                          ? scheme.primary.withValues(alpha: 0.24)
                          : MornyeTheme.glassFill(isDark),
                      border: Border.all(
                        color: activeIndex == 3
                            ? scheme.primary.withValues(alpha: 0.6)
                            : MornyeTheme.hairlineBorder(isDark),
                        width: 0.7,
                      ),
                    ),
                    child: Icon(
                      CupertinoIcons.search,
                      size: 22,
                      color: activeIndex == 3
                          ? scheme.primary
                          : (isDark ? Colors.white : Colors.black87),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDetachedSearchButton(
      BuildContext context, bool isDark, SettingsService settings) {
    final currentTrack =
        context.select<AudioPlayerService, dynamic>((p) => p.currentTrack);
    final hasTrack = currentTrack != null;
    final viewBottom = MediaQuery.viewPaddingOf(context).bottom;
    final padBottom = MediaQuery.paddingOf(context).bottom;
    final bottomInset = viewBottom > padBottom ? viewBottom : padBottom;
    final uiStyle = settings.uiStyle;
    final scheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<bool>(
      valueListenable: _liquidDockMinimized,
      builder: (context, dockMinimized, _) {
        final hiddenByScroll = dockMinimized && settings.hideDockOnScroll;
        // Inside Scaffold.body Stack, bottom: 0 already sits at the top edge
        // of bottomNavigationBar when the dock is visible.
        final double bottomOffset = hiddenByScroll
            ? bottomInset + (hasTrack ? 68.0 : 12.0)
            : (hasTrack ? 68.0 : 12.0);

        Widget btn;
        switch (uiStyle) {
          case AppUiStyle.liquid:
            btn = GlassButton(
              width: 52,
              height: 52,
              icon: const Icon(CupertinoIcons.search),
              onTap: () => _onNavTap(3),
            );
          case AppUiStyle.monolith:
            btn = Material(
              color: MonolithTheme.sidebarBackground(isDark),
              child: InkWell(
                onTap: () => _onNavTap(3),
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: MonolithTheme.border(isDark),
                      width: 1,
                    ),
                  ),
                  child: Icon(Icons.search, color: scheme.primary, size: 22),
                ),
              ),
            );
          case AppUiStyle.mornye:
            btn = ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: MornyeTheme.glassBlur(
                sigma: 24,
                child: Material(
                  color: MornyeTheme.glassFill(isDark),
                  child: InkWell(
                    onTap: () => _onNavTap(3),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: MornyeTheme.hairlineBorder(isDark),
                          width: 0.7,
                        ),
                      ),
                      child: Icon(
                        CupertinoIcons.search,
                        size: 22,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  ),
                ),
              ),
            );
          case AppUiStyle.aurora:
            btn = Material(
              color: scheme.primaryContainer,
              elevation: 4,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _onNavTap(3),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(
                    Broken.search_normal_1,
                    color: scheme.onPrimaryContainer,
                    size: 22,
                  ),
                ),
              ),
            );
          case AppUiStyle.beatboss:
            btn = Material(
              color: AppTheme.primaryGreen,
              elevation: 5,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _onNavTap(3),
                child: const SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(
                    Icons.search_rounded,
                    color: Colors.black,
                    size: 24,
                  ),
                ),
              ),
            );
        }

        return Positioned(
          right: 16,
          bottom: bottomOffset,
          child: IgnorePointer(
            ignoring: dockMinimized,
            child: AnimatedSlide(
              offset: dockMinimized ? const Offset(0, 1.4) : Offset.zero,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeInOutCubicEmphasized,
              child: AnimatedOpacity(
                opacity: dockMinimized ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 200),
                child: btn,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildModernNavItem(int index, IconData icon, IconData activeIcon,
      String label, bool isSelected, bool isDark) {
    final activeColor = AppTheme.primaryGreen;
    final inactiveColor = isDark ? Colors.white24 : Colors.black26;

    return Expanded(
      child: FluidPressScale(
        pressScale: 0.92,
        child: InkWell(
          onTap: () => _onNavTap(index),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FluidIconSwitcher(
                child: Icon(
                  isSelected ? activeIcon : icon,
                  key: ValueKey<bool>(isSelected),
                  color: isSelected ? activeColor : inactiveColor,
                  size: 26,
                ),
              ),
              const SizedBox(height: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? (isDark ? Colors.white : Colors.black)
                          : inactiveColor,
                      fontSize: 11,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SlideIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final Duration duration;

  const SlideIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  State<SlideIndexedStack> createState() => _SlideIndexedStackState();
}

class _SlideIndexedStackState extends State<SlideIndexedStack>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late CurvedAnimation _curve;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curve =
        CurvedAnimation(parent: _controller, curve: FluidMotion.springSoft);
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.03, 0.0),
      end: Offset.zero,
    ).animate(_curve);
    _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(SlideIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      final dir = widget.index > oldWidget.index ? 1.0 : -1.0;
      _slideAnimation = Tween<Offset>(
        begin: Offset(0.045 * dir, 0.0),
        end: Offset.zero,
      ).animate(_curve);
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slideAnimation,
      child: IndexedStack(
        index: widget.index,
        children: widget.children,
      ),
    );
  }
}

class PlayPauseIntent extends Intent {
  const PlayPauseIntent();
}

class NextTrackIntent extends Intent {
  const NextTrackIntent();
}

class PreviousTrackIntent extends Intent {
  const PreviousTrackIntent();
}

class BackIntent extends Intent {
  const BackIntent();
}
