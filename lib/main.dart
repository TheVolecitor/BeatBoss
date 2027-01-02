import 'dart:async';

import 'package:flutter/foundation.dart'; // For kIsWeb
import 'core/services/mpv_kit_bridge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_log_handler/flutter_log_handler.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'core/l10n/app_strings.dart';
import 'core/utils/hive/hive_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/services/animated_artwork_service.dart';
import 'core/services/android_auto_service.dart';
import 'core/services/artwork_palette_service.dart';
import 'core/services/diagnostic_log_service.dart';
import 'core/services/settings_service.dart';
import 'core/services/audio_player_service.dart';
import 'core/services/audio_handler.dart';
import 'core/services/desktop_tray_service.dart';
import 'core/discovery/discovery_models.dart';
import 'core/discovery/discovery_service.dart';
import 'core/services/download_manager_service.dart';
import 'core/services/stream_cache_service.dart';
import 'core/services/discord_auth_service.dart';
import 'core/services/discord_gateway_rpc_service.dart';
import 'core/services/discord_rpc_service.dart';
import 'core/services/last_fm_service.dart';
import 'core/services/listenbrainz_service.dart';
import 'core/services/youtube_service.dart';
import 'core/services/spotify_service.dart';
import 'core/recommendations/apple_music_recommendation_provider.dart';
import 'core/recommendations/autoplay_controller.dart';
import 'core/recommendations/deezer_recommendation_provider.dart';
import 'core/recommendations/lastfm_recommendation_provider.dart';
import 'core/recommendations/listenbrainz_recommendation_provider.dart';
import 'core/recommendations/reccobeats_recommendation_provider.dart';
import 'core/recommendations/recommendation_service.dart';
import 'core/recommendations/ytmusic_recommendation_provider.dart';

import 'features/app_shell.dart';
import 'features/player/mini_player_view.dart';
import 'features/shared/theme_phase_transition.dart';
import 'features/shared/tv_focus_reticle_overlay.dart';
import 'features/shared/windows_title_bar.dart';

import 'core/services/history_service.dart';
import 'core/services/import_service.dart';
import 'core/services/local_folder_service.dart';
import 'core/services/addon_service.dart';
import 'core/services/js_plugin_service.dart';
import 'core/services/lrclib_addon_handler.dart';
import 'core/services/netease_lyrics_addon_handler.dart';
import 'core/services/qqmusic_lyrics_addon_handler.dart';
import 'core/services/kugou_lyrics_addon_handler.dart';
import 'core/services/megalobiz_lyrics_addon_handler.dart';
import 'core/services/subsonic_addon_handler.dart';
import 'core/services/jellyfin_addon_handler.dart';
import 'core/services/youtube_music_addon_handler.dart';
import 'core/services/local_library_service.dart';
import 'core/services/navigation_service.dart';
import 'core/services/share_service.dart';
import 'core/services/update_service.dart';
import 'core/utils/device_spec.dart';
import 'core/utils/linux_memory_trim.dart';
import 'core/utils/platform_helper.dart';

void main(List<String> args) async {
  try {
    DeviceSpec.init(args: args);
    for (final arg in args) {
      if (arg.startsWith('beatboss://') ||
          arg.startsWith('https://beatboss.thevolecitor.qzz.io/share')) {
        ShareService.pendingInitialUri = Uri.tryParse(arg);
        break;
      }
    }
    initLinuxMemoryTuning();
    WidgetsFlutterBinding.ensureInitialized();

    // Auto-detect Android TV / Google TV / Fire TV at runtime so the single APK
    // launches directly into TV mode without needing --dart-define=DEVICESPEC=TV.
    if (!kIsWeb && PlatformHelper.isAndroid && !DeviceSpec.isTv) {
      try {
        const displayChannel = MethodChannel('com.beatboss.app/display');
        final isAndroidTv =
            await displayChannel.invokeMethod<bool>('isTvDevice');
        if (isAndroidTv == true) {
          DeviceSpec.init(forceTv: true);
        }
      } catch (_) {}
    }

    // Keep decoded cover-art textures tightly bounded (tiles use exact DPR bounds).
    PaintingBinding.instance.imageCache.maximumSizeBytes = 28 << 20;
    PaintingBinding.instance.imageCache.maximumSize = 64;

    // Initialize mpv_audio_kit (required before creating any Player)
    if (!kIsWeb) {
      PlatformHelper.registerLinuxFilePicker();
      PlatformHelper.ensureMpvConfig();
      MpvAudioKit.ensureInitialized();
    }

    // Initialize Hive for local storage.
    // On Windows, Hive.initFlutter() defaults to Documents (often OneDrive\Documents,
    // which triggers Controlled Folder Access). Store Hive under AppData instead.
    // Inside a Linux Flatpak sandbox, ~/Documents is not persisted across runs,
    // so store Hive boxes under XDG_DATA_HOME.
    if (!kIsWeb && PlatformHelper.isWindows) {
      final hivePath = await PlatformHelper.prepareWindowsHiveDir();
      Hive.init(hivePath);
    } else if (!kIsWeb &&
        PlatformHelper.isLinux &&
        PlatformHelper.getEnv('FLATPAK_ID').isNotEmpty) {
      final supportDir = await getApplicationSupportDirectory();
      Hive.init('${supportDir.path}/hive');
    } else {
      await Hive.initFlutter();
    }

    // 1. Settings (needed globally)
    final settingsService = SettingsService();
    await settingsService.init();

    // Initialize Liquid Glass shader/widget pipeline only when needed on Windows
    // to avoid unnecessary GPU shader compilation on Intel DCH drivers.
    if (kIsWeb ||
        !PlatformHelper.isWindows ||
        settingsService.uiStyle == AppUiStyle.liquid) {
      try {
        await LiquidGlassWidgets.initialize();
      } catch (_) {}
    }

    // Initialize crash & diagnostic logging only when enabled by user
    await DiagnosticLogService.initIfEnabled(
      settingsService.enableDiagnosticLogging,
    );

    // 2. Core Services
    final downloadManager =
        DownloadManagerService(settingsService: settingsService);

    // Local stream cache (no-op on web)
    final streamCacheService =
        StreamCacheService(settingsService: settingsService);
    try {
      await streamCacheService.init();
    } catch (e) {
      print('Error initializing stream cache: $e');
    }
    downloadManager.attachStreamCache(streamCacheService);

    final historyService = HistoryService();
    await historyService.init();

    final importService = ImportService(); // New background import service

    final localLibraryService = LocalLibraryService();
    await localLibraryService.init();
    await LocalFolderService.instance.init();

    final addonService = AddonService(settingsService: settingsService);

    final lrcLibHandler = LrcLibAddonHandler();
    addonService.registerUserHandler('net.lrclib', lrcLibHandler);

    final netEaseHandler = NetEaseLyricsAddonHandler();
    addonService.registerUserHandler(
        netEaseHandler.manifest.id, netEaseHandler);

    final qqMusicHandler = QqMusicLyricsAddonHandler();
    addonService.registerUserHandler(
        qqMusicHandler.manifest.id, qqMusicHandler);

    final kugouHandler = KugouLyricsAddonHandler();
    addonService.registerUserHandler(kugouHandler.manifest.id, kugouHandler);

    final megalobizHandler = MegalobizLyricsAddonHandler();
    addonService.registerUserHandler(
        megalobizHandler.manifest.id, megalobizHandler);

    if (!kIsWeb) {
      final ytMusicHandler =
          YouTubeMusicAddonHandler(settingsService: settingsService);
      addonService.registerUserHandler(
          YouTubeMusicAddonHandler.addonId, ytMusicHandler);
    }

    final subsonicHandler =
        SubsonicAddonHandler(settingsService: settingsService);
    if (subsonicHandler.isConfigured) {
      addonService.registerUserHandler(
          SubsonicAddonHandler.addonId, subsonicHandler);
    }

    final jellyfinHandler =
        JellyfinAddonHandler(settingsService: settingsService);
    if (jellyfinHandler.isConfigured) {
      addonService.registerUserHandler(
          JellyfinAddonHandler.addonId, jellyfinHandler);
    }

    await JsPluginService.instance.init(
      settingsService: settingsService,
      addonService: addonService,
    );

    await addonService.initAddons();

    // 3. Audio Playback Engine (mpv_audio_kit + built-in OS media session)
    final audioHandler = AppAudioHandler(
      downloadManager: downloadManager,
      addonService: addonService,
      settingsService: settingsService,
      streamCache: streamCacheService,
    );
    final handlerInstance = audioHandler;

    final lastFmService = LastFmService(); // New
    try {
      await lastFmService.init();
    } catch (e) {
      print('Error initializing LastFM: $e');
    }

    final listenBrainzService = ListenBrainzService();
    try {
      await listenBrainzService.init();
    } catch (e) {
      print('Error initializing ListenBrainz: $e');
    }

    // Recommendations: Last.fm, ListenBrainz, YouTube Music, Deezer, Apple Music & ReccoBeats.
    final recommendationService = RecommendationService(
      settings: settingsService,
      addons: addonService,
      providers: [
        YtMusicRecommendationProvider(history: historyService),
        DeezerRecommendationProvider(history: historyService),
        AppleMusicRecommendationProvider(),
        ListenBrainzRecommendationProvider(listenBrainzService),
        LastFmRecommendationProvider(lastFmService),
        ReccoBeatsRecommendationProvider(history: historyService),
      ],
    );
    try {
      await recommendationService.init();
    } catch (e) {
      print('Error initializing recommendations: $e');
    }
    // Autoplay: when the queue runs low, the handler asks for similar songs.
    final autoplayController = AutoplayController(
      recs: recommendationService,
      history: historyService,
    );
    handlerInstance.autoplaySupplier = (seeds, queue) =>
        autoplayController.nextBatch(seeds: seeds, queue: queue);

    // Don't keep personal recommendations on disk after logout.
    lastFmService.addListener(() {
      if (!lastFmService.isAuthenticated &&
          settingsService.recProviderId == 'lastfm') {
        recommendationService.clearShelves();
      }
    });
    listenBrainzService.addListener(() {
      if (!listenBrainzService.isAuthenticated &&
          settingsService.recProviderId == 'listenbrainz') {
        recommendationService.clearShelves();
      }
    });

    final discordAuthService = DiscordAuthService();
    try {
      await discordAuthService.init();
    } catch (e) {
      print('Error initializing Discord Auth: $e');
    }

    final discordRpcService = DiscordGatewayRpcService(
      auth: discordAuthService,
      localFallback: DiscordRpcService(),
    );
    if (settingsService.discordRpcEnabled) {
      discordRpcService.initialize();
    }

    final youtubeService = YouTubeService();
    final spotifyService = SpotifyService();

    // 4. UI Audio Service
    final audioPlayerService = AudioPlayerService(
      handler: audioHandler,
      addonService: addonService,
      historyService: historyService,
      lastFmService: lastFmService,
      listenBrainzService: listenBrainzService,
      discordRpcService: discordRpcService, // Inject
      settingsService: settingsService,
    );
    unawaited(handlerInstance.restoreSession());

    final androidAutoService = AndroidAutoService(
      player: audioPlayerService,
      library: localLibraryService,
      settings: settingsService,
      addons: addonService,
    );
    unawaited(androidAutoService.init());
    unawaited(settingsService.applyDisplayRefreshRate());

    final desktopTrayService = DesktopTrayService();
    unawaited(
      desktopTrayService.init(
        settings: settingsService,
        player: audioPlayerService,
      ),
    );

    final navigationService = NavigationService();
    final updateService = UpdateService(settingsService);

    // Keep decoded cover-art textures tightly bounded to ~28MB / 64 entries.
    PaintingBinding.instance.imageCache.maximumSize = 64;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 28 << 20;

    // Set system UI style
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
    );

    if (!kIsWeb && PlatformHelper.isLinux) {
      Timer.periodic(const Duration(seconds: 45), (_) => trimLinuxMemory());
    }

    runApp(
      LiquidGlassWidgets.wrap(
        adaptiveQuality: true,
        respectSystemAccessibility: true,
        brightnessResolver: Theme.maybeBrightnessOf,
        theme: const GlassThemeData(
          light: GlassThemeVariant(
            settings: GlassThemeSettings(blur: 14.0, frostOpacity: 0.24),
          ),
          dark: GlassThemeVariant(
            settings: GlassThemeSettings(blur: 14.0, frostOpacity: 0.24),
          ),
        ),
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settingsService),
            ChangeNotifierProvider.value(value: audioPlayerService),
            ChangeNotifierProvider.value(value: addonService),
            ChangeNotifierProvider.value(value: historyService),
            ChangeNotifierProvider.value(value: localLibraryService),
            ChangeNotifierProvider.value(value: LocalFolderService.instance),
            ChangeNotifierProvider.value(value: downloadManager),
            ChangeNotifierProvider.value(value: streamCacheService),
            ChangeNotifierProvider.value(value: importService),
            ChangeNotifierProvider.value(value: lastFmService),
            ChangeNotifierProvider.value(value: listenBrainzService),
            ChangeNotifierProvider.value(value: discordAuthService),
            ChangeNotifierProvider.value(value: recommendationService),
            ChangeNotifierProvider.value(value: navigationService),
            ChangeNotifierProvider.value(value: updateService),
            ChangeNotifierProvider.value(value: desktopTrayService),
            ChangeNotifierProvider(
              create: (_) => DiscoveryService(
                initialProvider: DiscoveryProviderId.fromString(
                    settingsService.discoveryProvider),
              ),
            ),
            Provider.value(value: discordRpcService),
            Provider.value(value: youtubeService),
            Provider.value(value: spotifyService),
            Provider(create: (_) => ArtworkPaletteService()),
            Provider(create: (_) => AnimatedArtworkService()),
          ],
          child: const BeatBossApp(),
        ),
      ),
    );
  } catch (e, st) {
    print('CRITICAL BOOT ERROR: $e');
    print(st);
  }
}

class BeatBossApp extends StatelessWidget {
  const BeatBossApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isMiniPlayer =
        context.select<DesktopTrayService, bool>((t) => t.isMiniPlayer);
    final themeMode =
        settings.isDarkMode ? ThemeMode.dark : ThemeMode.light;

    return MaterialApp(
      title: 'BeatBoss',
      debugShowCheckedModeBanner: false,
      locale: Locale(settings.localeCode),
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorObservers: [
        if (settings.enableDiagnosticLogging) RouteTracker(),
      ],
      theme: AppTheme.buildLightTheme(
        fontFamily: settings.fontFamily,
        uiStyle: settings.uiStyle,
      ),
      darkTheme: AppTheme.buildDarkTheme(
        fontFamily: settings.fontFamily,
        uiStyle: settings.uiStyle,
      ),
      themeMode: themeMode,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final isDesktop = !kIsWeb &&
            !DeviceSpec.isTv &&
            (PlatformHelper.isWindows ||
                PlatformHelper.isLinux ||
                PlatformHelper.isMacOS);
        // Scale UI on desktop: manual override when set (>0), or auto on 2K/4K
        // monitors based on the display's logical width (constant during
        // window resize so rapid resizing never thrashes Transform/DPR).
        final display = View.of(context).display;
        final dpr = display.devicePixelRatio > 0 ? display.devicePixelRatio : 1.0;
        final displayLogicalWidth =
            display.size.width > 0 ? display.size.width / dpr : 0.0;
        final displayLogicalHeight =
            display.size.height > 0 ? display.size.height / dpr : 0.0;
        final manualScale = settings.uiScale;
        final desktopScale = !isDesktop
            ? 1.0
            : (manualScale > 0.0
                ? manualScale.clamp(0.75, 2.25)
                : (displayLogicalWidth > 1960 && displayLogicalHeight > 1100
                    ? (displayLogicalWidth / 1920.0).clamp(1.0, 2.0)
                    : 1.0));
        final effectiveMedia = (desktopScale - 1.0).abs() > 0.01
            ? media.copyWith(
                size: Size(
                  media.size.width / desktopScale,
                  media.size.height / desktopScale,
                ),
                devicePixelRatio: media.devicePixelRatio * desktopScale,
                padding: media.padding / desktopScale,
                viewPadding: media.viewPadding / desktopScale,
                viewInsets: media.viewInsets / desktopScale,
              )
            : media;
        final combinedScale =
            (effectiveMedia.textScaler.scale(1.0) * settings.fontScale)
                .clamp(0.7, 2.0);
        final isDark = settings.isDarkMode;
        final scaffoldBg = AppTheme.shellBackground(isDark, settings.uiStyle);
        final innerContent = AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: settings.uiStyle == AppUiStyle.liquid
                ? Colors.transparent
                : scaffoldBg,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarDividerColor: Colors.transparent,
          ),
          child: ThemePhaseTransitionHost(
            child: MediaQuery(
              data: effectiveMedia.copyWith(
                  textScaler: TextScaler.linear(combinedScale)),
              child: isMiniPlayer
                  ? Navigator(
                      onGenerateRoute: (_) => MaterialPageRoute<void>(
                        builder: (_) => const MiniPlayerView(),
                      ),
                    )
                  : (!kIsWeb &&
                          (PlatformHelper.isWindows || PlatformHelper.isLinux)
                      ? Stack(
                          children: [
                            MediaQuery(
                              data: effectiveMedia.copyWith(
                                textScaler: TextScaler.linear(combinedScale),
                                padding: effectiveMedia.padding.copyWith(
                                  top: effectiveMedia.padding.top < 32.0
                                      ? 32.0
                                      : effectiveMedia.padding.top,
                                ),
                                viewPadding:
                                    effectiveMedia.viewPadding.copyWith(
                                  top: effectiveMedia.viewPadding.top < 32.0
                                      ? 32.0
                                      : effectiveMedia.viewPadding.top,
                                ),
                              ),
                              child: child ?? const SizedBox.shrink(),
                            ),
                            const Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: WindowsTitleBar(),
                            ),
                          ],
                        )
                      : (child ?? const SizedBox.shrink())),
            ),
          ),
        );
        final content = (desktopScale - 1.0).abs() > 0.01
            ? MediaQuery(
                data: effectiveMedia,
                child: UnconstrainedBox(
                  alignment: Alignment.topLeft,
                  child: Transform.scale(
                    scale: desktopScale,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: effectiveMedia.size.width,
                      height: effectiveMedia.size.height,
                      child: innerContent,
                    ),
                  ),
                ),
              )
            : innerContent;
        return DeviceSpec.isTv
            ? TvFocusReticleOverlay(child: content)
            : content;
      },
      shortcuts: DeviceSpec.isTv
          ? <ShortcutActivator, Intent>{
              ...WidgetsApp.defaultShortcuts,
              const SingleActivator(LogicalKeyboardKey.arrowUp):
                  const DirectionalFocusIntent(TraversalDirection.up),
              const SingleActivator(LogicalKeyboardKey.arrowDown):
                  const DirectionalFocusIntent(TraversalDirection.down),
              const SingleActivator(LogicalKeyboardKey.arrowLeft):
                  const DirectionalFocusIntent(TraversalDirection.left),
              const SingleActivator(LogicalKeyboardKey.arrowRight):
                  const DirectionalFocusIntent(TraversalDirection.right),
              const SingleActivator(LogicalKeyboardKey.select):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.enter):
                  const ActivateIntent(),
              const SingleActivator(LogicalKeyboardKey.numpadEnter):
                  const ActivateIntent(),
            }
          : null,
      scrollBehavior: const _SmoothScrollBehavior(),
      home: DeviceSpec.isTv
          ? const _TvDpadEscapeGuard(child: AppShell())
          : const AppShell(),
    );
  }
}

/// Intercepts `ArrowUp` / `ArrowDown` / `Escape` BEFORE `Slider` and
/// `EditableText` can swallow them, so D-pad focus always escapes sliders
/// and text boxes cleanly in TV mode (while Left/Right still adjust sliders).
class _TvDpadEscapeGuard extends StatefulWidget {
  final Widget child;
  const _TvDpadEscapeGuard({required this.child});

  @override
  State<_TvDpadEscapeGuard> createState() => _TvDpadEscapeGuardState();
}

class _TvDpadEscapeGuardState extends State<_TvDpadEscapeGuard> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final key = event.logicalKey;
    final isUp = key == LogicalKeyboardKey.arrowUp;
    final isDown = key == LogicalKeyboardKey.arrowDown;
    final isEscape = key == LogicalKeyboardKey.escape;
    if (!isUp && !isDown && !isEscape) return false;

    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (primary == null || ctx == null) return false;

    final isSlider = ctx.widget is Slider ||
        ctx.findAncestorWidgetOfExactType<Slider>() != null;
    final insideSettingsBody =
        primary.ancestors.any((a) => a.debugLabel == 'settings_body');
    final isEditable = ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;

    if (isSlider && (isUp || isDown)) {
      if (insideSettingsBody) {
        // Handled deterministically by _SettingsPageScaffoldState._handleDirectionalFocus.
        return false;
      }
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        final direction =
            isUp ? TraversalDirection.up : TraversalDirection.down;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (primary.context != null) {
            primary.focusInDirection(direction);
          }
        });
      }
      // Swallow Down, Repeat, AND Up so Slider never receives a +1/-1 tick.
      return true;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (isEditable) {
      if (isEscape) {
        primary.unfocus();
        primary.focusInDirection(TraversalDirection.up);
        return true;
      }
      if (isUp || isDown) {
        primary.focusInDirection(
          isUp ? TraversalDirection.up : TraversalDirection.down,
        );
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
      ),
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: widget.child,
      ),
    );
  }
}

class _SmoothScrollBehavior extends MaterialScrollBehavior {
  const _SmoothScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.unknown,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final isDesktop =
        !kIsWeb && (PlatformHelper.isWindows || PlatformHelper.isLinux);
    if (isDesktop) {
      return const ClampingScrollPhysics(
        parent: RangeMaintainingScrollPhysics(),
      );
    }
    return const BouncingScrollPhysics(
      parent: RangeMaintainingScrollPhysics(),
    );
  }
}
