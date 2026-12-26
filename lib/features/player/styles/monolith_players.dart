import 'package:cached_network_image/cached_network_image.dart';
import '../../shared/universal_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../../core/theme/monolith_theme.dart';
import '../../../core/utils/device_spec.dart';
import '../../lyrics/lyrics_screen.dart';
import '../../settings/settings_screen.dart' show HrirSettingsPage;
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
import '../now_playing_actions.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../visualizer_screen.dart';
import '../widgets/artwork_swipe_deck.dart';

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

class _TvMonolithSeekBar extends StatefulWidget {
  final double fraction;
  final Duration position;
  final Duration duration;
  final Color accent;
  final Color borderCol;
  final bool isDark;
  final ValueChanged<Duration>? onSeek;

  const _TvMonolithSeekBar({
    required this.fraction,
    required this.position,
    required this.duration,
    required this.accent,
    required this.borderCol,
    required this.isDark,
    required this.onSeek,
  });

  @override
  State<_TvMonolithSeekBar> createState() => _TvMonolithSeekBarState();
}

class _TvMonolithSeekBarState extends State<_TvMonolithSeekBar> {
  bool _focused = false;

  void _step(int seconds) {
    final cb = widget.onSeek;
    if (cb == null || widget.duration.inMilliseconds <= 0) return;
    final nextMs = (widget.position.inMilliseconds + seconds * 1000)
        .clamp(0, widget.duration.inMilliseconds);
    cb(Duration(milliseconds: nextMs));
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = widget.duration.inMilliseconds;
    return Focus(
      debugLabel: TvFocusable.focusDebugLabel,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _step(-10);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _step(10);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: _monolithSegmentedBar(
              fraction: widget.fraction,
              accent: widget.accent,
              borderCol: _focused
                  ? widget.accent.withValues(alpha: 0.45)
                  : widget.borderCol,
              height: _focused ? 18 : 14,
              onSeek: totalMs > 0 && widget.onSeek != null
                  ? (p) => widget.onSeek!(
                        Duration(milliseconds: (p * totalMs).round()),
                      )
                  : null,
            ),
          ),
          AnimatedOpacity(
            opacity: _focused ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 140),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '◀ -10s  ·  SEEK  ·  +10s ▶',
                style: MonolithTheme.monoStyle(
                  isDark: widget.isDark,
                  fontSize: 10.5,
                  color: widget.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _monolithSegmentedBar({
  required double fraction,
  required Color accent,
  required Color borderCol,
  double height = 8,
  void Function(double frac)? onSeek,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 200.0;
      const tickStep = 11.0;
      final count = (w / tickStep).floor().clamp(8, 140);
      final activeCount = (fraction.clamp(0.0, 1.0) * count).round();

      final bar = SizedBox(
        height: height,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < count; i++)
              Container(
                width: (i == activeCount && fraction > 0) ? 6.5 : 5.0,
                height: (i == activeCount && fraction > 0)
                    ? height
                    : height * 0.6,
                color: i <= activeCount && fraction > 0 ? accent : borderCol,
              ),
          ],
        ),
      );

      if (onSeek == null) return bar;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) {
          if (w > 0) onSeek((d.localPosition.dx / w).clamp(0.0, 1.0));
        },
        onHorizontalDragUpdate: (d) {
          if (w > 0) onSeek((d.localPosition.dx / w).clamp(0.0, 1.0));
        },
        child: bar,
      );
    },
  );
}

Widget _monolithArt(String url, double size, bool isDark) {
  final borderCol = MonolithTheme.border(isDark);
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: MonolithTheme.surfaceRaised(isDark),
      border: Border.all(color: borderCol, width: 1),
    ),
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
              errorWidget: (_, __, ___) => Icon(
                Icons.music_note,
                size: size * 0.42,
                color: MonolithTheme.mutedText(isDark),
              ),
            ),
          )
        : Icon(
            Icons.music_note,
            size: size * 0.42,
            color: MonolithTheme.mutedText(isDark),
          ),
  );
}

// ============================================================================
// MOBILE MINI BAR (docked bar, square artwork, top-edge progress line)
// ============================================================================

class MonolithMobileMiniBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;

  const MonolithMobileMiniBar({
    super.key,
    required this.track,
    required this.player,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final borderCol = MonolithTheme.border(isDark);
    final muted = MonolithTheme.mutedText(isDark);
    final isPlaying =
        context.select<AudioPlayerService, bool>((p) => p.isPlaying);
    final isBuffering =
        context.select<AudioPlayerService, bool>((p) => p.isBuffering);
    final isFav = context.select<LocalLibraryService, bool>(
      (lib) => lib.isFavourite(track.id),
    );

    return Material(
      color: MonolithTheme.sidebarBackground(isDark),
      child: GestureDetector(
        onTap: () => showMonolithExpandedPlayer(context),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: borderCol, width: 1),
              bottom: BorderSide(color: borderCol, width: 1),
            ),
          ),
        child: Column(
          children: [
            // Top-edge linear progress bar
            ValueListenableBuilder<Duration>(
              valueListenable: player.positionNotifier,
              builder: (_, pos, __) {
                final totalMs = player.duration.inMilliseconds;
                final frac = totalMs > 0
                    ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                    : 0.0;
                return LinearProgressIndicator(
                  value: frac,
                  minHeight: 2,
                  backgroundColor: borderCol,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                );
              },
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    _monolithArt(track.displayImage, 42, isDark),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarqueeText(
                            track.title.toUpperCase(),
                            style: MonolithTheme.monoStyle(
                              isDark: isDark,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MonolithTheme.monoStyle(
                              isDark: isDark,
                              fontSize: 11,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          context.read<LocalLibraryService>().toggleFavourite(track),
                      icon: Icon(
                        isFav ? Icons.favorite : Icons.favorite_border,
                        size: 19,
                        color: isFav ? accent : muted,
                      ),
                    ),
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: player.togglePlayPause,
                      child: Container(
                        width: 36,
                        height: 36,
                        color: accent,
                        child: isBuffering
                            ? const Padding(
                                padding: EdgeInsets.all(9),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                isPlaying ? Icons.pause : Icons.play_arrow,
                                color: Colors.white,
                                size: 22,
                              ),
                      ),
                    ),
                  ],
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

// ============================================================================
// DESKTOP PLAYER BAR (docked chrome bar with top-edge progress)
// ============================================================================

class MonolithDesktopBar extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final bool isDark;
  final bool isLyricsOpen;
  final VoidCallback onLyricsTap;
  final VoidCallback onCloseLyrics;

  const MonolithDesktopBar({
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
    final accent = Theme.of(context).colorScheme.primary;
    final borderCol = MonolithTheme.border(isDark);
    final muted = MonolithTheme.mutedText(isDark);
    final fg = isDark ? Colors.white : Colors.black;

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
      color: MonolithTheme.sidebarBackground(isDark),
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: borderCol, width: 1)),
        ),
      child: Column(
        children: [
          // Interactive top-edge segmented progress bar
          ValueListenableBuilder<Duration>(
            valueListenable: player.positionNotifier,
            builder: (_, pos, __) {
              final totalMs = state.duration.inMilliseconds;
              final frac = totalMs > 0
                  ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                  : 0.0;
              return _monolithSegmentedBar(
                fraction: frac,
                accent: accent,
                borderCol: borderCol,
                height: 9,
                onSeek: totalMs > 0
                    ? (p) => player.seekTo(
                        Duration(milliseconds: (p * totalMs).round()))
                    : null,
              );
            },
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  // Left: Square Artwork + Track Meta + Like
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _openFullscreen(context),
                            child: Row(
                              children: [
                                _monolithArt(track.displayImage, 44, isDark),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      MarqueeText(
                                        track.title.toUpperCase(),
                                        style: MonolithTheme.monoStyle(
                                          isDark: isDark,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: MonolithTheme.monoStyle(
                                          isDark: isDark,
                                          fontSize: 11.5,
                                          color: muted,
                                        ),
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
                            isFav ? Icons.favorite : Icons.favorite_border,
                            size: 18,
                            color: isFav ? accent : muted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Center: Transport Controls (crisp white play square like Eclipse)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.toggleShuffle,
                        icon: Icon(
                          Icons.shuffle,
                          size: 18,
                          color: state.shuffle ? accent : muted,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.previousTrack,
                        icon: Icon(Icons.skip_previous, size: 22, color: fg),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: player.togglePlayPause,
                        child: Container(
                          width: 38,
                          height: 38,
                          color: isDark ? Colors.white : Colors.black,
                          child: state.isBuffering
                              ? Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: isDark ? Colors.black : Colors.white,
                                  ),
                                )
                              : Icon(
                                  state.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  color: isDark ? Colors.black : Colors.white,
                                  size: 22,
                                ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.nextTrack,
                        icon: Icon(Icons.skip_next, size: 22, color: fg),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: player.toggleLoop,
                        icon: Icon(
                          state.loop == LoopMode.one
                              ? Icons.repeat_one
                              : Icons.repeat,
                          size: 18,
                          color: state.loop != LoopMode.off ? accent : muted,
                        ),
                      ),
                    ],
                  ),

                  // Right: Addon, Codec, Time, Lyrics, Queue, Volume, PiP, Fullscreen
                  Expanded(
                    flex: 3,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _MonolithCodecBadge(
                            track: track,
                            accent: accent,
                            isDark: isDark,
                            compact: true,
                          ),
                          const SizedBox(width: 10),
                          ValueListenableBuilder<Duration>(
                            valueListenable: player.positionNotifier,
                            builder: (_, pos, __) => Text(
                              '${_fmt(pos)} / ${_fmt(state.duration)}',
                              style: MonolithTheme.monoStyle(
                                isDark: isDark,
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: onLyricsTap,
                            icon: Icon(
                              Icons.lyrics_outlined,
                              size: 18,
                              color: isLyricsOpen ? accent : muted,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => const QueueScreen(),
                            ),
                            icon: Icon(Icons.queue_music, size: 19, color: muted),
                          ),
                          SizedBox(
                            width: 84,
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
                            icon: Icon(
                              Icons.picture_in_picture_alt,
                              size: 18,
                              color: muted,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openFullscreen(context),
                            icon:
                                Icon(Icons.open_in_full, size: 17, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

Widget _monolithGlowBackdrop({
  required Color glowColor,
  required bool isDark,
  Alignment center = const Alignment(-0.42, 0.0),
  required Widget child,
}) {
  if (!isDark) return child;
  return Stack(
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: center,
              radius: 1.45,
              stops: const [0.0, 0.32, 0.68, 1.0],
              colors: [
                glowColor.withValues(alpha: 0.16),
                glowColor.withValues(alpha: 0.07),
                glowColor.withValues(alpha: 0.015),
                Colors.black,
              ],
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

class _MonolithCodecBadge extends StatelessWidget {
  final Track track;
  final Color accent;
  final bool isDark;
  final bool compact;

  const _MonolithCodecBadge({
    required this.track,
    required this.accent,
    required this.isDark,
    this.compact = false,
  });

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
        fg = accent;
        icon = Icons.graphic_eq_rounded;
      case StreamQualityTier.standard:
        fg = isDark ? Colors.white54 : Colors.black54;
        icon = null;
    }

    final badge = GestureDetector(
      onTap: () => showAudioStatsDialog(context),
      child: Container(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
            : EdgeInsets.zero,
        decoration: compact
            ? BoxDecoration(
                border: Border.all(color: fg.withValues(alpha: 0.55)),
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: compact ? 11 : 14, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: MonolithTheme.monoStyle(
                isDark: isDark,
                fontSize: compact ? 9.5 : 12,
                fontWeight: FontWeight.w800,
                letterSpacing: compact ? 0.9 : 1.4,
                color: fg,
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

class _MonolithAddonBadge extends StatelessWidget {
  final Track track;
  final bool isDark;
  final bool compact;

  const _MonolithAddonBadge({
    required this.track,
    required this.isDark,
    this.compact = false,
  });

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
    final borderCol = MonolithTheme.border(isDark);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: MonolithTheme.surfaceRaised(isDark),
        border: Border.all(color: borderCol, width: 1),
      ),
      child: Text(
        name.trim().toUpperCase(),
        style: MonolithTheme.monoStyle(
          isDark: isDark,
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
          color: MonolithTheme.mutedText(isDark),
        ),
      ),
    );
  }
}

// ============================================================================
// MOBILE EXPANDED PLAYER
// ============================================================================

void showMonolithExpandedPlayer(BuildContext context) {
  final outerPad = MediaQuery.viewPaddingOf(context);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => PlayerSwipeDismissWrapper(
      onDismiss: () => Navigator.of(sheetCtx).pop(),
      child: _MonolithExpandedPlayerSheet(
        topInset: outerPad.top,
        bottomInset: outerPad.bottom,
      ),
    ),
  );
}

class _MonolithExpandedPlayerSheet extends StatelessWidget {
  final double topInset;
  final double bottomInset;

  const _MonolithExpandedPlayerSheet({
    required this.topInset,
    required this.bottomInset,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final accent = Theme.of(context).colorScheme.primary;
    final borderCol = MonolithTheme.border(isDark);
    final muted = MonolithTheme.mutedText(isDark);
    final fg = isDark ? Colors.white : Colors.black;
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
        final glowColor = artScheme.primary;
        final routePad = MediaQuery.viewPaddingOf(context);
        final effectiveTop =
            (topInset > 0 ? topInset : routePad.top) + 6.0;
        final effectiveBottom =
            (bottomInset > 0 ? bottomInset : routePad.bottom) + 14.0;
        return Scaffold(
          backgroundColor: MonolithTheme.scaffoldBackground(isDark),
          body: _monolithGlowBackdrop(
            glowColor: glowColor,
            isDark: isDark,
            center: const Alignment(0.0, -0.28),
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
                          Container(
                            width: artSize,
                            height: artSize,
                            decoration: BoxDecoration(
                              border: Border.all(color: borderCol, width: 1),
                              color: MonolithTheme.surfaceRaised(isDark),
                              boxShadow: [
                                BoxShadow(
                                  color: glowColor.withValues(alpha: 0.26),
                                  blurRadius: 72,
                                  spreadRadius: 2,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: AnimatedArtworkScope(
                              track: track,
                              enabled: settings.animatedCoverArt,
                              isPlaying: snap.isPlaying,
                              builder: (context, videoCtrl) => Stack(
                                fit: StackFit.expand,
                                children: [
                                  _monolithArt(
                                      track.displayImage, artSize, isDark),
                                  AnimatedArtworkSurface(
                                    controller: videoCtrl,
                                    borderRadius: BorderRadius.zero,
                                  ),
                                ],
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
                                    _MonolithCodecBadge(
                                      track: track,
                                      accent: accent,
                                      isDark: isDark,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 8),
                                    _MonolithAddonBadge(
                                      track: track,
                                      isDark: isDark,
                                      compact: true,
                                    ),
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
                                      icon: Icon(Icons.keyboard_arrow_down,
                                          color: muted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: MarqueeText(
                                        track.title,
                                        style: MonolithTheme.monoStyle(
                                          isDark: isDark,
                                          fontSize: 19,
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
                                            ? Icons.favorite
                                            : Icons.favorite_border,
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
                                        style: MonolithTheme.monoStyle(
                                          isDark: isDark,
                                          fontSize: 13.5,
                                          color: muted,
                                        ),
                                      ),
                                    ),
                                    _MonolithPlayerMenuButton(
                                      track: track,
                                      player: player,
                                      color: muted,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ValueListenableBuilder<Duration>(
                                  valueListenable: player.positionNotifier,
                                  builder: (_, pos, __) {
                                    final totalMs =
                                        snap.duration.inMilliseconds;
                                    final frac = totalMs > 0
                                        ? (pos.inMilliseconds / totalMs)
                                            .clamp(0.0, 1.0)
                                        : 0.0;
                                    return Column(
                                      children: [
                                        _monolithSegmentedBar(
                                          fraction: frac,
                                          accent: accent,
                                          borderCol: borderCol,
                                          height: 11,
                                          onSeek: totalMs > 0
                                              ? (p) => player.seekTo(Duration(
                                                  milliseconds:
                                                      (p * totalMs).round()))
                                              : null,
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              _fmt(pos),
                                              style: MonolithTheme.monoStyle(
                                                  isDark: isDark,
                                                  fontSize: 11,
                                                  color: muted),
                                            ),
                                            Text(
                                              _fmtRemaining(pos, snap.duration),
                                              style: MonolithTheme.monoStyle(
                                                  isDark: isDark,
                                                  fontSize: 11,
                                                  color: muted),
                                            ),
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 10),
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
                                          size: 20, color: muted),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          onPressed: player.previousTrack,
                                          icon: Icon(Icons.skip_previous,
                                              size: 36, color: fg),
                                        ),
                                        const SizedBox(width: 16),
                                        IconButton(
                                          onPressed: player.togglePlayPause,
                                          icon: snap.isBuffering
                                              ? SizedBox(
                                                  width: 30,
                                                  height: 30,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2.5,
                                                    color: fg,
                                                  ),
                                                )
                                              : Icon(
                                                  snap.isPlaying
                                                      ? Icons.pause
                                                      : Icons.play_arrow,
                                                  color: fg,
                                                  size: 46,
                                                ),
                                        ),
                                        const SizedBox(width: 16),
                                        IconButton(
                                          onPressed: player.nextTrack,
                                          icon: Icon(Icons.skip_next,
                                              size: 36, color: fg),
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
                                          size: 21, color: muted),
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
                    // Top capsule drag handle + Visualiser
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Center(
                          child: GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              width: 38,
                              height: 4,
                              margin: const EdgeInsets.only(top: 4, bottom: 6),
                              decoration: BoxDecoration(
                                color: (isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.62),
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
                                  builder: (_) => const VisualizerScreen(),
                                ),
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
                    // Square Artwork with vibrant glow (same proportions as classic player)
                    ArtworkSwipeDeck(
                      trackKey: track.id,
                      onNext: player.nextTrack,
                      onPrevious: player.previousTrack,
                      child: SizedBox(
                        width: artSize,
                        height: artSize,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: borderCol, width: 1),
                            color: MonolithTheme.surfaceRaised(isDark),
                            boxShadow: [
                              BoxShadow(
                                color: glowColor.withValues(alpha: 0.26),
                                blurRadius: 88,
                                spreadRadius: 4,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: AnimatedArtworkScope(
                            track: track,
                            enabled: settings.animatedCoverArt,
                            isPlaying: snap.isPlaying,
                            builder: (context, videoCtrl) => Stack(
                              fit: StackFit.expand,
                              children: [
                                _monolithArt(
                                    track.displayImage, artSize, isDark),
                                AnimatedArtworkSurface(
                                  controller: videoCtrl,
                                  borderRadius: BorderRadius.zero,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.center,
                      children: [
                        _MonolithCodecBadge(
                          track: track,
                          accent: accent,
                          isDark: isDark,
                        ),
                        _MonolithAddonBadge(
                          track: track,
                          isDark: isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Title & Like + Artist & Three-dot menu
                    Row(
                      children: [
                        Expanded(
                          child: MarqueeText(
                            track.title,
                            style: MonolithTheme.monoStyle(
                              isDark: isDark,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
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
                              isFav ? Icons.favorite : Icons.favorite_border,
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
                            style: MonolithTheme.monoStyle(
                              isDark: isDark,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: muted,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: _MonolithPlayerMenuButton(
                              track: track,
                              player: player,
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Segmented Progress Bar + Timestamps
                    ValueListenableBuilder<Duration>(
                      valueListenable: player.positionNotifier,
                      builder: (_, pos, __) {
                        final totalMs = snap.duration.inMilliseconds;
                        final frac = totalMs > 0
                            ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                            : 0.0;
                        return Column(
                          children: [
                            _monolithSegmentedBar(
                              fraction: frac,
                              accent: accent,
                              borderCol: borderCol,
                              height: 12,
                              onSeek: totalMs > 0
                                  ? (p) => player.seekTo(Duration(
                                      milliseconds: (p * totalMs).round()))
                                  : null,
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _fmt(pos),
                                  style: MonolithTheme.monoStyle(
                                      isDark: isDark,
                                      fontSize: 11,
                                      color: muted),
                                ),
                                Text(
                                  _fmtRemaining(pos, snap.duration),
                                  style: MonolithTheme.monoStyle(
                                      isDark: isDark,
                                      fontSize: 11,
                                      color: muted),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    // Centered Controls (Shuffle, Previous, bare Play/Pause, Next, Loop)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Selector<AudioPlayerService, bool>(
                          selector: (_, p) => p.shuffleEnabled,
                          builder: (_, shuffle, __) => IconButton(
                            onPressed: player.toggleShuffle,
                            icon: Icon(
                              Icons.shuffle,
                              size: 22,
                              color: shuffle ? accent : muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: player.previousTrack,
                          icon: Icon(Icons.skip_previous, size: 40, color: fg),
                        ),
                        const SizedBox(width: 20),
                        IconButton(
                          onPressed: player.togglePlayPause,
                          icon: snap.isBuffering
                              ? SizedBox(
                                  width: 34,
                                  height: 34,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: fg,
                                  ),
                                )
                              : Icon(
                                  snap.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  color: fg,
                                  size: 52,
                                ),
                        ),
                        const SizedBox(width: 20),
                        IconButton(
                          onPressed: player.nextTrack,
                          icon: Icon(Icons.skip_next, size: 40, color: fg),
                        ),
                        const SizedBox(width: 8),
                        Selector<AudioPlayerService, LoopMode>(
                          selector: (_, p) => p.loopMode,
                          builder: (_, loop, __) => IconButton(
                            onPressed: player.toggleLoop,
                            icon: Icon(
                              loop == LoopMode.one
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                              size: 22,
                              color: loop != LoopMode.off ? accent : muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Bottom Actions (Lyrics & Queue icons)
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
// DESKTOP FULLSCREEN PLAYER
// ============================================================================

class MonolithDesktopFullscreenPlayer extends StatefulWidget {
  const MonolithDesktopFullscreenPlayer({super.key});

  @override
  State<MonolithDesktopFullscreenPlayer> createState() =>
      _MonolithDesktopFullscreenPlayerState();
}

class _MonolithDesktopFullscreenPlayerState
    extends State<MonolithDesktopFullscreenPlayer> {
  String? _sidePane; // null | 'queue' | 'lyrics'
  double _paneWidth = DeviceSpec.isTv ? 560.0 : 380.0;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final accent = Theme.of(context).colorScheme.primary;
    final borderCol = MonolithTheme.border(isDark);
    final muted = MonolithTheme.mutedText(isDark);
    final fg = isDark ? Colors.white : Colors.black;
    final player = context.read<AudioPlayerService>();

    final snap = context.select<
        AudioPlayerService,
        ({
          Track? track,
          bool isPlaying,
          bool isBuffering,
          bool shuffle,
          LoopMode loop,
          double volume,
          Duration duration,
        })>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        shuffle: p.shuffleEnabled,
        loop: p.loopMode,
        volume: p.volume,
        duration: p.duration,
      ),
    );

    final track = snap.track;
    if (track == null) {
      return Scaffold(
        backgroundColor: MonolithTheme.scaffoldBackground(isDark),
        body: Center(
          child: OutlinedButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
            child: const Text('BACK'),
          ),
        ),
      );
    }

    final isFav = context.select<LocalLibraryService, bool>(
      (lib) => lib.isFavourite(track.id),
    );

    final nextTrack = context.select<AudioPlayerService, Track?>((p) {
      final q = p.queue;
      final idx = p.currentIndex;
      if (idx >= 0 && idx + 1 < q.length) return q[idx + 1];
      return null;
    });

    return ArtworkTheme(
      imageUrl: track.displayImage,
      enabled: settings.useDynamicPlayerColors,
      builder: (context, artScheme) {
        final glowColor = artScheme.primary;
        return Scaffold(
        backgroundColor: MonolithTheme.scaffoldBackground(isDark),
        body: _monolithGlowBackdrop(
          glowColor: glowColor,
          isDark: isDark,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(top: MediaQuery.viewPaddingOf(context).top),
              child: Row(
            children: [
              // Left Player Column (with its own top bar so 3-dot sits at top-right of player area)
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
                                Navigator.of(context, rootNavigator: true).pop(),
                            child: IconButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true).pop(),
                              icon: Icon(Icons.keyboard_arrow_down, color: muted),
                            ),
                          ),
                          const Spacer(),
                          if (!kIsWeb)
                            TvFocusable(
                              showBorder: false,
                              onActivate: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const VisualizerScreen(),
                                ),
                              ),
                              child: IconButton(
                                tooltip: 'Visualiser',
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const VisualizerScreen(),
                                  ),
                                ),
                                icon: Icon(Icons.graphic_eq_rounded,
                                    color: muted, size: 21),
                              ),
                            ),
                          _MonolithPlayerMenuButton(
                            track: track,
                            player: player,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final isCompact = _sidePane != null;
                          final isShortScreen = constraints.maxHeight < 520;
                          final artSize = isCompact
                              ? (isShortScreen
                                  ? (constraints.maxHeight * 0.34)
                                      .clamp(112.0, 200.0)
                                  : (constraints.maxHeight * 0.44)
                                      .clamp(150.0, 300.0))
                              : (constraints.maxHeight * 0.68)
                                  .clamp(160.0, 420.0);

                          final artWidget = Container(
                            width: artSize,
                            height: artSize,
                            decoration: BoxDecoration(
                              border: Border.all(color: borderCol, width: 1),
                              color: MonolithTheme.surfaceRaised(isDark),
                              boxShadow: [
                                BoxShadow(
                                  color: glowColor.withValues(alpha: 0.24),
                                  blurRadius: 96,
                                  spreadRadius: 6,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: AnimatedArtworkScope(
                              track: track,
                              enabled: settings.animatedCoverArt,
                              isPlaying: snap.isPlaying,
                              builder: (context, videoCtrl) => Stack(
                                fit: StackFit.expand,
                                children: [
                                  _monolithArt(
                                      track.displayImage, artSize, isDark),
                                  AnimatedArtworkSurface(
                                    controller: videoCtrl,
                                    borderRadius: BorderRadius.zero,
                                  ),
                                ],
                              ),
                            ),
                          );

                          final controlsBlock = ConstrainedBox(
                            constraints: BoxConstraints(
                                maxWidth: isCompact ? 460 : 500),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: isCompact
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: MarqueeText(
                                        track.title.toUpperCase(),
                                        style: MonolithTheme.displayStyle(
                                          isDark: isDark,
                                          fontSize: isCompact ? 22 : 32,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 0.6,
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
                                              ? Icons.favorite
                                              : Icons.favorite_border,
                                          color: isFav ? accent : muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: ClickableArtistText(
                                    track.artist,
                                    style: MonolithTheme.monoStyle(
                                      isDark: isDark,
                                      fontSize: isCompact ? 13 : 14,
                                      color: muted,
                                    ),
                                  ),
                                ),
                                if (!isCompact) ...[
                                  const SizedBox(height: 18),
                                  _MonolithInlineLiveLyrics(
                                    isDark: isDark,
                                    muted: muted,
                                    onTap: () => setState(() {
                                      _sidePane = _sidePane == 'lyrics'
                                          ? null
                                          : 'lyrics';
                                    }),
                                  ),
                                  const SizedBox(height: 18),
                                ] else
                                  const SizedBox(height: 18),
                                ValueListenableBuilder<Duration>(
                                  valueListenable: player.positionNotifier,
                                  builder: (_, pos, __) {
                                    final totalMs =
                                        snap.duration.inMilliseconds;
                                    final frac = totalMs > 0
                                        ? (pos.inMilliseconds / totalMs)
                                            .clamp(0.0, 1.0)
                                        : 0.0;
                                    return Row(
                                      children: [
                                        Text(
                                          _fmt(pos),
                                          style: MonolithTheme.monoStyle(
                                            isDark: isDark,
                                            fontSize: 11.5,
                                            color: muted,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: DeviceSpec.isTv
                                              ? _TvMonolithSeekBar(
                                                  fraction: frac,
                                                  position: pos,
                                                  duration: snap.duration,
                                                  accent: accent,
                                                  borderCol: borderCol,
                                                  isDark: isDark,
                                                  onSeek: totalMs > 0
                                                      ? (d) => player.seekTo(d)
                                                      : null,
                                                )
                                              : _monolithSegmentedBar(
                                                  fraction: frac,
                                                  accent: accent,
                                                  borderCol: borderCol,
                                                  height: 14,
                                                  onSeek: totalMs > 0
                                                      ? (p) => player.seekTo(
                                                          Duration(
                                                            milliseconds: (p *
                                                                    totalMs)
                                                                .round(),
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          _fmtRemaining(pos, snap.duration),
                                          style: MonolithTheme.monoStyle(
                                            isDark: isDark,
                                            fontSize: 11.5,
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                SizedBox(height: isCompact ? 18 : 28),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Selector<AudioPlayerService, bool>(
                                      selector: (_, p) => p.shuffleEnabled,
                                      builder: (_, shuffle, __) => TvFocusable(
                                        showBorder: false,
                                        onActivate: player.toggleShuffle,
                                        child: IconButton(
                                          tooltip: 'Shuffle',
                                          onPressed: player.toggleShuffle,
                                          icon: Icon(
                                            Icons.shuffle,
                                            size: isCompact ? 18 : 21,
                                            color: shuffle ? accent : muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    TvFocusable(
                                      showBorder: false,
                                      onActivate: player.previousTrack,
                                      child: IconButton(
                                        onPressed: player.previousTrack,
                                        icon: Icon(Icons.skip_previous,
                                            size: isCompact ? 32 : 38, color: fg),
                                      ),
                                    ),
                                    const SizedBox(width: 18),
                                    TvFocusable(
                                      showBorder: false,
                                      autofocus: true,
                                      onActivate: player.togglePlayPause,
                                      child: IconButton(
                                        onPressed: player.togglePlayPause,
                                        icon: snap.isBuffering
                                            ? SizedBox(
                                                width: 32,
                                                height: 32,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2.5,
                                                  color: fg,
                                                ),
                                              )
                                            : Icon(
                                                snap.isPlaying
                                                    ? Icons.pause
                                                    : Icons.play_arrow,
                                                size: isCompact ? 42 : 50,
                                                color: fg,
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 18),
                                    TvFocusable(
                                      showBorder: false,
                                      onActivate: player.nextTrack,
                                      child: IconButton(
                                        onPressed: player.nextTrack,
                                        icon: Icon(Icons.skip_next,
                                            size: isCompact ? 32 : 38, color: fg),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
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
                                                ? Icons.repeat_one
                                                : Icons.repeat,
                                            size: isCompact ? 18 : 21,
                                            color: loop != LoopMode.off
                                                ? accent
                                                : muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: isCompact ? 12 : 22),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    TvFocusable(
                                      showBorder: false,
                                      radius: 0,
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
                                        icon: Icon(
                                          Icons.chat_bubble_outline,
                                          size: 20,
                                          color: _sidePane == 'lyrics'
                                              ? accent
                                              : muted,
                                        ),
                                      ),
                                    ),
                                    if (!DeviceSpec.isTv) ...[
                                      const SizedBox(width: 24),
                                      TvFocusable(
                                        showBorder: false,
                                        onActivate: kIsWeb
                                            ? () => WebPipService.toggle(player)
                                            : () => context
                                                .read<DesktopTrayService>()
                                                .enterMiniPlayer(),
                                        child: IconButton(
                                          tooltip: kIsWeb
                                              ? 'Picture-in-Picture'
                                              : 'Miniplayer',
                                          onPressed: kIsWeb
                                              ? () => WebPipService.toggle(player)
                                              : () => context
                                                  .read<DesktopTrayService>()
                                                  .enterMiniPlayer(),
                                          icon: Icon(
                                            Icons.picture_in_picture_alt,
                                            size: 20,
                                            color: muted,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 24),
                                    TvFocusable(
                                      showBorder: false,
                                      radius: 0,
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
                                        icon: Icon(
                                          Icons.queue_music,
                                          size: 21,
                                          color: _sidePane == 'queue'
                                              ? accent
                                              : muted,
                                        ),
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
                                  SizedBox(
                                    width: compactArt,
                                    height: compactArt,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                            color: borderCol, width: 1),
                                        color: MonolithTheme.surfaceRaised(
                                            isDark),
                                      ),
                                      child: AnimatedArtworkScope(
                                        track: track,
                                        enabled: settings.animatedCoverArt,
                                        isPlaying: snap.isPlaying,
                                        builder: (context, videoCtrl) => Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            _monolithArt(track.displayImage,
                                                compactArt, isDark),
                                            AnimatedArtworkSurface(
                                              controller: videoCtrl,
                                              borderRadius: BorderRadius.zero,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      _MonolithCodecBadge(
                                        track: track,
                                        accent: accent,
                                        isDark: isDark,
                                      ),
                                      _MonolithAddonBadge(
                                        track: track,
                                        isDark: isDark,
                                      ),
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
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    artWidget,
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        _MonolithCodecBadge(
                                          track: track,
                                          accent: accent,
                                          isDark: isDark,
                                        ),
                                        _MonolithAddonBadge(
                                          track: track,
                                          isDark: isDark,
                                        ),
                                      ],
                                    ),
                                    if (nextTrack != null) ...[
                                      const SizedBox(height: 6),
                                      SizedBox(
                                        width: artSize,
                                        child: Text(
                                          'Next: ${nextTrack.artist} - ${nextTrack.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: MonolithTheme.monoStyle(
                                            isDark: isDark,
                                            fontSize: 11,
                                            color: muted,
                                          ),
                                        ),
                                      ),
                                    ],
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
                            final maxW =
                                (screenW * 0.70).clamp(280.0, screenW);
                            setState(() {
                              _paneWidth =
                                  (_paneWidth - d.delta.dx).clamp(260.0, maxW);
                            });
                          },
                          child: Container(
                            width: 6,
                            alignment: Alignment.center,
                            child: Container(width: 1, color: borderCol),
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
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                border: Border(
                                    bottom: BorderSide(
                                        color: borderCol, width: 1)),
                              ),
                              child: Row(
                                children: [
                                  if (!DeviceSpec.isTv) ...[
                                    _PaneSwitchTab(
                                      label: 'QUEUE',
                                      active: _sidePane == 'queue',
                                      accent: accent,
                                      isDark: isDark,
                                      onTap: () =>
                                          setState(() => _sidePane = 'queue'),
                                    ),
                                    _PaneSwitchTab(
                                      label: 'LYRICS',
                                      active: _sidePane == 'lyrics',
                                      accent: accent,
                                      isDark: isDark,
                                      onTap: () =>
                                          setState(() => _sidePane = 'lyrics'),
                                    ),
                                  ] else
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                      child: Text(
                                        _sidePane == 'queue'
                                            ? 'QUEUE'
                                            : 'LYRICS',
                                        style: MonolithTheme.monoStyle(
                                          isDark: isDark,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.2,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                  const Spacer(),
                                  if (_sidePane == 'queue')
                                    TvFocusable(
                                      showBorder: false,
                                      radius: 0,
                                      onActivate: player.clearQueueKeepCurrent,
                                      child: TextButton(
                                        onPressed: player.clearQueueKeepCurrent,
                                        child: Text(
                                          'CLEAR',
                                          style: MonolithTheme.monoStyle(
                                            isDark: isDark,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.0,
                                            color: accent,
                                          ),
                                        ),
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
                                      icon: Icon(Icons.close,
                                          size: 18, color: muted),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: _sidePane == 'queue'
                                  ? Column(
                                      children: [
                                        const Expanded(child: QueueList()),
                                        Container(
                                          decoration: BoxDecoration(
                                            border: Border(
                                              top: BorderSide(
                                                  color: borderCol, width: 1),
                                            ),
                                          ),
                                          padding: const EdgeInsets.fromLTRB(
                                              14, 6, 10, 6),
                                          child: const QueueControls(),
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

class _MonolithInlineLiveLyrics extends StatelessWidget {
  final bool isDark;
  final Color muted;
  final VoidCallback onTap;

  const _MonolithInlineLiveLyrics({
    required this.isDark,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final snap = context.select<AudioPlayerService,
        ({List<LyricLine> lyrics, int activeIdx})>(
      (p) => (lyrics: p.lyrics, activeIdx: p.currentLyricIndex),
    );
    final lines = snap.lyrics;
    if (lines.isEmpty) {
      return const SizedBox(height: 54);
    }

    final idx = snap.activeIdx.clamp(0, lines.length - 1);
    final curLine = lines[idx];
    final prevText = idx > 0 ? lines[idx - 1].text.trim() : '';
    final curText = curLine.text.trim();
    final nextText = idx + 1 < lines.length ? lines[idx + 1].text.trim() : '';
    final fg = isDark ? Colors.white : Colors.black;
    final wordSync =
        context.select<SettingsService, bool>((s) => s.wordSyncedLyrics);
    final player = context.read<AudioPlayerService>();

    final activeStyle = MonolithTheme.displayStyle(
      isDark: isDark,
      fontSize: 17,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.2,
      color: fg,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 76,
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              prevText.isEmpty ? ' ' : prevText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: MonolithTheme.monoStyle(
                isDark: isDark,
                fontSize: 13,
                color: muted.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 4),
            if (wordSync && curLine.hasWordSync)
              ValueListenableBuilder<Duration>(
                valueListenable: player.positionNotifier,
                builder: (_, __, ___) {
                  final pos = player.effectiveLyricPosition;
                  return Text.rich(
                    TextSpan(
                      children: [
                        for (final w in curLine.words)
                          TextSpan(
                            text: w.text,
                            style: activeStyle.copyWith(
                              color: pos >= w.start
                                  ? fg
                                  : fg.withValues(alpha: 0.38),
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  );
                },
              )
            else
              Text(
                curText.isEmpty ? '•••' : curText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: activeStyle,
              ),
            const SizedBox(height: 4),
            Text(
              nextText.isEmpty ? ' ' : nextText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: MonolithTheme.monoStyle(
                isDark: isDark,
                fontSize: 13,
                color: muted.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SquareOutlineBtn extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color borderCol;
  final Color fg;
  final VoidCallback onTap;

  const _SquareOutlineBtn({
    required this.icon,
    this.size = 38,
    required this.borderCol,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          border: Border.all(color: borderCol, width: 1),
        ),
        child: Icon(icon, color: fg, size: size * 0.54),
      ),
    );
  }
}

class _MonolithPlayerMenuButton extends StatelessWidget {
  final Track track;
  final AudioPlayerService player;
  final Color color;

  const _MonolithPlayerMenuButton({
    required this.track,
    required this.player,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_horiz, color: color),
      onSelected: (value) {
        switch (value) {
          case 'artist':
            openArtistForTrack(context, track);
            break;
          case 'album':
            openAlbumForTrack(context, track);
            break;
          case 'download':
            downloadTrackWithFeedback(context, track);
            break;
          case 'library':
            showAddTracksToLibrarySheet(context, [track]);
            break;
          case 'radio':
            toggleRadio(context, player, track);
            break;
          case 'stats':
            showAudioStatsDialog(context);
            break;
          case 'share':
            shareCurrentTrack(context, track);
            break;
          case 'cast':
            openCastOutputSwitcher(context);
            break;
          case 'sleep_timer':
            showSleepTimerSheet(context);
            break;
          case 'binaural':
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HrirSettingsPage()),
            );
            break;
        }
      },
      itemBuilder: (ctx) {
        final s = AppStrings.of(ctx);
        final radioActive = player.radioSeed != null;
        return [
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
          PopupMenuItem(
            value: 'library',
            child: Row(
              children: [
                const Icon(Icons.library_add_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.addToLibrary),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'sleep_timer',
            child: Row(
              children: [
                const Icon(Icons.bedtime_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.sleepTimer),
              ],
            ),
          ),
          if (canDownloadTrack(ctx, track))
            PopupMenuItem(
              value: 'download',
              child: Row(
                children: [
                  const Icon(Icons.download_outlined, size: 18),
                  const SizedBox(width: 10),
                  Text(s.downloadLabel),
                ],
              ),
            ),
          if (!kIsWeb)
            PopupMenuItem(
              value: 'radio',
              child: Row(
                children: [
                  Icon(
                    Icons.radio,
                    size: 18,
                    color: radioActive
                        ? Theme.of(ctx).colorScheme.primary
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Text(radioActive ? s.stopRadio : s.startRadio),
                ],
              ),
            ),
          PopupMenuItem(
            value: 'stats',
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18),
                const SizedBox(width: 10),
                Text(s.audioStats),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'cast',
            child: Row(
              children: [
                const Icon(Icons.speaker_outlined, size: 18),
                const SizedBox(width: 10),
                Text(s.audioOutput),
              ],
            ),
          ),
          if (!kIsWeb)
            const PopupMenuItem(
              value: 'binaural',
              child: Row(
                children: [
                  Icon(Icons.surround_sound_outlined, size: 18),
                  SizedBox(width: 10),
                  Text('Immersive 3D Audio'),
                ],
              ),
            ),
        ];
      },
    );
  }
}

class _PaneSwitchTab extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final bool isDark;
  final VoidCallback onTap;

  const _PaneSwitchTab({
    required this.label,
    required this.active,
    required this.accent,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          border: active
              ? Border(bottom: BorderSide(color: accent, width: 2))
              : null,
        ),
        child: Text(
          label,
          style: MonolithTheme.monoStyle(
            isDark: isDark,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: active ? accent : MonolithTheme.mutedText(isDark),
          ),
        ),
      ),
    );
  }
}
