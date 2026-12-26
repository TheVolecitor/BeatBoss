import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../shared/universal_image.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/fluid_motion.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/desktop_tray_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/models/models.dart';
import '../../core/models/addon_models.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/youtube_music_addon_handler.dart';
import '../../core/services/ytmusic_innertube.dart';
import '../lyrics/lyrics_screen.dart';
import '../queue/queue_screen.dart';
import '../queue/queue_widgets.dart';
import 'widgets/sleep_timer_sheet.dart';
import '../shared/artist_navigation.dart';
import '../shared/marquee_text.dart';
import '../shared/track_menu.dart';
import 'animated_artwork.dart';
import 'artwork_theme.dart';
import 'audio_stats_dialog.dart';
import 'desktop_fullscreen_player.dart';
import 'player_seekbar.dart';
import 'now_playing_actions.dart';
import 'styles/aurora_players.dart';
import 'styles/liquid_players.dart';
import 'styles/monolith_players.dart';
import 'styles/mornye_players.dart';
import 'visualizer_screen.dart';
import '../settings/settings_screen.dart' show HrirSettingsPage;
import 'widgets/artwork_swipe_deck.dart';

/// Player Bar - bottom player controls matching original exactly
class PlayerBar extends StatefulWidget {
  /// Set when the bar is the bottom-most widget on screen (no bottom nav
  /// below it), so it stays clear of the system navigation bar.
  final bool avoidBottomInset;

  const PlayerBar({super.key, this.avoidBottomInset = false});

  @override
  State<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<PlayerBar> {
  OverlayEntry? _lyricsOverlay;

  void _toggleLyrics(BuildContext context, bool isDark) {
    if (_lyricsOverlay != null) {
      _removeLyricsOverlay();
    } else {
      _showLyricsOverlay(context, isDark);
    }
  }

  void _removeLyricsOverlay() {
    if (_lyricsOverlay == null) return;
    _lyricsOverlay?.remove();
    _lyricsOverlay = null;
    if (mounted) setState(() {});
  }

  void _showLyricsOverlay(BuildContext context, bool isDark) {
    final overlay = Overlay.of(context);

    _lyricsOverlay = OverlayEntry(
      builder: (context) {
        final screenWidth = MediaQuery.of(context).size.width;
        final sidebarWidth = (screenWidth * 0.34).clamp(340.0, 440.0);
        final uiStyle =
            context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);

        return Positioned(
          top: 0,
          right: 0,
          bottom: 72, // Sit flush above the 72px desktop player bar
          width: sidebarWidth,
          child: TweenAnimationBuilder<Offset>(
            tween: Tween(begin: const Offset(1.0, 0.0), end: Offset.zero),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) => FractionalTranslation(
              translation: offset,
              child: child,
            ),
            child: Focus(
              autofocus: true,
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _removeLyricsOverlay();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Material(
                elevation: 16,
                color: uiStyle == AppUiStyle.monolith
                    ? MonolithTheme.scaffoldBackground(isDark)
                    : (isDark ? AppTheme.darkCard : AppTheme.lightCard)
                        .withValues(alpha: 0.97),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: uiStyle == AppUiStyle.monolith
                            ? MonolithTheme.border(isDark)
                            : (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: LyricsList(
                      isDark: isDark,
                      showHeader: false,
                      onClose: _removeLyricsOverlay,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_lyricsOverlay!);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _removeLyricsOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final track =
        context.select<AudioPlayerService, Track?>((p) => p.currentTrack);
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);
    final mediaSize = MediaQuery.sizeOf(context);
    final screenWidth = mediaSize.width;
    final platform = Theme.of(context).platform;
    final isPhone = (platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS) &&
        mediaSize.shortestSide < 600;
    final isMobile = isPhone || screenWidth < 768;

    if (track == null) {
      return const SizedBox.shrink();
    }

    final bottomInset =
        widget.avoidBottomInset ? MediaQuery.of(context).viewPadding.bottom : 0.0;
    final uiStyle = context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final barHeight = (isMobile ? 60.0 : 72.0) + bottomInset;

    if (uiStyle == AppUiStyle.aurora) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 8 : 12,
          0,
          isMobile ? 8 : 12,
          (widget.avoidBottomInset ? 6 : 4) + bottomInset,
        ),
        child: SizedBox(
          height: isMobile ? 60 : 74,
          child: isMobile
              ? AuroraMobileMiniBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                )
              : AuroraDesktopBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                  isLyricsOpen: _lyricsOverlay != null,
                  onLyricsTap: () => _toggleLyrics(context, isDark),
                  onCloseLyrics: _removeLyricsOverlay,
                ),
        ),
      );
    }

    if (uiStyle == AppUiStyle.mornye) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 8 : 12,
          0,
          isMobile ? 8 : 12,
          (widget.avoidBottomInset ? 6 : 4) + bottomInset,
        ),
        child: SizedBox(
          height: isMobile ? 60 : 74,
          child: isMobile
              ? MornyeMobileMiniBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                )
              : MornyeDesktopBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                  isLyricsOpen: _lyricsOverlay != null,
                  onLyricsTap: () => _toggleLyrics(context, isDark),
                  onCloseLyrics: _removeLyricsOverlay,
                ),
        ),
      );
    }

    if (uiStyle == AppUiStyle.monolith) {
      return Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SizedBox(
          height: isMobile ? 62 : 74,
          child: isMobile
              ? MonolithMobileMiniBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                )
              : MonolithDesktopBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                  isLyricsOpen: _lyricsOverlay != null,
                  onLyricsTap: () => _toggleLyrics(context, isDark),
                  onCloseLyrics: _removeLyricsOverlay,
                ),
        ),
      );
    }

    if (uiStyle == AppUiStyle.liquid) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 10 : 14,
          0,
          isMobile ? 10 : 14,
          (widget.avoidBottomInset ? 6 : 6) + bottomInset,
        ),
        child: SizedBox(
          height: isMobile ? 62 : 74,
          child: isMobile
              ? LiquidMobileMiniBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                )
              : LiquidDesktopBar(
                  track: track,
                  player: player,
                  isDark: isDark,
                  isLyricsOpen: _lyricsOverlay != null,
                  onLyricsTap: () => _toggleLyrics(context, isDark),
                  onCloseLyrics: _removeLyricsOverlay,
                ),
        ),
      );
    }

    return Container(
      height: barHeight,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: (isDark ? AppTheme.darkCard : AppTheme.lightCard)
            .withValues(alpha: 0.95),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: isMobile
          ? _MobilePlayerBar(track: track, player: player, isDark: isDark)
          : _DesktopPlayerBar(
              track: track,
              player: player,
              isDark: isDark,
              isLyricsOpen: _lyricsOverlay != null,
              onLyricsTap: () => _toggleLyrics(context, isDark),
              onCloseLyrics: _removeLyricsOverlay,
            ),
    );
  }
}

class _DesktopPlayerBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool isLyricsOpen;
  final VoidCallback onLyricsTap;
  final VoidCallback onCloseLyrics;

  const _DesktopPlayerBar({
    required this.track,
    required this.player,
    required this.isDark,
    required this.isLyricsOpen,
    required this.onLyricsTap,
    required this.onCloseLyrics,
  });

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    context.select<
        AudioPlayerService,
        ({
          bool isPlaying,
          bool isBuffering,
          bool shuffleEnabled,
          LoopMode loopMode,
          bool isPodcastPlaying,
          String? qualityLabel,
          String? qualityDetail,
          StreamQualityTier? qualityTier,
          String? providerAddonName,
        })>(
      (p) => (
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffleEnabled: p.shuffleEnabled,
        loopMode: p.loopMode,
        isPodcastPlaying: p.isPodcastPlaying,
        qualityLabel: p.qualityLabel,
        qualityDetail: p.qualityDetail,
        qualityTier: p.qualityTier,
        providerAddonName: p.providerAddonName,
      ),
    );
    final textColor = isDark ? Colors.white : Colors.black;
    final secondaryColor = isDark ? Colors.white30 : Colors.black38;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15),
      child: Row(
        children: [
          // Left: Track Info (Fixed Width)
          SizedBox(
            width: 260,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () {
                    onCloseLyrics();
                    Navigator.of(context, rootNavigator: true).push(
                      FluidMotion.fullscreenRoute(
                        const DesktopFullscreenPlayer(),
                      ),
                    );
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Hero(
                      tag: 'player_bar_art_${track.id}',
                      child: _TrackArt(
                          imageUrl: track.displayImage,
                          isDownloaded: false,
                          size: 46),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        onCloseLyrics();
                        Navigator.of(context, rootNavigator: true).push(
                          FluidMotion.fullscreenRoute(
                            const DesktopFullscreenPlayer(),
                          ),
                        );
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Hero(
                            tag: 'player_bar_title_${track.id}',
                            child: Material(
                              type: MaterialType.transparency,
                              child: MarqueeText(
                                track.title,
                                style: TextStyle(
                                    color: textColor, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          Hero(
                            tag: 'player_bar_artist_${track.id}',
                            child: Material(
                              type: MaterialType.transparency,
                              child: MarqueeText(
                                track.artist,
                                style: TextStyle(
                                  color: secondaryColor,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                          if (track.isHiRes)
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryGreen,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                track.audioQuality!.displayText,
                                style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Consumer<LocalLibraryService>(
                  builder: (context, localLibrary, child) {
                    final isFav = localLibrary.isFavourite(track.id);
                    return IconButton(
                      icon:
                          Icon(isFav ? Icons.favorite : Icons.favorite_border),
                      color: isFav ? AppTheme.primaryGreen : secondaryColor,
                      iconSize: 22,
                      onPressed: () {
                        localLibrary.toggleFavourite(track,
                            addonService: context.read<AddonService>());
                      },
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      constraints: const BoxConstraints(),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.playlist_add_rounded),
                  color: secondaryColor,
                  iconSize: 22,
                  tooltip: AppStrings.of(context).addToLibrary,
                  onPressed: () => showAddTracksToLibrarySheet(context, [track]),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),

          // Center: Controls (Expanded to fill middle)
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Control buttons
                Padding(
                  padding: const EdgeInsets.only(
                      top: 6, bottom: 2), // Adjusted for vertical center
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.shuffle),
                        iconSize: 20,
                        color: player.shuffleEnabled
                            ? AppTheme.primaryGreen
                            : secondaryColor,
                        onPressed: player.toggleShuffle,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: 15),
                      IconButton(
                        icon: Icon(
                          player.isPodcastPlaying
                              ? _podcastBackIcon(settings.podcastBackwardSeconds)
                              : Icons.skip_previous,
                        ),
                        tooltip: player.isPodcastPlaying
                            ? 'Back ${settings.podcastBackwardSeconds}s'
                            : 'Previous',
                        iconSize: 28,
                        color: textColor,
                        onPressed: player.isPodcastPlaying
                            ? () => player.skipBackward(
                                Duration(seconds: settings.podcastBackwardSeconds))
                            : player.previousTrack,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: 15),
                      Semantics(
                        button: true,
                        label: player.isPlaying ? 'Pause' : 'Play',
                        child: FluidPressScale(
                        pressScale: 0.90,
                        child: InkWell(
                          onTap: player.togglePlayPause,
                          borderRadius: BorderRadius.circular(
                              settings.uiStyle == AppUiStyle.aurora ? 11 : 30),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: FluidMotion.springSnappy,
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: settings.uiStyle == AppUiStyle.mornye
                                  ? (isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.08))
                                  : AppTheme.primaryGreen,
                              shape: settings.uiStyle == AppUiStyle.aurora
                                  ? BoxShape.rectangle
                                  : BoxShape.circle,
                              borderRadius:
                                  settings.uiStyle == AppUiStyle.aurora
                                      ? BorderRadius.circular(11)
                                      : null,
                            ),
                            child: FluidIconSwitcher(
                              child: player.isBuffering
                                  ? Center(
                                      key: const ValueKey('buf'),
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: settings.uiStyle ==
                                                  AppUiStyle.mornye
                                              ? textColor
                                              : Colors.black,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      player.isPlaying
                                          ? Icons.pause
                                          : Icons.play_arrow,
                                      key: ValueKey<bool>(player.isPlaying),
                                      color: settings.uiStyle ==
                                              AppUiStyle.mornye
                                          ? textColor
                                          : Colors.black,
                                      size: 20,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      ),
                      const SizedBox(width: 15),
                      IconButton(
                        icon: Icon(
                          player.isPodcastPlaying
                              ? _podcastForwardIcon(settings.podcastForwardSeconds)
                              : Icons.skip_next,
                        ),
                        tooltip: player.isPodcastPlaying
                            ? 'Forward ${settings.podcastForwardSeconds}s'
                            : 'Next',
                        iconSize: 28,
                        color: textColor,
                        onPressed: player.isPodcastPlaying
                            ? () => player.skipForward(
                                Duration(seconds: settings.podcastForwardSeconds))
                            : player.nextTrack,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: 15),
                      IconButton(
                        icon: Icon(
                          player.loopMode == LoopMode.one
                              ? Icons.repeat_one
                              : Icons.repeat,
                        ),
                        iconSize: 20,
                        color: player.loopMode != LoopMode.off
                            ? AppTheme.primaryGreen
                            : secondaryColor,
                        onPressed: player.toggleLoop,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                ),
                // Seek slider (isolated in RepaintBoundary + ValueListenableBuilder)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<Duration>(
                    valueListenable: player.positionNotifier,
                    builder: (context, pos, _) => Row(
                      children: [
                        Text(
                          _formatDuration(pos),
                          style: TextStyle(color: secondaryColor, fontSize: 11),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14.0),
                                    child: LinearProgressIndicator(
                                      value: player.bufferedSliderValue / 1000,
                                      backgroundColor:
                                          (isDark ? Colors.white : Colors.black)
                                              .withOpacity(0.1),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        (isDark ? Colors.white : Colors.black)
                                            .withOpacity(0.3),
                                      ),
                                      minHeight: 4,
                                    ),
                                  ),
                                ),
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: AppTheme.primaryGreen,
                                  inactiveTrackColor: Colors.transparent,
                                  trackHeight: 2,
                                  thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 6),
                                  overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 14),
                                ),
                                child: Slider(
                                  value: player.sliderValue.toDouble(),
                                  min: 0,
                                  max: 1000,
                                  onChanged: (value) =>
                                      player.seekToSlider(value.toInt()),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _formatDuration(player.duration),
                          style: TextStyle(color: secondaryColor, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              ],
            ),
          ),

          // Right: Controls (Fixed Width to match Left)
          SizedBox(
            width: 280,
            child: Padding(
              padding:
                  const EdgeInsets.only(right: 20.0), // Shift closer inwards
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (player.currentTrack != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _QualityBadge(
                        label: player.qualityLabel ?? 'Audio',
                        detail: player.qualityDetail,
                        tier: player.qualityTier ?? StreamQualityTier.standard,
                        isDark: isDark,
                      ),
                    ),
                  IconButton(
                    icon: const Icon(Icons.lyrics_outlined),
                    color: isLyricsOpen ? AppTheme.primaryGreen : secondaryColor,
                    onPressed: onLyricsTap,
                    iconSize: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    constraints: const BoxConstraints(),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    icon: const Icon(Icons.queue_music),
                    color: secondaryColor,
                    onPressed: () {
                      onCloseLyrics();
                      _showQueue(context);
                    },
                    iconSize: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    constraints: const BoxConstraints(),
                    visualDensity: VisualDensity.compact,
                  ),
                  _VolumeButton(
                    player: player,
                    secondaryColor: secondaryColor,
                    onBeforeOpen: onCloseLyrics,
                  ),
                  if (context.read<DesktopTrayService>().isSupported)
                    IconButton(
                      tooltip: 'Miniplayer',
                      icon: const Icon(Icons.picture_in_picture_alt_rounded),
                      color: secondaryColor,
                      onPressed: () {
                        onCloseLyrics();
                        context.read<DesktopTrayService>().enterMiniPlayer();
                      },
                      iconSize: 19,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      constraints: const BoxConstraints(),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showQueue(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QueueScreen(),
    );
  }
}

class _VolumeButton extends StatefulWidget {
  final AudioPlayerService player;
  final Color secondaryColor;
  final VoidCallback? onBeforeOpen;

  const _VolumeButton({
    required this.player,
    required this.secondaryColor,
    this.onBeforeOpen,
  });

  @override
  State<_VolumeButton> createState() => _VolumeButtonState();
}

class _VolumeButtonState extends State<_VolumeButton> {
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  void _toggleVolumeSlider() {
    if (_overlayEntry != null) {
      _removeOverlay();
    } else {
      widget.onBeforeOpen?.call();
      _showOverlay();
    }
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _showOverlay() {
    final overlay = Overlay.of(context);

    _overlayEntry = OverlayEntry(
      builder: (context) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _removeOverlay,
              onSecondaryTap: _removeOverlay,
            ),
          ),
          Positioned(
            width: 160,
            height: 50,
            child: CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              offset: const Offset(-60, -60), // Position above and slightly left
              child: Focus(
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape) {
                    _removeOverlay();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(10),
                  color: Theme.of(context).cardColor,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 8),
                      const Icon(Icons.volume_down, size: 20),
                      Expanded(
                        child: StatefulBuilder(builder: (context, setState) {
                          return SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6),
                              trackHeight: 2,
                            ),
                            child: Slider(
                              value: widget.player.volume,
                              onChanged: (value) {
                                widget.player.setVolume(value);
                                setState(() {});
                              },
                            ),
                          );
                        }),
                      ),
                      const Icon(Icons.volume_up, size: 20),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    overlay.insert(_overlayEntry!);
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: IconButton(
        icon:
            Icon(widget.player.volume > 0 ? Icons.volume_up : Icons.volume_off),
        iconSize: 20,
        color: widget.secondaryColor,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        constraints: const BoxConstraints(),
        visualDensity: VisualDensity.compact,
        onPressed: _toggleVolumeSlider,
      ),
    );
  }

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }
}

class _MobilePlayerBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;

  const _MobilePlayerBar({
    required this.track,
    required this.player,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    context.select<AudioPlayerService, ({bool isPlaying, bool isBuffering})>(
      (p) => (isPlaying: p.isPlaying, isBuffering: p.isBuffering),
    );
    final textColor = isDark ? Colors.white : Colors.black;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Progress bar at top of mini player
        ValueListenableBuilder<Duration>(
          valueListenable: player.positionNotifier,
          builder: (_, __, ___) => LinearProgressIndicator(
            value: player.sliderValue / 1000,
            backgroundColor: Colors.transparent,
            valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primaryGreen),
            minHeight: 2,
          ),
        ),
        GestureDetector(
          onTap: () => _showExpandedPlayer(context),
          onVerticalDragEnd: (details) {
            if (details.primaryVelocity! < -300) {
              // Swipe UP
              _showExpandedPlayer(context);
            } else if (details.primaryVelocity! > 300) {
              // Swipe DOWN
              player.clearQueue();
            }
          },
          child: Container(
            color: Colors.transparent, // Ensure hit test works
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              children: [
                _TrackArt(
                    imageUrl: track.displayImage,
                    size: 44,
                    isDownloaded: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      MarqueeText(track.title,
                          style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                      MarqueeText(track.artist,
                          style: TextStyle(
                              color: isDark ? Colors.white54 : Colors.black45,
                              fontSize: 11)),
                    ],
                  ),
                ),
                Consumer<LocalLibraryService>(
                  builder: (context, localLibrary, child) {
                    final isFav = localLibrary.isFavourite(track.id);
                    return IconButton(
                      icon:
                          Icon(isFav ? Icons.favorite : Icons.favorite_border),
                      color: isFav
                          ? AppTheme.primaryGreen
                          : (isDark ? Colors.white54 : Colors.black45),
                      iconSize: 20,
                      onPressed: () {
                        localLibrary.toggleFavourite(track,
                            addonService: context.read<AddonService>());
                      },
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      constraints: const BoxConstraints(),
                    );
                  },
                ),
                Builder(
                  builder: (context) {
                    final uiStyle = context.select<SettingsService, AppUiStyle>(
                        (s) => s.uiStyle);
                    final isMornye = uiStyle == AppUiStyle.mornye;
                    final isAurora = uiStyle == AppUiStyle.aurora;
                    final iconFg = isMornye ? textColor : Colors.black;
                    return InkWell(
                      onTap: player.togglePlayPause,
                      borderRadius: BorderRadius.circular(isAurora ? 12 : 20),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: isMornye
                              ? (isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.black.withValues(alpha: 0.08))
                              : AppTheme.primaryGreen,
                          shape:
                              isAurora ? BoxShape.rectangle : BoxShape.circle,
                          borderRadius:
                              isAurora ? BorderRadius.circular(12) : null,
                        ),
                        child: player.isBuffering
                            ? Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: iconFg,
                                  ),
                                ),
                              )
                            : Icon(
                                player.isPlaying
                                    ? Icons.pause
                                    : Icons.play_arrow,
                                color: iconFg,
                                size: 22,
                              ),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: Icon(
                    player.isPodcastPlaying
                        ? _podcastForwardIcon(
                            context.read<SettingsService>().podcastForwardSeconds)
                        : Icons.skip_next,
                  ),
                  tooltip: player.isPodcastPlaying
                      ? 'Forward ${context.read<SettingsService>().podcastForwardSeconds}s'
                      : 'Next',
                  color: textColor,
                  onPressed: player.isPodcastPlaying
                      ? () => player.skipForward(Duration(
                          seconds: context
                              .read<SettingsService>()
                              .podcastForwardSeconds))
                      : player.nextTrack,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showExpandedPlayer(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useRootNavigator: true, // Ensure it covers app bar
      constraints: const BoxConstraints(maxWidth: double.infinity),
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => PlayerSwipeDismissWrapper(
        onDismiss: () => Navigator.of(sheetCtx).pop(),
        child: const _ExpandedMobilePlayer(),
      ),
    );
  }
}

class _ExpandedMobilePlayer extends StatelessWidget {
  const _ExpandedMobilePlayer();

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  void _openArtist(BuildContext context, Track track) {
    final artistId = track.artistId;
    final addonId = track.addonId;
    if (artistId != null && addonId != null) {
      openArtistPage(context,
          id: artistId, addonId: addonId, name: track.artist);
    } else {
      openArtistByName(context, track.artist);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final playerSnap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffleEnabled,
          LoopMode loopMode,
          bool isPodcastPlaying,
          String? qualityLabel,
          String? qualityDetail,
          StreamQualityTier? qualityTier,
          String? providerAddonName,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffleEnabled: p.shuffleEnabled,
        loopMode: p.loopMode,
        isPodcastPlaying: p.isPodcastPlaying,
        qualityLabel: p.qualityLabel,
        qualityDetail: p.qualityDetail,
        qualityTier: p.qualityTier,
        providerAddonName: p.providerAddonName,
      ),
    );
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final track = playerSnap.track;

    if (track == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }

    final textColor = isDark ? Colors.white : Colors.black;
    final secondaryColor = isDark ? Colors.white54 : Colors.black54;

    return DraggableScrollableSheet(
      initialChildSize: 1.0,
      minChildSize: 0.0,
      maxChildSize: 1.0,
      snap: true,
      builder: (context, scrollController) {
        final mediaSize = MediaQuery.sizeOf(context);
        final screenWidth = mediaSize.width;
        final screenHeight = mediaSize.height;
        final viewPadding = MediaQuery.of(context).viewPadding;
        final availableHeight =
            screenHeight - viewPadding.top - viewPadding.bottom;
        final isLandscapeMobile =
            screenWidth > screenHeight && mediaSize.shortestSide < 700;
        final isSmallScreen = availableHeight < 680;

        // Keep cover art as big as possible while guaranteeing all controls
        // (including the bottom Favourite row) stay inside the viewport bounds.
        final maxArtFromWidth = (screenWidth - 28).clamp(200.0, 420.0);
        final maxArtFromHeight = (availableHeight - 325.0).clamp(200.0, 420.0);
        final artSize = isLandscapeMobile
            ? (availableHeight - 28).clamp(160.0, 320.0)
            : math.min(maxArtFromWidth, maxArtFromHeight);
        final titleFontSize = isLandscapeMobile
            ? 19.0
            : (isSmallScreen ? 20.0 : 24.0);
        final artistFontSize = isLandscapeMobile
            ? 14.0
            : (isSmallScreen ? 14.0 : 17.0);
        final sectionSpacing = isLandscapeMobile
            ? 6.0
            : (isSmallScreen ? 8.0 : 14.0);

        return AnimatedArtworkScope(
          track: track,
          enabled: settings.animatedCoverArt,
          isPlaying: player.isPlaying,
          builder: (context, animController) => ArtworkTheme(
            imageUrl: track.displayImage,
            enabled: settings.useDynamicPlayerColors,
            builder: (context, scheme) => ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: isDark
                          ? AppTheme.darkBackground
                          : AppTheme.lightBackground,
                    ),
                  ),
                  if (settings.playerShowBgArt &&
                      (track.displayImage.isNotEmpty || animController != null))
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: settings.playerBgBlur,
                            sigmaY: settings.playerBgBlur,
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (track.displayImage.isNotEmpty)
                                AppArtworkImage(
                                  imageUrl: track.displayImage,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 96,
                                ),
                              if (animController != null)
                                AnimatedArtworkSurface(
                                  controller: animController,
                                  fit: BoxFit.cover,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Builder(
                    builder: (context) {
                      final artBox = ArtworkSwipeDeck(
                    trackKey: track.id,
                    onNext: player.nextTrack,
                    onPrevious: player.previousTrack,
                    child: SizedBox(
                    height: artSize,
                    child: Center(
                      child: Container(
                        width: artSize,
                        height: artSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                              settings.uiStyle == AppUiStyle.mornye
                                  ? 12.0
                                  : settings.playerArtRadius),
                          boxShadow: settings.uiStyle == AppUiStyle.aurora
                              ? [
                                  BoxShadow(
                                    color: scheme.primary
                                        .withValues(alpha: 0.36),
                                    blurRadius: 28,
                                    offset: const Offset(0, 12),
                                  ),
                                ]
                              : null,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _YtmFullResArt(
                              key: ValueKey(track.id),
                              track: track,
                              size: artSize,
                              borderRadius:
                                  settings.uiStyle == AppUiStyle.mornye
                                      ? 12.0
                                      : settings.playerArtRadius,
                            ),
                            AnimatedArtworkSurface(
                              controller: animController,
                              fit: BoxFit.cover,
                              borderRadius: BorderRadius.circular(
                                  settings.uiStyle == AppUiStyle.mornye
                                      ? 12.0
                                      : settings.playerArtRadius),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  );

                  final detailsColumn = Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      // Top row: visualiser button + drag handle + 3-dot menu
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                        children: [
                          if (!kIsWeb)
                            IconButton(
                              tooltip: 'Visualiser',
                              icon: Icon(
                                Icons.graphic_eq_rounded,
                                color: secondaryColor,
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const VisualizerScreen(),
                                ),
                              ),
                            )
                          else
                            const SizedBox(width: 48),
                          Expanded(
                            child: Center(
                              child: Container(
                                width: 40,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: isDark ? Colors.white24 : Colors.black12,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: Icon(
                              Icons.more_vert_rounded,
                              color: secondaryColor,
                            ),
                            onSelected: (value) {
                              if (value == 'add_library') {
                                showAddTracksToLibrarySheet(context, [track]);
                              } else if (value == 'share') {
                                shareCurrentTrack(context, track);
                              } else if (value == 'artist') {
                                _openArtist(context, track);
                              } else if (value == 'album') {
                                openAlbumForTrack(context, track);
                              } else if (value == 'download') {
                                downloadTrackWithFeedback(context, track);
                              } else if (value == 'radio') {
                                toggleRadio(context, player, track);
                              } else if (value == 'cast') {
                                openCastOutputSwitcher(context);
                              } else if (value == 'sleep_timer') {
                                showSleepTimerSheet(context);
                              } else if (value == 'binaural') {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const HrirSettingsPage()),
                                );
                              } else if (value.startsWith('seekbar:')) {
                                settings.setSeekbarStyle(
                                    value.substring('seekbar:'.length));
                              }
                            },
                            itemBuilder: (ctx) {
                              final s = AppStrings.of(ctx);
                              return [
                              PopupMenuItem(
                                value: 'add_library',
                                child: Row(
                                  children: [
                                    const Icon(Icons.playlist_add_rounded,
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
                                    Icon(Icons.share_rounded, size: 18),
                                    SizedBox(width: 10),
                                    Text('Share'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'artist',
                                child: Row(
                                  children: [
                                    const Icon(Icons.person_outline, size: 18),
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
                                    const Icon(Icons.album_outlined, size: 18),
                                    const SizedBox(width: 10),
                                    Text(s.goToAlbum),
                                  ],
                                ),
                              ),
                              if (canDownloadTrack(ctx, track))
                                PopupMenuItem(
                                  value: 'download',
                                  child: Row(
                                    children: [
                                      const Icon(Icons.download_rounded,
                                          size: 18),
                                      const SizedBox(width: 10),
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
                                      color: player.radioSeed != null
                                          ? scheme.primary
                                          : null,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(player.radioSeed != null
                                        ? s.stopRadio
                                        : s.startRadio),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'cast',
                                child: Row(
                                  children: [
                                    const Icon(Icons.cast_rounded, size: 18),
                                    const SizedBox(width: 10),
                                    Text(s.castOutput),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'sleep_timer',
                                child: Row(
                                  children: [
                                    const Icon(Icons.bedtime_outlined,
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
                                      Icon(Icons.surround_sound_outlined,
                                          size: 18),
                                      SizedBox(width: 10),
                                      Text('Immersive 3D Audio'),
                                    ],
                                  ),
                                ),
                              const PopupMenuDivider(),
                              PopupMenuItem(
                                enabled: false,
                                child: Text(s.seekbarStyle,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold)),
                              ),
                              for (final style in PlayerSeekBar.styles)
                                PopupMenuItem(
                                  value: 'seekbar:${style.id}',
                                  child: Row(
                                    children: [
                                      Icon(
                                        settings.seekbarStyle == style.id
                                            ? Icons.check_rounded
                                            : Icons.circle_outlined,
                                        size: 16,
                                        color: settings.seekbarStyle == style.id
                                            ? scheme.primary
                                            : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(style.label),
                                    ],
                                  ),
                                ),
                            ];
                            },
                          ),
                        ],
                      ),
                    ),

                      // Bigger Cover Art (portrait only; in landscape it sits on the left)
                      if (!isLandscapeMobile) ...[
                        artBox,
                        SizedBox(height: sectionSpacing),
                      ],

                      // Info + Addon/Quality Markers
                      Column(
                        crossAxisAlignment:
                            settings.uiStyle == AppUiStyle.mornye
                                ? CrossAxisAlignment.start
                                : CrossAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: MarqueeText(
                              track.title,
                              textAlign: settings.uiStyle == AppUiStyle.mornye
                                  ? TextAlign.left
                                  : TextAlign.center,
                              style: TextStyle(
                                  color: textColor,
                                  fontSize: titleFontSize,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(height: 6),
                          splitArtists(track.artist).length > 1
                              ? SizedBox(
                                  width: double.infinity,
                                  child: ClickableArtistText(
                                    track.artist,
                                    textAlign: settings.uiStyle ==
                                            AppUiStyle.mornye
                                        ? TextAlign.left
                                        : TextAlign.center,
                                    style: TextStyle(
                                      color: secondaryColor,
                                      fontSize: artistFontSize,
                                    ),
                                  ),
                                )
                              : GestureDetector(
                                  onTap: () => _openArtist(context, track),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: MarqueeText(
                                      track.artist,
                                      textAlign: settings.uiStyle ==
                                              AppUiStyle.mornye
                                          ? TextAlign.left
                                          : TextAlign.center,
                                      style: TextStyle(
                                        color: secondaryColor,
                                        fontSize: artistFontSize,
                                      ),
                                    ),
                                  ),
                                ),
                          if (settings.showQualityBadges) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                if (player.providerAddonName != null)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.extension_outlined,
                                          size: 13, color: secondaryColor),
                                      const SizedBox(width: 4),
                                      Text(
                                        player.providerAddonName!,
                                        style: TextStyle(
                                          color: secondaryColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                _QualityBadge(
                                  label: player.qualityLabel ?? 'Audio',
                                  detail: player.qualityDetail,
                                  tier: player.qualityTier ??
                                      StreamQualityTier.standard,
                                  isDark: isDark,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: sectionSpacing),

                      // Progress
                      ValueListenableBuilder<Duration>(
                        valueListenable: player.positionNotifier,
                        builder: (context, pos, _) => Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: PlayerSeekBar(
                                style: settings.seekbarStyle,
                                value: player.sliderValue,
                                bufferedValue: player.bufferedSliderValue,
                                seed: track.id,
                                isDark: isDark,
                                isPlaying: player.isPlaying,
                                accentColor: scheme.primary,
                                trackHeight: settings.seekbarHeight,
                                wavyAmplitude: settings.wavyAmplitude,
                                onChanged: player.seekToSlider,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_formatDuration(pos),
                                      style: TextStyle(
                                          color: secondaryColor, fontSize: 12)),
                                  Text(_formatDuration(player.duration),
                                      style: TextStyle(
                                          color: secondaryColor, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: isSmallScreen ? 10 : 16),

                      // Controls with Loop/Shuffle
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.shuffle),
                            iconSize: 28, // Added size
                            color: player.shuffleEnabled
                                ? scheme.primary
                                : secondaryColor,
                            onPressed: player.toggleShuffle,
                          ),
                          IconButton(
                            icon: Icon(
                              player.isPodcastPlaying
                                  ? _podcastBackIcon(
                                      settings.podcastBackwardSeconds)
                                  : Icons.skip_previous,
                              size: 42,
                            ),
                            tooltip: player.isPodcastPlaying
                                ? 'Back ${settings.podcastBackwardSeconds}s'
                                : 'Previous',
                            color: textColor,
                            onPressed: player.isPodcastPlaying
                                ? () => player.skipBackward(Duration(
                                    seconds: settings.podcastBackwardSeconds))
                                : player.previousTrack,
                          ),
                          if (settings.uiStyle == AppUiStyle.aurora)
                            InkWell(
                              onTap: player.togglePlayPause,
                              borderRadius: BorderRadius.circular(20),
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          scheme.primary.withValues(alpha: 0.35),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: player.isBuffering
                                    ? Center(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3,
                                            color: scheme.onPrimary,
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        player.isPlaying
                                            ? Icons.pause
                                            : Icons.play_arrow,
                                        color: scheme.onPrimary,
                                        size: 38,
                                      ),
                              ),
                            )
                          else if (settings.uiStyle == AppUiStyle.mornye)
                            InkWell(
                              onTap: player.togglePlayPause,
                              borderRadius: BorderRadius.circular(36),
                              child: Container(
                                width: 66,
                                height: 66,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.14)
                                      : Colors.black.withValues(alpha: 0.08),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.18)
                                        : Colors.black.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: player.isBuffering
                                    ? Center(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3,
                                            color: textColor,
                                          ),
                                        ),
                                      )
                                    : Icon(
                                        player.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: textColor,
                                        size: 40,
                                      ),
                              ),
                            )
                          else
                            FloatingActionButton(
                              heroTag: 'play_pause_fab', // Unique tag
                              backgroundColor: scheme.primary,
                              onPressed: player.togglePlayPause,
                              child: player.isBuffering
                                  ? Center(
                                      child: SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3,
                                          color: scheme.onPrimary,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      player.isPlaying
                                          ? Icons.pause
                                          : Icons.play_arrow,
                                      color: scheme.onPrimary,
                                      size: 42), // Increased
                            ),
                          IconButton(
                            icon: Icon(
                              player.isPodcastPlaying
                                  ? _podcastForwardIcon(
                                      settings.podcastForwardSeconds)
                                  : Icons.skip_next,
                              size: 42,
                            ),
                            tooltip: player.isPodcastPlaying
                                ? 'Forward ${settings.podcastForwardSeconds}s'
                                : 'Next',
                            color: textColor,
                            onPressed: player.isPodcastPlaying
                                ? () => player.skipForward(Duration(
                                    seconds: settings.podcastForwardSeconds))
                                : player.nextTrack,
                          ),
                          IconButton(
                            icon: Icon(player.loopMode == LoopMode.one
                                ? Icons.repeat_one
                                : Icons.repeat),
                            iconSize: 28, // Added size
                            color: player.loopMode != LoopMode.off
                                ? scheme.primary
                                : secondaryColor,
                            onPressed: player.toggleLoop,
                          ),
                        ],
                      ),

                      SizedBox(height: isSmallScreen ? 12 : 20),

                      // Bottom Actions (Lyrics, Favourite, Queue)
                      Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: IconButton(
                                icon: Icon(Icons.lyrics_outlined,
                                    color: secondaryColor),
                                tooltip: 'Lyrics',
                                onPressed: () {
                                  showModalBottomSheet(
                                      context: context,
                                      isScrollControlled: true,
                                      backgroundColor: Colors.transparent,
                                      builder: (_) => const LyricsScreen());
                                },
                              ),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Consumer<LocalLibraryService>(
                                builder: (context, localLibrary, child) {
                                  final isFav =
                                      localLibrary.isFavourite(track.id);
    return Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withOpacity(0.05)
                                          : Colors.black.withOpacity(0.05),
                                      shape: BoxShape.circle,
                                    ),
                                    child: IconButton(
                                      icon: Icon(isFav
                                          ? Icons.favorite
                                          : Icons.favorite_border),
                                      color: isFav
                                          ? scheme.primary
                                          : secondaryColor,
                                      iconSize: 32,
                                      onPressed: () {
                                        localLibrary.toggleFavourite(track,
                                            addonService:
                                                context.read<AddonService>());
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: IconButton(
                                icon: Icon(Icons.queue_music,
                                    color: secondaryColor),
                                tooltip: 'Queue',
                                onPressed: () {
                                  showModalBottomSheet(
                                      context: context,
                                      isScrollControlled: true,
                                      backgroundColor: Colors.transparent,
                                      builder: (_) => const QueueScreen());
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );

                  return ArtworkGradient(
                    scheme: scheme,
                    base: isDark
                        ? AppTheme.darkBackground
                        : AppTheme.lightBackground,
                    opacity: settings.playerShowBgArt
                        ? settings.playerGradientOpacity
                        : 1.0,
                    child: isLandscapeMobile
                        ? Padding(
                            padding: EdgeInsets.fromLTRB(
                              20 + viewPadding.left,
                              10 + viewPadding.top,
                              20 + viewPadding.right,
                              10 + viewPadding.bottom,
                            ),
                            child: Row(
                              children: [
                                Center(child: artBox),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: SingleChildScrollView(
                                    controller: scrollController,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: availableHeight - 20,
                                      ),
                                      child: detailsColumn,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            controller: scrollController,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: screenHeight,
                              ),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                    20,
                                    10 + viewPadding.top,
                                    20,
                                    12 + viewPadding.bottom),
                                child: detailsColumn,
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
        );
      },
    );
  }
}

class _YtmFullResArt extends StatefulWidget {
  final Track track;
  final double size;
  final double borderRadius;

  const _YtmFullResArt({
    super.key,
    required this.track,
    required this.size,
    required this.borderRadius,
  });

  @override
  State<_YtmFullResArt> createState() => _YtmFullResArtState();
}

class _YtmFullResArtState extends State<_YtmFullResArt> {
  String? _hdUrl;
  String? _lastLookupKey;

  void _syncFetch(String? providerAddonId, String? resolvedAddonTrackId) {
    final ytmVideoId = YouTubeMusicAddonHandler.resolveVideoId(
      widget.track,
      providerAddonId: providerAddonId,
      resolvedAddonTrackId: resolvedAddonTrackId,
    );
    final lookupKey = '${widget.track.id}|${ytmVideoId ?? ''}';
    if (_lastLookupKey == lookupKey) return;
    _lastLookupKey = lookupKey;
    _hdUrl = null;
    if (ytmVideoId == null) return;
    YtMusicInnerTube().getTrackArtwork(ytmVideoId).then((url) {
      if (!mounted || _lastLookupKey != lookupKey || url == null || url.isEmpty) {
        return;
      }
      setState(() => _hdUrl = url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final source = context.select<
        AudioPlayerService,
        ({String? providerAddonId, String? resolvedAddonTrackId})>(
      (p) => (
        providerAddonId: p.currentProviderAddonId,
        resolvedAddonTrackId: p.currentResolvedAddonTrackId,
      ),
    );
    _syncFetch(source.providerAddonId, source.resolvedAddonTrackId);
    return _TrackArt(
      imageUrl: _hdUrl ?? widget.track.displayImage,
      size: widget.size,
      borderRadius: widget.borderRadius,
      isDownloaded: false,
    );
  }
}

class _TrackArt extends StatelessWidget {
  final String imageUrl;
  final double size;
  final double borderRadius;
  final bool isDownloaded;

  const _TrackArt({
    required this.imageUrl,
    this.size = 55,
    this.borderRadius = 8,
    required this.isDownloaded,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            color: AppTheme.darkCard,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: imageUrl.isNotEmpty
                ? AppArtworkImage(
                    imageUrl: imageUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: (size *
                            MediaQuery.devicePixelRatioOf(context))
                        .round()
                        .clamp(32, 720),
                    placeholder: (_, __) => Container(color: AppTheme.darkCard),
                    errorWidget: (_, __, ___) =>
                        const Icon(Icons.music_note, color: Colors.white30),
                  )
                : const Icon(Icons.music_note, color: Colors.white30),
          ),
        ),
        if (isDownloaded)
          Positioned(
            right: 2,
            bottom: 2,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: AppTheme.primaryGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.check, size: 12, color: Colors.black),
            ),
          ),
      ],
    );
  }
}

class _QualityBadge extends StatelessWidget {
  final String label;
  final String? detail;
  final StreamQualityTier tier;
  final bool isDark;

  const _QualityBadge({
    required this.label,
    this.detail,
    required this.tier,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    Color fg;
    IconData? icon;

    switch (tier) {
      case StreamQualityTier.atmos:
        fg = isDark ? const Color(0xFFB39DDB) : const Color(0xFF5E35B1);
        icon = Icons.spatial_audio_rounded;
      case StreamQualityTier.hiRes:
        fg = isDark ? const Color(0xFFFFCA28) : const Color(0xFFD97706);
        icon = Icons.high_quality_rounded;
      case StreamQualityTier.lossless:
        fg = isDark ? AppTheme.primaryGreen : const Color(0xFF1B5E20);
        icon = Icons.graphic_eq_rounded;
      case StreamQualityTier.standard:
        fg = isDark ? Colors.white54 : Colors.black54;
        icon = null;
    }

    final marker = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
        ],
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: fg,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );

    final badge = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showAudioStatsDialog(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: marker,
      ),
    );

    return detail != null && detail!.isNotEmpty
        ? Tooltip(message: '$detail (tap for file stats)', child: badge)
        : Tooltip(message: 'Tap for file stats', child: badge);
  }
}

IconData _podcastBackIcon(int seconds) {
  if (seconds == 30) return Icons.replay_30;
  if (seconds == 5) return Icons.replay_5;
  return Icons.replay_10;
}

IconData _podcastForwardIcon(int seconds) {
  if (seconds == 10) return Icons.forward_10;
  if (seconds == 5) return Icons.forward_5;
  return Icons.forward_30;
}
