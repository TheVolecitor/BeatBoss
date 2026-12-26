import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../shared/universal_image.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/models/addon_models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/desktop_tray_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/utils/device_spec.dart';
import '../../core/services/web_pip.dart';
import '../../core/utils/linux_memory_trim.dart';
import '../../core/services/youtube_music_addon_handler.dart';
import '../../core/services/ytmusic_innertube.dart';
import '../lyrics/lyrics_screen.dart';
import '../queue/queue_list.dart';
import 'animated_artwork.dart';
import 'artwork_theme.dart';
import 'audio_stats_dialog.dart';
import 'now_playing_actions.dart';
import 'widgets/sleep_timer_sheet.dart';
import '../queue/queue_widgets.dart';
import '../shared/artist_navigation.dart';
import '../shared/marquee_text.dart';
import '../shared/track_menu.dart';
import '../shared/tv_focus_style.dart';
import 'player_seekbar.dart';
import 'styles/aurora_players.dart';
import 'styles/liquid_players.dart';
import 'styles/monolith_players.dart';
import 'styles/mornye_players.dart';
import 'visualizer_screen.dart';
import '../settings/settings_screen.dart' show HrirSettingsPage;

class DesktopFullscreenPlayer extends StatefulWidget {
  const DesktopFullscreenPlayer({super.key});

  @override
  State<DesktopFullscreenPlayer> createState() =>
      _DesktopFullscreenPlayerState();
}

class _DesktopFullscreenPlayerState extends State<DesktopFullscreenPlayer> {
  int _selectedIndex = 0; // 0 = Queue, 1 = Lyrics
  double? _dragProportion;
  String? _hdTrackId;
  String? _hdArtworkUrl;
  final GlobalKey<PopupMenuButtonState<String>> _menuKey = GlobalKey();

  void _ensureFullResArtwork(
    Track track,
    String? providerAddonId,
    String? resolvedAddonTrackId,
  ) {
    final ytmVideoId = YouTubeMusicAddonHandler.resolveVideoId(
      track,
      providerAddonId: providerAddonId,
      resolvedAddonTrackId: resolvedAddonTrackId,
    );
    final lookupKey = '${track.id}|${ytmVideoId ?? ''}';
    if (_hdTrackId == lookupKey) return;
    _hdTrackId = lookupKey;
    _hdArtworkUrl = null;
    if (ytmVideoId == null) return;
    YtMusicInnerTube().getTrackArtwork(ytmVideoId).then((url) {
      if (!mounted || _hdTrackId != lookupKey || url == null || url.isEmpty) {
        return;
      }
      setState(() => _hdArtworkUrl = url);
    });
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    trimLinuxMemory();
    super.dispose();
  }

  Widget _wrapKeyboardShortcuts(Widget child) {
    return Focus(
      autofocus: !DeviceSpec.isTv,
      canRequestFocus: !DeviceSpec.isTv,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final primaryWidget =
            FocusManager.instance.primaryFocus?.context?.widget;
        if (primaryWidget is EditableText) return KeyEventResult.ignored;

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
              if (mounted && Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
              return KeyEventResult.handled;
          }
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
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    if (settings.uiStyle == AppUiStyle.aurora) {
      return _wrapKeyboardShortcuts(const AuroraDesktopFullscreenPlayer());
    }
    if (settings.uiStyle == AppUiStyle.mornye) {
      return _wrapKeyboardShortcuts(const MornyeDesktopFullscreenPlayer());
    }
    if (settings.uiStyle == AppUiStyle.monolith) {
      return _wrapKeyboardShortcuts(const MonolithDesktopFullscreenPlayer());
    }
    if (settings.uiStyle == AppUiStyle.liquid) {
      return _wrapKeyboardShortcuts(const LiquidDesktopFullscreenPlayer());
    }
    final isDark = settings.isDarkMode;
    final playerMeta = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          String? providerAddonId,
          String? resolvedAddonTrackId,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        providerAddonId: p.currentProviderAddonId,
        resolvedAddonTrackId: p.currentResolvedAddonTrackId,
      ),
    );
    final track = playerMeta.track;
    final isPlaying = playerMeta.isPlaying;

    if (track == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context, rootNavigator: true);
        if (nav.canPop()) nav.pop();
      });
      return Scaffold(
        backgroundColor:
            isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
        body: Center(
          child: TextButton.icon(
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).maybePop(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            label: const Text('Back'),
          ),
        ),
      );
    }

    _ensureFullResArtwork(
      track,
      playerMeta.providerAddonId,
      playerMeta.resolvedAddonTrackId,
    );
    final displayArt = _hdArtworkUrl ?? track.displayImage;

    return _wrapKeyboardShortcuts(
      Scaffold(
        backgroundColor:
            isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
        body: AnimatedArtworkScope(
          track: track,
          enabled: settings.animatedCoverArt,
          isPlaying: isPlaying,
          builder: (context, animController) => ArtworkTheme(
            imageUrl: displayArt,
            enabled: settings.useDynamicPlayerColors,
            builder: (context, scheme) => Stack(
              children: [
                // Blurred background (ImageFiltered in RepaintBoundary avoids full-screen BackdropFilter readbacks)
                RepaintBoundary(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: settings.playerBgBlur,
                          sigmaY: settings.playerBgBlur,
                        ),
                        child: settings.playerShowBgArt && displayArt.isNotEmpty
                            ? AppArtworkImage(
                                imageUrl: displayArt,
                                fit: BoxFit.cover,
                                memCacheWidth: 96,
                              )
                            : const SizedBox.expand(),
                      ),
                      ArtworkGradient(
                        scheme: scheme,
                        base: isDark ? Colors.black : Colors.white,
                        opacity: settings.playerGradientOpacity,
                        child: const SizedBox.expand(),
                      ),
                    ],
                  ),
                ),

                // Content
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.only(
                        top: MediaQuery.viewPaddingOf(context).top),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final settings = context.watch<SettingsService>();
                        final proportion = _dragProportion ??
                            settings.fullscreenLeftPaneProportion;

                        return Row(
                          children: [
                            // Left Side (Big Cover Art & Info)
                            SizedBox(
                              width: constraints.maxWidth * proportion -
                                  2, // Subtract half divider width
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(20, 10, 20, 18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        TvFocusable(
                                          showBorder: false,
                                          onActivate: () =>
                                              Navigator.of(context).pop(),
                                          child: IconButton(
                                            icon: const Icon(
                                                Icons.keyboard_arrow_down,
                                                size: 36),
                                            color: isDark
                                                ? Colors.white
                                                : Colors.black,
                                            onPressed: () =>
                                                Navigator.of(context).pop(),
                                          ),
                                        ),
                                        const Spacer(),
                                        if (!kIsWeb)
                                          TvFocusable(
                                            showBorder: false,
                                            onActivate: () =>
                                                Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) =>
                                                    const VisualizerScreen(),
                                              ),
                                            ),
                                            child: IconButton(
                                              tooltip: 'Visualiser',
                                              icon: Icon(
                                                Icons.graphic_eq_rounded,
                                                color: isDark
                                                    ? Colors.white70
                                                    : Colors.black54,
                                              ),
                                              onPressed: () =>
                                                  Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      const VisualizerScreen(),
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (!DeviceSpec.isTv &&
                                            (context
                                                    .read<DesktopTrayService>()
                                                    .isSupported ||
                                                kIsWeb))
                                          TvFocusable(
                                            showBorder: false,
                                            onActivate: () {
                                              if (kIsWeb) {
                                                WebPipService.toggle(
                                                    context.read<
                                                        AudioPlayerService>());
                                              } else {
                                                context
                                                    .read<DesktopTrayService>()
                                                    .enterMiniPlayer();
                                              }
                                            },
                                            child: IconButton(
                                              tooltip: AppStrings.of(context)
                                                  .miniplayer,
                                              icon: Icon(
                                                Icons
                                                    .picture_in_picture_alt_rounded,
                                                color: isDark
                                                    ? Colors.white70
                                                    : Colors.black54,
                                              ),
                                              onPressed: () {
                                                if (kIsWeb) {
                                                  WebPipService.toggle(
                                                      context.read<
                                                          AudioPlayerService>());
                                                } else {
                                                  context
                                                      .read<
                                                          DesktopTrayService>()
                                                      .enterMiniPlayer();
                                                }
                                              },
                                            ),
                                          ),
                                        TvFocusable(
                                          showBorder: false,
                                          onActivate: () => _menuKey
                                              .currentState
                                              ?.showButtonMenu(),
                                          child: PopupMenuButton<String>(
                                            key: _menuKey,
                                            icon: Icon(
                                              Icons.more_vert_rounded,
                                              color: isDark
                                                  ? Colors.white70
                                                  : Colors.black54,
                                            ),
                                            onSelected: (value) {
                                              if (value == 'add_library') {
                                                showAddTracksToLibrarySheet(
                                                    context, [track]);
                                              } else if (value == 'share') {
                                                shareCurrentTrack(
                                                    context, track);
                                              } else if (value == 'artist') {
                                                openArtistForTrack(
                                                    context, track);
                                              } else if (value == 'album') {
                                                openAlbumForTrack(
                                                    context, track);
                                              } else if (value == 'download') {
                                                downloadTrackWithFeedback(
                                                    context, track);
                                              } else if (value == 'radio') {
                                                toggleRadio(
                                                    context,
                                                    context.read<
                                                        AudioPlayerService>(),
                                                    track);
                                              } else if (value == 'cast') {
                                                openCastOutputSwitcher(context);
                                              } else if (value ==
                                                  'sleep_timer') {
                                                showSleepTimerSheet(context);
                                              } else if (value == 'binaural') {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        const HrirSettingsPage(),
                                                  ),
                                                );
                                              } else if (value
                                                  .startsWith('seekbar:')) {
                                                settings.setSeekbarStyle(
                                                    value.substring(
                                                        'seekbar:'.length));
                                              }
                                            },
                                            itemBuilder: (ctx) {
                                              final s = AppStrings.of(ctx);
                                              final radioActive = context
                                                      .read<
                                                          AudioPlayerService>()
                                                      .radioSeed !=
                                                  null;
                                              return [
                                                PopupMenuItem(
                                                  value: 'add_library',
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons
                                                              .playlist_add_rounded,
                                                          size: 18),
                                                      const SizedBox(width: 10),
                                                      Text(s.addToLibrary),
                                                    ],
                                                  ),
                                                ),
                                                const PopupMenuItem(
                                                  value: 'share',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.share_rounded,
                                                          size: 18),
                                                      SizedBox(width: 10),
                                                      Text('Share'),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'artist',
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons.person_outline,
                                                          size: 18),
                                                      const SizedBox(width: 10),
                                                      Text(s.goToArtist),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'album',
                                                  enabled: trackHasAlbum(track),
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons.album_outlined,
                                                          size: 18),
                                                      const SizedBox(width: 10),
                                                      Text(s.goToAlbum),
                                                    ],
                                                  ),
                                                ),
                                                if (canDownloadTrack(
                                                    ctx, track))
                                                  PopupMenuItem(
                                                    value: 'download',
                                                    child: Row(
                                                      children: [
                                                        const Icon(
                                                            Icons
                                                                .download_rounded,
                                                            size: 18),
                                                        const SizedBox(
                                                            width: 10),
                                                        Text(s.downloadLabel),
                                                      ],
                                                    ),
                                                  ),
                                                PopupMenuItem(
                                                  value: 'radio',
                                                  child: Row(
                                                    children: [
                                                      Icon(
                                                        Icons.radio,
                                                        size: 18,
                                                        color: radioActive
                                                            ? scheme.primary
                                                            : null,
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Text(radioActive
                                                          ? s.stopRadio
                                                          : s.startRadio),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'cast',
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons.cast_rounded,
                                                          size: 18),
                                                      const SizedBox(width: 10),
                                                      Text(s.castOutput),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'sleep_timer',
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons
                                                              .bedtime_outlined,
                                                          size: 18),
                                                      const SizedBox(width: 10),
                                                      Text(s.sleepTimer),
                                                    ],
                                                  ),
                                                ),
                                                if (!kIsWeb)
                                                  const PopupMenuItem(
                                                    value: 'binaural',
                                                    child: Row(
                                                      children: [
                                                        Icon(
                                                            Icons
                                                                .surround_sound_outlined,
                                                            size: 18),
                                                        SizedBox(width: 10),
                                                        Text(
                                                            'Immersive 3D Audio'),
                                                      ],
                                                    ),
                                                  ),
                                                const PopupMenuDivider(),
                                                PopupMenuItem(
                                                  enabled: false,
                                                  child: Text(s.seekbarStyle,
                                                      style: const TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                ),
                                                for (final style
                                                    in PlayerSeekBar.styles)
                                                  PopupMenuItem(
                                                    value:
                                                        'seekbar:${style.id}',
                                                    child: Row(
                                                      children: [
                                                        Icon(
                                                          settings.seekbarStyle ==
                                                                  style.id
                                                              ? Icons
                                                                  .check_rounded
                                                              : Icons
                                                                  .circle_outlined,
                                                          size: 16,
                                                          color: settings
                                                                      .seekbarStyle ==
                                                                  style.id
                                                              ? scheme.primary
                                                              : null,
                                                        ),
                                                        const SizedBox(
                                                            width: 10),
                                                        Text(style.label),
                                                      ],
                                                    ),
                                                  ),
                                              ];
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Expanded(
                                      flex: 24,
                                      child: Center(
                                        child: RepaintBoundary(
                                          child: AspectRatio(
                                            aspectRatio: 1,
                                            child: Hero(
                                              tag: 'player_bar_art_${track.id}',
                                              child: Container(
                                                constraints:
                                                    const BoxConstraints(
                                                        maxHeight: 1200,
                                                        maxWidth: 1200),
                                                decoration: BoxDecoration(
                                                  boxShadow: settings
                                                          .playerArtShadow
                                                      ? [
                                                          BoxShadow(
                                                            color: settings
                                                                        .uiStyle ==
                                                                    AppUiStyle
                                                                        .aurora
                                                                ? scheme.primary
                                                                    .withValues(
                                                                        alpha:
                                                                            0.35)
                                                                : Colors.black
                                                                    .withValues(
                                                                        alpha:
                                                                            0.4),
                                                            blurRadius: 40,
                                                            offset:
                                                                const Offset(
                                                                    0, 20),
                                                          )
                                                        ]
                                                      : null,
                                                  borderRadius: BorderRadius
                                                      .circular(settings
                                                                  .uiStyle ==
                                                              AppUiStyle.mornye
                                                          ? 12.0
                                                          : settings
                                                              .playerArtRadius),
                                                  image: DecorationImage(
                                                    image:
                                                        CachedNetworkImageProvider(
                                                            displayArt,
                                                            maxWidth: 800),
                                                    fit: BoxFit.cover,
                                                  ),
                                                ),
                                                child: AnimatedArtworkSurface(
                                                  controller: animController,
                                                  fit: BoxFit.cover,
                                                  borderRadius: BorderRadius
                                                      .circular(settings
                                                                  .uiStyle ==
                                                              AppUiStyle.mornye
                                                          ? 12.0
                                                          : settings
                                                              .playerArtRadius),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Center(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Hero(
                                            tag: 'player_bar_title_${track.id}',
                                            child: Material(
                                              type: MaterialType.transparency,
                                              child: MarqueeText(
                                                track.title,
                                                style: TextStyle(
                                                  color: isDark
                                                      ? Colors.white
                                                      : Colors.black,
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.bold,
                                                  height: 1.1,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: splitArtists(track.artist)
                                                        .length >
                                                    1
                                                ? ClickableArtistText(
                                                    track.artist,
                                                    style: TextStyle(
                                                      color: (isDark
                                                              ? Colors.white
                                                              : Colors.black)
                                                          .withValues(
                                                              alpha: 0.7),
                                                      fontSize: 21,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                  )
                                                : GestureDetector(
                                                    onTap: () =>
                                                        openArtistForTrack(
                                                            context, track),
                                                    child: Hero(
                                                      tag:
                                                          'player_bar_artist_${track.id}',
                                                      child: Material(
                                                        type: MaterialType
                                                            .transparency,
                                                        child: MarqueeText(
                                                          track.artist,
                                                          style: TextStyle(
                                                            color: (isDark
                                                                    ? Colors
                                                                        .white
                                                                    : Colors
                                                                        .black)
                                                                .withValues(
                                                                    alpha: 0.7),
                                                            fontSize: 21,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                          ),
                                                          textAlign:
                                                              TextAlign.center,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                          ),
                                          if (settings.showQualityBadges)
                                            Consumer<AudioPlayerService>(
                                              builder: (context, player, _) {
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 12),
                                                  child: Wrap(
                                                    spacing: 8,
                                                    runSpacing: 6,
                                                    alignment:
                                                        WrapAlignment.center,
                                                    children: [
                                                      if (player
                                                              .providerAddonName !=
                                                          null)
                                                        _FullscreenBadge(
                                                          icon: Icons
                                                              .extension_outlined,
                                                          label: player
                                                              .providerAddonName!,
                                                          fg: isDark
                                                              ? Colors.white70
                                                              : Colors.black54,
                                                          bg: (isDark
                                                                  ? Colors.white
                                                                  : Colors
                                                                      .black)
                                                              .withValues(
                                                                  alpha: 0.08),
                                                        ),
                                                      _FullscreenQualityBadge(
                                                        label: player
                                                                .qualityLabel ??
                                                            'Audio',
                                                        detail: player
                                                            .qualityDetail,
                                                        tier: player
                                                                .qualityTier ??
                                                            StreamQualityTier
                                                                .standard,
                                                        isDark: isDark,
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              },
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 22),
                                    // Player Controls (seekbar isolated from buttons so position ticks don't rebuild IconButtons)
                                    Column(
                                      children: [
                                        // Seek Bar
                                        Builder(
                                          builder: (context) {
                                            final player = context
                                                .read<AudioPlayerService>();
                                            return ValueListenableBuilder<
                                                Duration>(
                                              valueListenable:
                                                  player.positionNotifier,
                                              builder: (context, pos, _) => Row(
                                                children: [
                                                  Text(
                                                    _formatDuration(pos),
                                                    style: TextStyle(
                                                        color: (isDark
                                                                ? Colors.white
                                                                : Colors.black)
                                                            .withValues(
                                                                alpha: 0.5),
                                                        fontSize: 14),
                                                  ),
                                                  Expanded(
                                                    child: Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 10),
                                                      child: PlayerSeekBar(
                                                        style: settings
                                                            .seekbarStyle,
                                                        value:
                                                            player.sliderValue,
                                                        bufferedValue: player
                                                            .bufferedSliderValue,
                                                        seed: track.id,
                                                        isDark: isDark,
                                                        isPlaying: isPlaying,
                                                        accentColor:
                                                            scheme.primary,
                                                        trackHeight: settings
                                                            .seekbarHeight,
                                                        wavyAmplitude: settings
                                                            .wavyAmplitude,
                                                        onChanged:
                                                            player.seekToSlider,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    _formatDuration(
                                                        player.duration),
                                                    style: TextStyle(
                                                        color: (isDark
                                                                ? Colors.white
                                                                : Colors.black)
                                                            .withValues(
                                                                alpha: 0.5),
                                                        fontSize: 14),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 16),
                                        // Buttons
                                        Selector<
                                            AudioPlayerService,
                                            ({
                                              bool shuffle,
                                              bool isPodcast,
                                              bool isPlaying,
                                              bool isBuffering,
                                              LoopMode loopMode
                                            })>(
                                          selector: (_, p) => (
                                            shuffle: p.shuffleEnabled,
                                            isPodcast: p.isPodcastPlaying,
                                            isPlaying: p.isPlaying,
                                            isBuffering: p.isBuffering,
                                            loopMode: p.loopMode,
                                          ),
                                          builder: (context, state, _) {
                                            final player = context
                                                .read<AudioPlayerService>();
                                            return FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  TvFocusable(
                                                    showBorder: false,
                                                    onActivate:
                                                        player.toggleShuffle,
                                                    child: IconButton(
                                                      icon: const Icon(
                                                          Icons.shuffle),
                                                      iconSize: 28,
                                                      color: player
                                                              .shuffleEnabled
                                                          ? scheme.primary
                                                          : (isDark
                                                              ? Colors.white54
                                                              : Colors.black54),
                                                      onPressed:
                                                          player.toggleShuffle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 24),
                                                  TvFocusable(
                                                    showBorder: false,
                                                    onActivate: player
                                                            .isPodcastPlaying
                                                        ? () => player
                                                            .skipBackward(Duration(
                                                                seconds: settings
                                                                    .podcastBackwardSeconds))
                                                        : player.previousTrack,
                                                    child: IconButton(
                                                      icon: Icon(
                                                        player.isPodcastPlaying
                                                            ? (settings.podcastBackwardSeconds ==
                                                                    30
                                                                ? Icons
                                                                    .replay_30
                                                                : settings.podcastBackwardSeconds ==
                                                                        5
                                                                    ? Icons
                                                                        .replay_5
                                                                    : Icons
                                                                        .replay_10)
                                                            : Icons
                                                                .skip_previous,
                                                      ),
                                                      tooltip: player
                                                              .isPodcastPlaying
                                                          ? 'Back ${settings.podcastBackwardSeconds}s'
                                                          : 'Previous',
                                                      iconSize: 48,
                                                      color: isDark
                                                          ? Colors.white
                                                          : Colors.black,
                                                      onPressed: player
                                                              .isPodcastPlaying
                                                          ? () => player
                                                              .skipBackward(Duration(
                                                                  seconds: settings
                                                                      .podcastBackwardSeconds))
                                                          : player
                                                              .previousTrack,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 24),
                                                  TvFocusable(
                                                    showBorder: false,
                                                    autofocus: true,
                                                    onActivate:
                                                        player.togglePlayPause,
                                                    child: InkWell(
                                                      onTap: player
                                                          .togglePlayPause,
                                                      borderRadius: BorderRadius
                                                          .circular(settings
                                                                      .uiStyle ==
                                                                  AppUiStyle
                                                                      .aurora
                                                              ? 22
                                                              : 40),
                                                      child: Container(
                                                        width: 72,
                                                        height: 72,
                                                        decoration:
                                                            BoxDecoration(
                                                          color: settings
                                                                      .uiStyle ==
                                                                  AppUiStyle
                                                                      .mornye
                                                              ? (isDark
                                                                  ? Colors.white
                                                                      .withValues(
                                                                          alpha:
                                                                              0.14)
                                                                  : Colors.black
                                                                      .withValues(
                                                                          alpha:
                                                                              0.08))
                                                              : scheme.primary,
                                                          shape: settings
                                                                      .uiStyle ==
                                                                  AppUiStyle
                                                                      .aurora
                                                              ? BoxShape
                                                                  .rectangle
                                                              : BoxShape.circle,
                                                          borderRadius: settings
                                                                      .uiStyle ==
                                                                  AppUiStyle
                                                                      .aurora
                                                              ? BorderRadius
                                                                  .circular(22)
                                                              : null,
                                                          border: settings
                                                                      .uiStyle ==
                                                                  AppUiStyle
                                                                      .mornye
                                                              ? Border.all(
                                                                  color: isDark
                                                                      ? Colors
                                                                          .white
                                                                          .withValues(
                                                                              alpha:
                                                                                  0.18)
                                                                      : Colors
                                                                          .black
                                                                          .withValues(
                                                                              alpha: 0.12),
                                                                )
                                                              : null,
                                                        ),
                                                        child:
                                                            player.isBuffering
                                                                ? Center(
                                                                    child:
                                                                        SizedBox(
                                                                      width: 32,
                                                                      height:
                                                                          32,
                                                                      child:
                                                                          CircularProgressIndicator(
                                                                        strokeWidth:
                                                                            3,
                                                                        color: settings.uiStyle == AppUiStyle.mornye
                                                                            ? (isDark
                                                                                ? Colors.white
                                                                                : Colors.black)
                                                                            : scheme.onPrimary,
                                                                      ),
                                                                    ),
                                                                  )
                                                                : Icon(
                                                                    player.isPlaying
                                                                        ? Icons
                                                                            .pause
                                                                        : Icons
                                                                            .play_arrow,
                                                                    color: settings.uiStyle ==
                                                                            AppUiStyle
                                                                                .mornye
                                                                        ? (isDark
                                                                            ? Colors
                                                                                .white
                                                                            : Colors
                                                                                .black)
                                                                        : scheme
                                                                            .onPrimary,
                                                                    size: 40,
                                                                  ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 24),
                                                  TvFocusable(
                                                    showBorder: false,
                                                    onActivate: player
                                                            .isPodcastPlaying
                                                        ? () => player
                                                            .skipForward(Duration(
                                                                seconds: settings
                                                                    .podcastForwardSeconds))
                                                        : player.nextTrack,
                                                    child: IconButton(
                                                      icon: Icon(
                                                        player.isPodcastPlaying
                                                            ? (settings.podcastForwardSeconds ==
                                                                    10
                                                                ? Icons
                                                                    .forward_10
                                                                : settings.podcastForwardSeconds ==
                                                                        5
                                                                    ? Icons
                                                                        .forward_5
                                                                    : Icons
                                                                        .forward_30)
                                                            : Icons.skip_next,
                                                      ),
                                                      tooltip: player
                                                              .isPodcastPlaying
                                                          ? 'Forward ${settings.podcastForwardSeconds}s'
                                                          : 'Next',
                                                      iconSize: 48,
                                                      color: isDark
                                                          ? Colors.white
                                                          : Colors.black,
                                                      onPressed: player
                                                              .isPodcastPlaying
                                                          ? () => player
                                                              .skipForward(Duration(
                                                                  seconds: settings
                                                                      .podcastForwardSeconds))
                                                          : player.nextTrack,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 24),
                                                  TvFocusable(
                                                    showBorder: false,
                                                    onActivate:
                                                        player.toggleLoop,
                                                    child: IconButton(
                                                      icon: Icon(
                                                          player.loopMode ==
                                                                  LoopMode.one
                                                              ? Icons.repeat_one
                                                              : Icons.repeat),
                                                      iconSize: 28,
                                                      color: player.loopMode !=
                                                              LoopMode.off
                                                          ? scheme.primary
                                                          : (isDark
                                                              ? Colors.white54
                                                              : Colors.black54),
                                                      onPressed:
                                                          player.toggleLoop,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                        if (DeviceSpec.isTv) ...[
                                          const SizedBox(height: 16),
                                          _buildTvMainControlsRow(
                                            context,
                                            track: track,
                                            isDark: isDark,
                                            accent: scheme.primary,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const Spacer(flex: 2),
                                  ],
                                ),
                              ),
                            ),

                            // Draggable Divider
                            MouseRegion(
                              cursor: SystemMouseCursors.resizeLeftRight,
                              child: GestureDetector(
                                onHorizontalDragUpdate: (details) {
                                  final newWidth =
                                      (constraints.maxWidth * proportion) +
                                          details.delta.dx;
                                  final newProportion =
                                      (newWidth / constraints.maxWidth)
                                          .clamp(0.3, 0.7);
                                  setState(() {
                                    _dragProportion = newProportion;
                                  });
                                },
                                onHorizontalDragEnd: (details) {
                                  if (_dragProportion != null) {
                                    context
                                        .read<SettingsService>()
                                        .setFullscreenLeftPaneProportion(
                                            _dragProportion!);
                                    setState(() {
                                      _dragProportion = null;
                                    });
                                  }
                                },
                                child: Container(
                                  width: 4,
                                  color: Colors.transparent,
                                ),
                              ),
                            ),

                            // Right Side (Queue / Lyrics Switcher)
                            Expanded(
                              child: Container(
                                color: (isDark ? Colors.black : Colors.white)
                                    .withValues(alpha: 0.2),
                                child: Column(
                                  children: [
                                    // Tab Switcher (hidden on TV - moved onto the main screen)
                                    if (!DeviceSpec.isTv)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            24, 48, 24, 24),
                                        child: Row(
                                          children: [
                                            _buildTabItem(
                                                AppStrings.of(context).queue,
                                                0,
                                                isDark),
                                            const SizedBox(width: 32),
                                            _buildTabItem(
                                                AppStrings.of(context).lyrics,
                                                1,
                                                isDark),
                                            const Spacer(),
                                            if (_selectedIndex == 0)
                                              TextButton(
                                                onPressed: () => context
                                                    .read<AudioPlayerService>()
                                                    .clearQueueKeepCurrent(),
                                                child: Text(
                                                    AppStrings.of(context)
                                                        .clearQueue),
                                              ),
                                          ],
                                        ),
                                      )
                                    else if (_selectedIndex == 0)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            24, 24, 24, 8),
                                        child: Row(
                                          children: [
                                            Text(
                                              AppStrings.of(context).queue,
                                              style: TextStyle(
                                                color: isDark
                                                    ? Colors.white
                                                    : Colors.black,
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const Spacer(),
                                            TvFocusable(
                                              showBorder: false,
                                              radius: 10,
                                              onActivate: () => context
                                                  .read<AudioPlayerService>()
                                                  .clearQueueKeepCurrent(),
                                              child: TextButton(
                                                onPressed: () => context
                                                    .read<AudioPlayerService>()
                                                    .clearQueueKeepCurrent(),
                                                child: Text(
                                                    AppStrings.of(context)
                                                        .clearQueue),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      const SizedBox(height: 16),
                                    // Tab Content
                                    Expanded(
                                      child: _selectedIndex == 0
                                          ? const QueueList(
                                              large: true,
                                              padding: EdgeInsets.symmetric(
                                                  horizontal: 24, vertical: 12),
                                              header: Padding(
                                                padding:
                                                    EdgeInsets.only(bottom: 8),
                                                child: QueueControls(),
                                              ),
                                            )
                                          : Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      20, 0, 24, 24),
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: (isDark
                                                          ? Colors.white
                                                          : Colors.black)
                                                      .withValues(alpha: 0.04),
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  border: Border.all(
                                                    color: (isDark
                                                            ? Colors.white
                                                            : Colors.black)
                                                        .withValues(
                                                            alpha: 0.06),
                                                  ),
                                                ),
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  child: LyricsList(
                                                    isDark: isDark,
                                                    showHeader: false,
                                                  ),
                                                ),
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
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

  Widget _buildTvMainControlsRow(
    BuildContext context, {
    required Track track,
    required bool isDark,
    required Color accent,
  }) {
    final s = AppStrings.of(context);
    final fg = isDark ? Colors.white : Colors.black;
    final muted = fg.withValues(alpha: 0.65);

    Widget modeChip(String label, IconData icon, int index) {
      final active = _selectedIndex == index;
      return TvFocusable(
        showBorder: false,
        radius: 12,
        onActivate: () => setState(() => _selectedIndex = index),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _selectedIndex = index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: active
                  ? accent.withValues(alpha: 0.22)
                  : fg.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active
                    ? accent.withValues(alpha: 0.65)
                    : fg.withValues(alpha: 0.14),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: active ? accent : muted),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? accent : fg,
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Consumer<LocalLibraryService>(
          builder: (context, lib, _) {
            final isFav = lib.isFavourite(track.id);
            return TvFocusable(
              showBorder: false,
              onActivate: () => lib.toggleFavourite(
                track,
                addonService: context.read<AddonService>(),
              ),
              child: IconButton(
                tooltip: isFav ? 'Remove Favourite' : 'Favourite',
                icon: Icon(
                  isFav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isFav ? accent : muted,
                ),
                onPressed: () => lib.toggleFavourite(
                  track,
                  addonService: context.read<AddonService>(),
                ),
              ),
            );
          },
        ),
        modeChip(s.lyrics, Icons.lyrics_outlined, 1),
        modeChip(s.queue, Icons.queue_music_rounded, 0),
      ],
    );
  }

  Widget _buildTabItem(String title, int index, bool isDark) {
    final isSelected = _selectedIndex == index;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedIndex = index;
        });
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: isSelected
                  ? (isDark ? Colors.white : Colors.black)
                  : (isDark ? Colors.white54 : Colors.black54),
              fontSize: 24,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 4,
            width: 40,
            decoration: BoxDecoration(
              color: isSelected ? AppTheme.primaryGreen : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
          )
        ],
      ),
    );
  }
}

class _FullscreenBadge extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color fg;
  final Color bg;

  const _FullscreenBadge({
    this.icon,
    required this.label,
    required this.fg,
    required this.bg,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _FullscreenQualityBadge extends StatelessWidget {
  final String label;
  final String? detail;
  final StreamQualityTier tier;
  final bool isDark;

  const _FullscreenQualityBadge({
    required this.label,
    this.detail,
    required this.tier,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    IconData? icon;

    switch (tier) {
      case StreamQualityTier.atmos:
        bg = Colors.transparent;
        fg = isDark ? const Color(0xFFB39DDB) : const Color(0xFF5E35B1);
        icon = Icons.spatial_audio_rounded;
      case StreamQualityTier.hiRes:
        bg = Colors.transparent;
        fg = isDark ? const Color(0xFFFFCA28) : const Color(0xFFD97706);
        icon = Icons.high_quality_rounded;
      case StreamQualityTier.lossless:
        bg = Colors.transparent;
        fg = isDark ? AppTheme.primaryGreen : const Color(0xFF1B5E20);
        icon = Icons.graphic_eq_rounded;
      case StreamQualityTier.standard:
        bg = Colors.transparent;
        fg = isDark ? Colors.white60 : Colors.black54;
        icon = null;
    }

    final badge = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showAudioStatsDialog(context),
      child: _FullscreenBadge(
        icon: icon,
        label: label.toUpperCase(),
        fg: fg,
        bg: bg,
      ),
    );
    return detail != null && detail!.isNotEmpty
        ? Tooltip(message: '$detail (tap for file stats)', child: badge)
        : Tooltip(message: 'Tap for file stats', child: badge);
  }
}
