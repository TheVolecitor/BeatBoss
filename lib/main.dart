import 'dart:async';

import 'package:flutter/foundation.dart'; // For kIsWeb
import 'package:media_kit/media_kit.dart'; // MediaKit.ensureInitialized()
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/utils/hive/hive_provider.dart';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'core/theme/app_theme.dart';
import 'core/services/animated_artwork_service.dart';
import 'core/services/artwork_palette_service.dart';
import 'core/services/settings_service.dart';
import 'core/services/audio_player_service.dart';
import 'core/services/audio_handler.dart';
import 'core/services/download_manager_service.dart';
import 'core/services/stream_cache_service.dart';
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
import 'core/recommendations/recommendation_service.dart';
import 'core/recommendations/ytmusic_recommendation_provider.dart';

import 'features/app_shell.dart';

import 'core/services/history_service.dart';
import 'core/services/import_service.dart';
import 'core/services/addon_service.dart';
import 'core/services/lrclib_addon_handler.dart';
import 'core/services/youtube_music_addon_handler.dart';
import 'core/services/local_library_service.dart';
import 'core/services/navigation_service.dart';
import 'core/utils/linux_memory_trim.dart';
import 'core/utils/platform_helper.dart';

void main() async {
  try {
    initLinuxMemoryTuning();
    WidgetsFlutterBinding.ensureInitialized();
    
    // Severely restrict ImageCache to keep RAM low (Max 40MB / 100 images)
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
    PaintingBinding.instance.imageCache.maximumSize = 100;

    // Initialize media_kit (required before creating any Player)
    if (!kIsWeb) PlatformHelper.ensureMpvConfig();
    MediaKit.ensureInitialized();
    if (!kIsWeb) JustAudioMediaKit.ensureInitialized();

    // Initialize Hive for local storage
    await Hive.initFlutter();

    // 1. Settings (needed globally)
    final settingsService = SettingsService();
    await settingsService.init();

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

    final addonService = AddonService(settingsService: settingsService);
    
    final lrcLibHandler = LrcLibAddonHandler();
    addonService.registerUserHandler('net.lrclib', lrcLibHandler);

    final ytMusicHandler =
        YouTubeMusicAddonHandler(settingsService: settingsService);
    addonService.registerUserHandler(
        YouTubeMusicAddonHandler.addonId, ytMusicHandler);

    await addonService.initAddons();

    // 3. Audio Handler (Background)
    final handlerInstance = AppAudioHandler(
      downloadManager: downloadManager,
      addonService: addonService,
      settingsService: settingsService,
      streamCache: streamCacheService,
    );

    final audioHandler = kIsWeb
        ? handlerInstance
        : await AudioService.init(
            builder: () => handlerInstance,
            config: const AudioServiceConfig(
              androidNotificationChannelId: 'com.beatboss.app',
              androidNotificationChannelName: 'Audio playback',
              androidNotificationOngoing: false,
              androidStopForegroundOnPause: false,
              androidNotificationIcon: 'mipmap/launcher_icon',
            ),
          );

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

    // Recommendations: Last.fm, ListenBrainz, YouTube Music, Deezer & Apple Music Charts.
    final recommendationService = RecommendationService(
      settings: settingsService,
      addons: addonService,
      providers: [
        YtMusicRecommendationProvider(history: historyService),
        DeezerRecommendationProvider(history: historyService),
        AppleMusicRecommendationProvider(),
        ListenBrainzRecommendationProvider(listenBrainzService),
        LastFmRecommendationProvider(lastFmService),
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

    final discordRpcService = DiscordRpcService();
    discordRpcService.initialize();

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
    );

    final navigationService = NavigationService();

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
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settingsService),
          ChangeNotifierProvider.value(value: audioPlayerService),
          ChangeNotifierProvider.value(value: addonService),
          ChangeNotifierProvider.value(value: historyService),
          ChangeNotifierProvider.value(value: localLibraryService),
          ChangeNotifierProvider.value(value: downloadManager),
          ChangeNotifierProvider.value(value: streamCacheService),
          ChangeNotifierProvider.value(value: importService),
          ChangeNotifierProvider.value(value: lastFmService),
          ChangeNotifierProvider.value(value: listenBrainzService),
          ChangeNotifierProvider.value(value: recommendationService),
          ChangeNotifierProvider.value(value: navigationService),
          Provider.value(value: discordRpcService),
          Provider.value(value: youtubeService),
          Provider.value(value: spotifyService),
          Provider(create: (_) => ArtworkPaletteService()),
          Provider(create: (_) => AnimatedArtworkService()),
        ],
        child: const BeatBossApp(),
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
    final themeMode = settings.isDarkMode ? ThemeMode.dark : ThemeMode.light;

    return MaterialApp(
      title: 'BeatBoss',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildLightTheme(fontFamily: settings.fontFamily),
      darkTheme: AppTheme.buildDarkTheme(fontFamily: settings.fontFamily),
      themeMode: themeMode,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final combinedScale =
            (media.textScaler.scale(1.0) * settings.fontScale).clamp(0.7, 2.0);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(combinedScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      scrollBehavior: const _SmoothScrollBehavior(),
      home: const AppShell(),
    );
  }
}

class _SmoothScrollBehavior extends MaterialScrollBehavior {
  const _SmoothScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.mouse,
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.unknown,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: RangeMaintainingScrollPhysics());
}
