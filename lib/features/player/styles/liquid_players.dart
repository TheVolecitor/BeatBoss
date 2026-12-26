import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import '../../shared/universal_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/addon_models.dart';
import '../../../core/models/models.dart';
import '../../../core/services/addon_service.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/services/desktop_tray_service.dart';
import '../../../core/services/local_library_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/web_pip.dart';
import '../../../core/theme/liquid_theme.dart';
import '../../../core/utils/device_spec.dart';
import '../../../core/utils/platform_helper.dart';
import '../../lyrics/lyrics_screen.dart';
import '../../queue/queue_list.dart';
import '../../queue/queue_screen.dart';
import '../../queue/queue_widgets.dart';
import '../../shared/artist_navigation.dart';
import '../../shared/marquee_text.dart';
import '../../shared/track_menu.dart';
import '../../shared/tv_focus_style.dart';
import '../animated_artwork.dart';
import '../artwork_theme.dart';
import '../audio_stats_dialog.dart';
import '../desktop_fullscreen_player.dart';
import '../widgets/artwork_swipe_deck.dart';
import '../now_playing_actions.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../visualizer_screen.dart';
import '../../settings/settings_screen.dart' show HrirSettingsPage;

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String _fmtRemaining(Duration pos, Duration total) {
  final rem = total - pos;
  if (rem.isNegative) return '-0:00';
  return '-${_fmt(rem)}';
}

Widget _liquidArt(String url, double size, double radius, bool isDark) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: url.isNotEmpty
        ? Builder(
            builder: (ctx) => AppArtworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              memCacheWidth: size >= 150
                  ? null
                  : (size * MediaQuery.devicePixelRatioOf(ctx)).round(),
              errorWidget: (_, __, ___) => _liquidFallback(size, isDark),
            ),
          )
        : _liquidFallback(size, isDark),
  );
}

Widget _liquidFallback(double size, bool isDark) {
  return Container(
    width: size,
    height: size,
    color: isDark ? const Color(0xFF1F2433) : const Color(0xFFE4E8F0),
    child: Icon(
      CupertinoIcons.music_note_2,
      size: size * 0.44,
      color: isDark ? Colors.white38 : Colors.black38,
    ),
  );
}

Widget _liquidArtworkBackdrop({
  required String imageUrl,
  required Color glowColor,
  required bool isDark,
  required Widget child,
}) {
  final useBlur = kIsWeb || (!PlatformHelper.isWindows && !PlatformHelper.isLinux);
  return Stack(
    children: [
      Positioned.fill(
        child: ColoredBox(color: LiquidGlassTheme.scaffoldBackground(isDark)),
      ),
      if (useBlur && imageUrl.isNotEmpty)
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 56, sigmaY: 56),
            child: Opacity(
              opacity: isDark ? 0.50 : 0.30,
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                memCacheWidth: 160,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.2, -0.2),
              radius: 1.35,
              colors: [
                glowColor.withValues(alpha: isDark ? 0.22 : 0.14),
                (isDark ? Colors.black : Colors.white).withValues(alpha: 0.45),
              ],
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

// ============================================================================
// MOBILE FLOATING GLASS MINI BAR
// ============================================================================

class LiquidMobileMiniBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool compact;

  const LiquidMobileMiniBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final accent = Theme.of(context).colorScheme.primary;
    final snap = context
        .select<AudioPlayerService, ({bool isPlaying, bool isBuffering})>(
      (p) => (isPlaying: p.isPlaying, isBuffering: p.isBuffering),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showLiquidExpandedPlayer(context),
      child: GlassContainer(
        shape: const LiquidRoundedSuperellipse(borderRadius: 29),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  _liquidArt(track.displayImage, 40, 20, isDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MarqueeText(
                          track.title,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: player.togglePlayPause,
                    icon: snap.isBuffering
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: fg),
                          )
                        : Icon(
                            snap.isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            color: fg,
                            size: 22,
                          ),
                  ),
                  if (!compact)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: player.nextTrack,
                      icon: Icon(CupertinoIcons.forward_fill,
                          color: fg, size: 19),
                    ),
                ],
              ),
            ),
            ValueListenableBuilder<Duration>(
              valueListenable: player.positionNotifier,
              builder: (_, pos, __) {
                final totalMs = player.duration.inMilliseconds;
                final frac = totalMs > 0
                    ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                    : 0.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: frac,
                      minHeight: 2.5,
                      backgroundColor: fg.withValues(alpha: 0.14),
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// DESKTOP FLOATING GLASS PLAYER BAR
// ============================================================================

class LiquidDesktopBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool isLyricsOpen;
  final VoidCallback onLyricsTap;
  final VoidCallback onCloseLyrics;

  const LiquidDesktopBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
    required this.isLyricsOpen,
    required this.onLyricsTap,
    required this.onCloseLyrics,
  });

  void _openFullscreen(BuildContext context) {
    onCloseLyrics();
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => const DesktopFullscreenPlayer()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final accent = Theme.of(context).colorScheme.primary;
    final state = context.select<
        AudioPlayerService,
        ({
          bool isPlaying,
          bool isBuffering,
          bool shuffle,
          LoopMode loop,
          double volume,
          Duration duration,
        })>(
      (p) => (
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffle: p.shuffleEnabled,
        loop: p.loopMode,
        volume: p.volume,
        duration: p.duration,
      ),
    );
    final isFav = context.select<LocalLibraryService, bool>(
      (lib) => lib.isFavourite(track.id),
    );

    return Material(
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: GlassContainer(
                  quality: GlassQuality.minimal,
                  useOwnLayer: true,
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ),
          RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  // Left: Artwork + Title/Artist + Fav
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _openFullscreen(context),
                            child: Row(
                              children: [
                                _liquidArt(track.displayImage, 44,
                                    LiquidGlassTheme.radiusSmall, isDark),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      MarqueeText(
                                        track.title,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: muted, fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => context
                              .read<LocalLibraryService>()
                              .toggleFavourite(track),
                          icon: Icon(
                            isFav
                                ? CupertinoIcons.heart_fill
                                : CupertinoIcons.heart,
                            size: 18,
                            color: isFav ? accent : muted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Center: Glass Transport Pill
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.toggleShuffle,
                        icon: Icon(CupertinoIcons.shuffle,
                            size: 17, color: state.shuffle ? accent : muted),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.previousTrack,
                        icon: Icon(CupertinoIcons.backward_fill,
                            size: 20, color: fg),
                      ),
                      const SizedBox(width: 4),
                      GlassButton.custom(
                        surfaceStyle: GlassSurfaceStyle.solid,
                        onTap: player.togglePlayPause,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: state.isBuffering
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: fg),
                                )
                              : Icon(
                                  state.isPlaying
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill,
                                  color: fg,
                                  size: 20,
                                ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.nextTrack,
                        icon: Icon(CupertinoIcons.forward_fill,
                            size: 20, color: fg),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.toggleLoop,
                        icon: Icon(
                          state.loop == LoopMode.one
                              ? CupertinoIcons.repeat_1
                              : CupertinoIcons.repeat,
                          size: 17,
                          color: state.loop != LoopMode.off ? accent : muted,
                        ),
                      ),
                    ],
                  ),

                  // Right: Quality Badge, Time, Lyrics, Queue, Volume, PiP, Expand
                  Expanded(
                    flex: 3,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _LiquidQualityBadge(track: track, compact: true),
                          const SizedBox(width: 8),
                          ValueListenableBuilder<Duration>(
                            valueListenable: player.positionNotifier,
                            builder: (_, pos, __) => Text(
                              '${_fmt(pos)} / ${_fmt(state.duration)}',
                              style: TextStyle(color: muted, fontSize: 11.5),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: onLyricsTap,
                            icon: Icon(Icons.lyrics_outlined,
                                size: 18,
                                color: isLyricsOpen ? accent : muted),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const QueueScreen(),
                            ),
                            icon: Icon(Icons.queue_music,
                                size: 19, color: muted),
                          ),
                          SizedBox(
                            width: 82,
                            child: Slider(
                              value: state.volume.clamp(0.0, 1.0),
                              onChanged: player.setVolume,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip:
                                kIsWeb ? 'Picture-in-Picture' : 'Miniplayer',
                            onPressed: kIsWeb
                                ? () => WebPipService.toggle(player)
                                : () => context
                                    .read<DesktopTrayService>()
                                    .enterMiniPlayer(),
                            icon: Icon(Icons.picture_in_picture_alt,
                                size: 18, color: muted),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openFullscreen(context),
                            icon: Icon(Icons.open_in_full,
                                size: 17, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<Duration>(
              valueListenable: player.positionNotifier,
              builder: (_, pos, __) {
                final totalMs = state.duration.inMilliseconds;
                final frac = totalMs > 0
                    ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                    : 0.0;
                return LayoutBuilder(
                  builder: (context, c) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) {
                      if (totalMs <= 0) return;
                      final p =
                          (d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0);
                      player.seekTo(
                          Duration(milliseconds: (p * totalMs).round()));
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: frac,
                        minHeight: 3,
                        backgroundColor: fg.withValues(alpha: 0.14),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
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
        ],
      ),
    );
  }
}

// ============================================================================
// MOBILE EXPANDED LIQUID PLAYER (Portrait + Landscape)
// ============================================================================

void showLiquidExpandedPlayer(BuildContext context) {
  final outerPad = MediaQuery.viewPaddingOf(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => PlayerSwipeDismissWrapper(
      onDismiss: () => Navigator.of(sheetCtx).pop(),
      child: _LiquidExpandedPlayerSheet(
        topInset: outerPad.top,
        bottomInset: outerPad.bottom,
      ),
    ),
  );
}

class _LiquidExpandedPlayerSheet extends StatelessWidget {
  final double topInset;
  final double bottomInset;

  const _LiquidExpandedPlayerSheet({
    required this.topInset,
    required this.bottomInset,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final accent = Theme.of(context).colorScheme.primary;
    final player = context.read<AudioPlayerService>();

    final snap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffle,
          LoopMode loop,
          Duration duration,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffle: p.shuffleEnabled,
        loop: p.loopMode,
        duration: p.duration,
      ),
    );

    final track = snap.track;
    if (track == null) return const SizedBox.shrink();

    final isFav = context.select<LocalLibraryService, bool>(
      (lib) => lib.isFavourite(track.id),
    );

    return ArtworkTheme(
      imageUrl: track.displayImage,
      enabled: settings.useDynamicPlayerColors,
      builder: (context, artScheme) {
        final routePad = MediaQuery.viewPaddingOf(context);
        final effectiveTop =
            (topInset > 0 ? topInset : routePad.top) + 6.0;
        final effectiveBottom =
            (bottomInset > 0 ? bottomInset : routePad.bottom) + 14.0;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: _liquidArtworkBackdrop(
            imageUrl: track.displayImage,
            glowColor: artScheme.primary,
            isDark: isDark,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                effectiveTop.clamp(12.0, 108.0),
                20,
                effectiveBottom.clamp(16.0, 96.0),
              ),
              child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth > constraints.maxHeight) {
                      final artSize =
                          (constraints.maxHeight - 16).clamp(140.0, 300.0);
                      return Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                                LiquidGlassTheme.radiusLarge),
                            child: SizedBox(
                              width: artSize,
                              height: artSize,
                              child: AnimatedArtworkScope(
                                track: track,
                                enabled: settings.animatedCoverArt,
                                isPlaying: snap.isPlaying,
                                builder: (context, videoCtrl) => Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    _liquidArt(track.displayImage, artSize,
                                        LiquidGlassTheme.radiusLarge, isDark),
                                    AnimatedArtworkSurface(
                                      controller: videoCtrl,
                                      borderRadius: BorderRadius.circular(
                                          LiquidGlassTheme.radiusLarge),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _LiquidQualityBadge(
                                        track: track, compact: true),
                                    const SizedBox(width: 8),
                                    _LiquidAddonBadge(
                                        track: track, compact: true),
                                    const Spacer(),
                                    if (!kIsWeb)
                                      IconButton(
                                        tooltip: 'Visualiser',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                const VisualizerScreen(),
                                          ),
                                        ),
                                        icon: Icon(Icons.graphic_eq_rounded,
                                            color: muted, size: 20),
                                      ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => Navigator.pop(context),
                                      icon: Icon(CupertinoIcons.chevron_down,
                                          color: muted),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: MarqueeText(
                                        track.title,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => context
                                          .read<LocalLibraryService>()
                                          .toggleFavourite(track),
                                      icon: Icon(
                                        isFav
                                            ? CupertinoIcons.heart_fill
                                            : CupertinoIcons.heart,
                                        color: isFav ? accent : muted,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ClickableArtistText(
                                        track.artist,
                                        style: TextStyle(
                                            color: muted, fontSize: 14),
                                      ),
                                    ),
                                    _LiquidPlayerMenuButton(
                                        track: track,
                                        player: player,
                                        color: muted),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                _LiquidSlider(
                                    player: player,
                                    duration: snap.duration,
                                    muted: muted),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    IconButton(
                                      onPressed: () => showModalBottomSheet(
                                        context: context,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (_) => const LyricsScreen(),
                                      ),
                                      icon: Icon(Icons.lyrics_outlined,
                                          color: muted),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          onPressed: player.previousTrack,
                                          icon: Icon(
                                              CupertinoIcons.backward_fill,
                                              size: 32,
                                              color: fg),
                                        ),
                                        const SizedBox(width: 14),
                                        GlassButton.custom(
                                          onTap: player.togglePlayPause,
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Icon(
                                              snap.isPlaying
                                                  ? CupertinoIcons.pause_fill
                                                  : CupertinoIcons.play_fill,
                                              color: fg,
                                              size: 32,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        IconButton(
                                          onPressed: player.nextTrack,
                                          icon: Icon(
                                              CupertinoIcons.forward_fill,
                                              size: 32,
                                              color: fg),
                                        ),
                                      ],
                                    ),
                                    IconButton(
                                      onPressed: () => showModalBottomSheet(
                                        context: context,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (_) => const QueueScreen(),
                                      ),
                                      icon: Icon(Icons.queue_music,
                                          color: muted),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }

                    final maxArtW = constraints.maxWidth.clamp(200.0, 420.0);
                    final maxArtH =
                        (constraints.maxHeight - 330.0).clamp(200.0, 420.0);
                    final artSize = maxArtW < maxArtH ? maxArtW : maxArtH;
                    return Column(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Center(
                              child: GestureDetector(
                                onTap: () => Navigator.pop(context),
                                child: Container(
                                  width: 38,
                                  height: 4,
                                  margin:
                                      const EdgeInsets.only(top: 4, bottom: 6),
                                  decoration: BoxDecoration(
                                    color: fg.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                            if (!kIsWeb)
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton(
                                  tooltip: 'Visualiser',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            const VisualizerScreen()),
                                  ),
                                  icon: Icon(Icons.graphic_eq_rounded,
                                      color: muted, size: 20),
                                ),
                              ),
                          ],
                        ),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                        ArtworkSwipeDeck(
                          trackKey: track.id,
                          onNext: player.nextTrack,
                          onPrevious: player.previousTrack,
                          child: SizedBox(
                            width: artSize,
                            height: artSize,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                  LiquidGlassTheme.radiusLarge),
                              child: AnimatedArtworkScope(
                                track: track,
                                enabled: settings.animatedCoverArt,
                                isPlaying: snap.isPlaying,
                                builder: (context, videoCtrl) => Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    _liquidArt(
                                        track.displayImage,
                                        artSize,
                                        LiquidGlassTheme.radiusLarge,
                                        isDark),
                                    AnimatedArtworkSurface(
                                      controller: videoCtrl,
                                      borderRadius: BorderRadius.circular(
                                          LiquidGlassTheme.radiusLarge),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            _LiquidQualityBadge(track: track),
                            _LiquidAddonBadge(track: track),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: MarqueeText(
                                track.title,
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                onPressed: () => context
                                    .read<LocalLibraryService>()
                                    .toggleFavourite(track),
                                icon: Icon(
                                  isFav
                                      ? CupertinoIcons.heart_fill
                                      : CupertinoIcons.heart,
                                  color: isFav ? accent : muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: ClickableArtistText(
                                track.artist,
                                style: TextStyle(color: muted, fontSize: 15),
                              ),
                            ),
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: Center(
                                child: _LiquidPlayerMenuButton(
                                    track: track, player: player, color: muted),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _LiquidSlider(
                            player: player,
                            duration: snap.duration,
                            muted: muted),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Selector<AudioPlayerService, bool>(
                              selector: (_, p) => p.shuffleEnabled,
                              builder: (_, shuffle, __) => IconButton(
                                onPressed: player.toggleShuffle,
                                icon: Icon(
                                  CupertinoIcons.shuffle,
                                  size: 20,
                                  color: shuffle ? accent : muted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              onPressed: player.previousTrack,
                              icon: Icon(CupertinoIcons.backward_fill,
                                  size: 36, color: fg),
                            ),
                            const SizedBox(width: 18),
                            GlassButton.custom(
                              onTap: player.togglePlayPause,
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: snap.isBuffering
                                    ? SizedBox(
                                        width: 30,
                                        height: 30,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2.5, color: fg),
                                      )
                                    : Icon(
                                        snap.isPlaying
                                            ? CupertinoIcons.pause_fill
                                            : CupertinoIcons.play_fill,
                                        color: fg,
                                        size: 38,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 18),
                            IconButton(
                              onPressed: player.nextTrack,
                              icon: Icon(CupertinoIcons.forward_fill,
                                  size: 36, color: fg),
                            ),
                            const SizedBox(width: 8),
                            Selector<AudioPlayerService, LoopMode>(
                              selector: (_, p) => p.loopMode,
                              builder: (_, loop, __) => IconButton(
                                onPressed: player.toggleLoop,
                                icon: Icon(
                                  loop == LoopMode.one
                                      ? CupertinoIcons.repeat_1
                                      : CupertinoIcons.repeat,
                                  size: 20,
                                  color: loop != LoopMode.off ? accent : muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              onPressed: () => showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) => const LyricsScreen(),
                              ),
                              icon: Icon(Icons.lyrics_outlined,
                                  size: 22, color: muted),
                            ),
                            const SizedBox(width: 56),
                            IconButton(
                              onPressed: () => showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) => const QueueScreen(),
                              ),
                              icon: Icon(Icons.queue_music,
                                  size: 23, color: muted),
                            ),
                          ],
                        ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ),
        );
      },
    );
  }
}

// ============================================================================
// DESKTOP FULLSCREEN LIQUID PLAYER
// ============================================================================

class LiquidDesktopFullscreenPlayer extends StatefulWidget {
  const LiquidDesktopFullscreenPlayer({super.key});

  @override
  State<LiquidDesktopFullscreenPlayer> createState() =>
      _LiquidDesktopFullscreenPlayerState();
}

class _LiquidDesktopFullscreenPlayerState
    extends State<LiquidDesktopFullscreenPlayer> {
  String? _sidePane;
  double _paneWidth = DeviceSpec.isTv ? 560.0 : 380.0;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final accent = Theme.of(context).colorScheme.primary;
    final player = context.read<AudioPlayerService>();

    final snap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffle,
          LoopMode loop,
          Duration duration,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffle: p.shuffleEnabled,
        loop: p.loopMode,
        duration: p.duration,
      ),
    );

    final track = snap.track;
    if (track == null) {
      return Scaffold(
        backgroundColor: LiquidGlassTheme.scaffoldBackground(isDark),
        body: Center(
          child: GlassButton.custom(
            shape: const LiquidRoundedSuperellipse(borderRadius: 19),
            onTap: () => Navigator.of(context, rootNavigator: true).pop(),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Text('Back'),
            ),
          ),
        ),
      );
    }

    final isFav = context.select<LocalLibraryService, bool>(
      (lib) => lib.isFavourite(track.id),
    );

    return ArtworkTheme(
      imageUrl: track.displayImage,
      enabled: settings.useDynamicPlayerColors,
      builder: (context, artScheme) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: _liquidArtworkBackdrop(
            imageUrl: track.displayImage,
            glowColor: artScheme.primary,
            isDark: isDark,
            child: SafeArea(
              top: false,
              child: Padding(
                padding:
                    EdgeInsets.only(top: MediaQuery.viewPaddingOf(context).top),
                child: Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 10),
                          child: Row(
                            children: [
                              TvFocusable(
                                showBorder: false,
                                onActivate: () =>
                                    Navigator.of(context, rootNavigator: true)
                                        .pop(),
                                child: IconButton(
                                  onPressed: () =>
                                      Navigator.of(context, rootNavigator: true)
                                          .pop(),
                                  icon: Icon(CupertinoIcons.chevron_down,
                                      color: muted),
                                ),
                              ),
                              const Spacer(),
                              if (!kIsWeb)
                                TvFocusable(
                                  showBorder: false,
                                  onActivate: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) =>
                                            const VisualizerScreen()),
                                  ),
                                  child: IconButton(
                                    tooltip: 'Visualiser',
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              const VisualizerScreen()),
                                    ),
                                    icon: Icon(Icons.graphic_eq_rounded,
                                        color: muted, size: 21),
                                  ),
                                ),
                              _LiquidPlayerMenuButton(
                                  track: track, player: player, color: muted),
                            ],
                          ),
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final isCompact = _sidePane != null;
                              final artSize = isCompact
                                  ? math
                                      .min(constraints.maxHeight * 0.40,
                                          constraints.maxWidth * 0.56)
                                      .clamp(120.0, 280.0)
                                  : math
                                      .min(constraints.maxHeight * 0.64,
                                          constraints.maxWidth * 0.72)
                                      .clamp(160.0, 400.0);

                              final artWidget = ClipRRect(
                                borderRadius: BorderRadius.circular(
                                    LiquidGlassTheme.radiusLarge),
                                child: SizedBox(
                                  width: artSize,
                                  height: artSize,
                                  child: AnimatedArtworkScope(
                                    track: track,
                                    enabled: settings.animatedCoverArt,
                                    isPlaying: snap.isPlaying,
                                    builder: (context, videoCtrl) => Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        _liquidArt(
                                            track.displayImage,
                                            artSize,
                                            LiquidGlassTheme.radiusLarge,
                                            isDark),
                                        AnimatedArtworkSurface(
                                          controller: videoCtrl,
                                          borderRadius: BorderRadius.circular(
                                              LiquidGlassTheme.radiusLarge),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );

                              final controlsBlock = ConstrainedBox(
                                constraints: BoxConstraints(
                                    maxWidth: isCompact ? 460 : 500),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: MarqueeText(
                                            track.title,
                                            style: TextStyle(
                                              color: fg,
                                              fontSize: isCompact ? 22 : 30,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        TvFocusable(
                                          showBorder: false,
                                          onActivate: () => context
                                              .read<LocalLibraryService>()
                                              .toggleFavourite(track),
                                          child: IconButton(
                                            onPressed: () => context
                                                .read<LocalLibraryService>()
                                                .toggleFavourite(track),
                                            icon: Icon(
                                              isFav
                                                  ? CupertinoIcons.heart_fill
                                                  : CupertinoIcons.heart,
                                              color: isFav ? accent : muted,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    ClickableArtistText(
                                      track.artist,
                                      style: TextStyle(
                                          color: muted,
                                          fontSize: isCompact ? 13 : 15),
                                    ),
                                    const SizedBox(height: 18),
                                    _LiquidSlider(
                                        player: player,
                                        duration: snap.duration,
                                        muted: muted),
                                    const SizedBox(height: 20),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Selector<AudioPlayerService, bool>(
                                          selector: (_, p) => p.shuffleEnabled,
                                          builder: (_, shuffle, __) =>
                                              TvFocusable(
                                            showBorder: false,
                                            onActivate: player.toggleShuffle,
                                            child: IconButton(
                                              tooltip: 'Shuffle',
                                              onPressed: player.toggleShuffle,
                                              icon: Icon(
                                                CupertinoIcons.shuffle,
                                                size: isCompact ? 18 : 20,
                                                color: shuffle ? accent : muted,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        TvFocusable(
                                          showBorder: false,
                                          onActivate: player.previousTrack,
                                          child: IconButton(
                                            onPressed: player.previousTrack,
                                            icon: Icon(
                                                CupertinoIcons.backward_fill,
                                                size: isCompact ? 30 : 36,
                                                color: fg),
                                          ),
                                        ),
                                        const SizedBox(width: 18),
                                        TvFocusable(
                                          showBorder: false,
                                          autofocus: true,
                                          onActivate: player.togglePlayPause,
                                          child: GlassButton.custom(
                                            onTap: player.togglePlayPause,
                                            child: Padding(
                                              padding: EdgeInsets.all(
                                                  isCompact ? 14 : 18),
                                              child: snap.isBuffering
                                                  ? SizedBox(
                                                      width: 28,
                                                      height: 28,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2.5,
                                                        color: fg,
                                                      ),
                                                    )
                                                  : Icon(
                                                      snap.isPlaying
                                                          ? CupertinoIcons
                                                              .pause_fill
                                                          : CupertinoIcons
                                                              .play_fill,
                                                      size: isCompact ? 32 : 38,
                                                      color: fg,
                                                    ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 18),
                                        TvFocusable(
                                          showBorder: false,
                                          onActivate: player.nextTrack,
                                          child: IconButton(
                                            onPressed: player.nextTrack,
                                            icon: Icon(
                                                CupertinoIcons.forward_fill,
                                                size: isCompact ? 30 : 36,
                                                color: fg),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Selector<AudioPlayerService, LoopMode>(
                                          selector: (_, p) => p.loopMode,
                                          builder: (_, loop, __) => TvFocusable(
                                            showBorder: false,
                                            onActivate: player.toggleLoop,
                                            child: IconButton(
                                              tooltip: 'Repeat',
                                              onPressed: player.toggleLoop,
                                              icon: Icon(
                                                loop == LoopMode.one
                                                    ? CupertinoIcons.repeat_1
                                                    : CupertinoIcons.repeat,
                                                size: isCompact ? 18 : 20,
                                                color: loop != LoopMode.off
                                                    ? accent
                                                    : muted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        TvFocusable(
                                          showBorder: false,
                                          radius: 12,
                                          onActivate: () => setState(() {
                                            _sidePane = _sidePane == 'lyrics'
                                                ? null
                                                : 'lyrics';
                                          }),
                                          child: IconButton(
                                            tooltip: 'Lyrics',
                                            onPressed: () => setState(() {
                                              _sidePane = _sidePane == 'lyrics'
                                                  ? null
                                                  : 'lyrics';
                                            }),
                                            icon: Icon(Icons.lyrics_outlined,
                                                size: 20,
                                                color: _sidePane == 'lyrics'
                                                    ? accent
                                                    : muted),
                                          ),
                                        ),
                                        if (!DeviceSpec.isTv) ...[
                                          const SizedBox(width: 24),
                                          TvFocusable(
                                            showBorder: false,
                                            onActivate: kIsWeb
                                                ? () =>
                                                    WebPipService.toggle(player)
                                                : () => context
                                                    .read<DesktopTrayService>()
                                                    .enterMiniPlayer(),
                                            child: IconButton(
                                              tooltip: kIsWeb
                                                  ? 'Picture-in-Picture'
                                                  : 'Miniplayer',
                                              onPressed: kIsWeb
                                                  ? () =>
                                                      WebPipService.toggle(player)
                                                  : () => context
                                                      .read<DesktopTrayService>()
                                                      .enterMiniPlayer(),
                                              icon: Icon(
                                                  Icons.picture_in_picture_alt,
                                                  size: 20,
                                                  color: muted),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(width: 24),
                                        TvFocusable(
                                          showBorder: false,
                                          radius: 12,
                                          onActivate: () => setState(() {
                                            _sidePane = _sidePane == 'queue'
                                                ? null
                                                : 'queue';
                                          }),
                                          child: IconButton(
                                            tooltip: 'Queue',
                                            onPressed: () => setState(() {
                                              _sidePane = _sidePane == 'queue'
                                                  ? null
                                                  : 'queue';
                                            }),
                                            icon: Icon(Icons.queue_music,
                                                size: 21,
                                                color: _sidePane == 'queue'
                                                    ? accent
                                                    : muted),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );

                              if (isCompact) {
                                final compactArt = (constraints.maxHeight * 0.44)
                                    .clamp(150.0, 260.0);
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 8),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                            LiquidGlassTheme.radiusLarge),
                                        child: SizedBox(
                                          width: compactArt,
                                          height: compactArt,
                                          child: AnimatedArtworkScope(
                                            track: track,
                                            enabled: settings.animatedCoverArt,
                                            isPlaying: snap.isPlaying,
                                            builder: (context, videoCtrl) =>
                                                Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                _liquidArt(
                                                  track.displayImage,
                                                  compactArt,
                                                  LiquidGlassTheme.radiusLarge,
                                                  isDark,
                                                ),
                                                AnimatedArtworkSurface(
                                                  controller: videoCtrl,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          LiquidGlassTheme
                                                              .radiusLarge),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          _LiquidQualityBadge(track: track),
                                          _LiquidAddonBadge(track: track),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.topCenter,
                                          child: controlsBlock,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 36, vertical: 16),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        artWidget,
                                        const SizedBox(height: 12),
                                        Wrap(
                                          spacing: 8,
                                          alignment: WrapAlignment.center,
                                          children: [
                                            _LiquidQualityBadge(track: track),
                                            _LiquidAddonBadge(track: track),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 44),
                                    Expanded(child: controlsBlock),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_sidePane != null) ...[
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeColumn,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (d) {
                          final screenW = MediaQuery.sizeOf(context).width;
                          final maxW = (screenW * 0.70).clamp(280.0, screenW);
                          setState(() {
                            _paneWidth =
                                (_paneWidth - d.delta.dx).clamp(260.0, maxW);
                          });
                        },
                        child: Container(
                          width: 6,
                          alignment: Alignment.center,
                          child: Container(
                            width: 1,
                            color: LiquidGlassTheme.hairlineBorder(isDark),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: DeviceSpec.isTv
                          ? _paneWidth.clamp(
                              260.0,
                              MediaQuery.sizeOf(context).width * 0.48,
                            )
                          : _paneWidth,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                        child: GlassContainer.card(
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                                  children: [
                                    if (!DeviceSpec.isTv) ...[
                                      TextButton(
                                        onPressed: () =>
                                            setState(() => _sidePane = 'queue'),
                                        child: Text(
                                          'Queue',
                                          style: TextStyle(
                                            color: _sidePane == 'queue'
                                                ? accent
                                                : muted,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => setState(
                                            () => _sidePane = 'lyrics'),
                                        child: Text(
                                          'Lyrics',
                                          style: TextStyle(
                                            color: _sidePane == 'lyrics'
                                                ? accent
                                                : muted,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ] else
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 6),
                                        child: Text(
                                          _sidePane == 'queue'
                                              ? 'Queue'
                                              : 'Lyrics',
                                          style: TextStyle(
                                            color: accent,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    if (_sidePane == 'queue')
                                      TvFocusable(
                                        showBorder: false,
                                        radius: 10,
                                        onActivate: player.clearQueueKeepCurrent,
                                        child: TextButton(
                                          onPressed:
                                              player.clearQueueKeepCurrent,
                                          child: Text('Clear',
                                              style: TextStyle(color: accent)),
                                        ),
                                      ),
                                    TvFocusable(
                                      showBorder: false,
                                      onActivate: () =>
                                          setState(() => _sidePane = null),
                                      child: IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            setState(() => _sidePane = null),
                                        icon: Icon(CupertinoIcons.xmark,
                                            size: 16, color: muted),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Divider(
                                  height: 1,
                                  color:
                                      LiquidGlassTheme.hairlineBorder(isDark)),
                              Expanded(
                                child: _sidePane == 'queue'
                                    ? Column(
                                        children: [
                                          const Expanded(child: QueueList()),
                                          Divider(
                                            height: 1,
                                            color:
                                                LiquidGlassTheme.hairlineBorder(
                                                    isDark),
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.fromLTRB(
                                                14, 6, 10, 6),
                                            child: QueueControls(),
                                          ),
                                        ],
                                      )
                                    : LyricsList(
                                        isDark: isDark,
                                        showHeader: false,
                                        onClose: () =>
                                            setState(() => _sidePane = null),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LiquidSlider extends StatelessWidget {
  final AudioPlayerService player;
  final Duration duration;
  final Color muted;

  const _LiquidSlider({
    required this.player,
    required this.duration,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionNotifier,
      builder: (_, pos, __) {
        final totalMs = duration.inMilliseconds;
        final val = totalMs > 0
            ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0;
        return Column(
          children: [
            TvSeekBarWrapper(
              onStepLeft: () {
                if (totalMs <= 0) return;
                final next = (pos.inMilliseconds - 10000).clamp(0, totalMs);
                player.seekTo(Duration(milliseconds: next));
              },
              onStepRight: () {
                if (totalMs <= 0) return;
                final next = (pos.inMilliseconds + 10000).clamp(0, totalMs);
                player.seekTo(Duration(milliseconds: next));
              },
              child: Slider(
                value: val,
                onChanged: (v) {
                  if (totalMs > 0) {
                    player.seekTo(
                        Duration(milliseconds: (v * totalMs).round()));
                  }
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmt(pos), style: TextStyle(color: muted, fontSize: 11.5)),
                Text(_fmtRemaining(pos, duration),
                    style: TextStyle(color: muted, fontSize: 11.5)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _LiquidQualityBadge extends StatelessWidget {
  final Track track;
  final bool compact;

  const _LiquidQualityBadge({required this.track, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final showBadges =
        context.select<SettingsService, bool>((s) => s.showQualityBadges);
    if (!showBadges) return const SizedBox.shrink();
    final quality = context.select<AudioPlayerService,
        ({String? label, String? detail, StreamQualityTier? tier})>(
      (p) => (
        label: p.qualityLabel,
        detail: p.qualityDetail,
        tier: p.qualityTier,
      ),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final label = (quality.label != null && quality.label!.trim().isNotEmpty)
        ? quality.label!.trim().toUpperCase()
        : 'AUDIO';
    final tier = quality.tier ?? StreamQualityTier.standard;
    final detail = quality.detail;

    final Color fg;
    final IconData? icon;
    switch (tier) {
      case StreamQualityTier.atmos:
        fg = isDark ? const Color(0xFFB39DDB) : const Color(0xFF5E35B1);
        icon = Icons.spatial_audio_rounded;
      case StreamQualityTier.hiRes:
        fg = isDark ? const Color(0xFFFFCA28) : const Color(0xFFD97706);
        icon = Icons.high_quality_rounded;
      case StreamQualityTier.lossless:
        fg = Theme.of(context).colorScheme.primary;
        icon = Icons.graphic_eq_rounded;
      case StreamQualityTier.standard:
        fg = isDark ? Colors.white60 : Colors.black54;
        icon = null;
    }

    final badge = GestureDetector(
      onTap: () => showAudioStatsDialog(context),
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: compact ? 7 : 10, vertical: compact ? 2 : 4),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: fg.withValues(alpha: 0.42)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 11 : 13, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: compact ? 9.5 : 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );

    return detail != null && detail.isNotEmpty
        ? Tooltip(message: '$detail (tap for file stats)', child: badge)
        : Tooltip(message: 'Tap for file stats', child: badge);
  }
}

class _LiquidAddonBadge extends StatelessWidget {
  final Track track;
  final bool compact;

  const _LiquidAddonBadge({required this.track, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final showBadges =
        context.select<SettingsService, bool>((s) => s.showQualityBadges);
    if (!showBadges) return const SizedBox.shrink();
    final providerId = context.select<AudioPlayerService, String?>(
      (p) => p.currentProviderAddonId,
    );
    final id = providerId ?? track.addonId;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    final addons = context.read<AddonService>();
    final name = addons.installedAddons
        .where((a) => a.id == id)
        .map((a) => addons.displayNameFor(a))
        .firstOrNull;
    if (name == null || name.trim().isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 10, vertical: compact ? 2 : 4),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        name.trim(),
        style: TextStyle(
          color: isDark ? Colors.white70 : Colors.black87,
          fontSize: compact ? 9.5 : 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LiquidPlayerMenuButton extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final Color color;

  const _LiquidPlayerMenuButton({
    required this.track,
    required this.player,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final radioActive = player.radioSeed != null;
    return GlassPullDownButton(
      icon: Icon(CupertinoIcons.ellipsis, color: color, size: 20),
      buttonWidth: 38,
      buttonHeight: 38,
      useRootOverlay: true,
      items: [
        GlassMenuItem(
          title: 'Share',
          icon: const Icon(CupertinoIcons.share),
          onTap: () => shareCurrentTrack(context, track),
        ),
        GlassMenuItem(
          title: s.goToArtist,
          icon: const Icon(CupertinoIcons.person),
          onTap: () => openArtistForTrack(context, track),
        ),
        GlassMenuItem(
          title: s.goToAlbum,
          icon: const Icon(CupertinoIcons.music_albums),
          enabled: trackHasAlbum(track),
          onTap: () => openAlbumForTrack(context, track),
        ),
        GlassMenuItem(
          title: s.addToLibrary,
          icon: const Icon(CupertinoIcons.plus_square),
          onTap: () => showAddTracksToLibrarySheet(context, [track]),
        ),
        if (canDownloadTrack(context, track))
          GlassMenuItem(
            title: s.downloadLabel,
            icon: const Icon(CupertinoIcons.arrow_down_circle),
            onTap: () => downloadTrackWithFeedback(context, track),
          ),
        if (!kIsWeb)
          GlassMenuItem(
            title: radioActive ? s.stopRadio : s.startRadio,
            icon: const Icon(Icons.radio),
            onTap: () => toggleRadio(context, player, track),
          ),
        GlassMenuItem(
          title: s.audioStats,
          icon: const Icon(CupertinoIcons.info),
          onTap: () => showAudioStatsDialog(context),
        ),
        GlassMenuItem(
          title: s.audioOutput,
          icon: const Icon(CupertinoIcons.speaker_2),
          onTap: () => openCastOutputSwitcher(context),
        ),
        GlassMenuItem(
          title: s.sleepTimer,
          icon: const Icon(CupertinoIcons.moon_zzz),
          onTap: () => showSleepTimerSheet(context),
        ),
        if (!kIsWeb)
          GlassMenuItem(
            title: 'Immersive 3D Audio',
            icon: const Icon(Icons.surround_sound_outlined),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HrirSettingsPage()),
            ),
          ),
      ],
    );
  }
}

