import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/desktop_tray_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../shared/marquee_text.dart';

class MiniPlayerView extends StatelessWidget {
  const MiniPlayerView({super.key});

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final tray = context.read<DesktopTrayService>();
    final player = context.read<AudioPlayerService>();
    final s = AppStrings.of(context);
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);
    final closeToTray =
        context.select<SettingsService, bool>((s) => s.closeToTray);

    final snap = context.select<
        AudioPlayerService,
        ({Track? track, bool isPlaying, bool isBuffering, Duration duration})>(
      (p) => (
        track: p.currentTrack,
        isPlaying: p.isPlaying,
        isBuffering: p.isBuffering,
        duration: p.duration,
      ),
    );

    final track = snap.track;
    final bg = AppTheme.cardBackground(isDark, uiStyle);
    final fg = isDark ? Colors.white : Colors.black87;
    final muted = isDark ? Colors.white60 : Colors.black54;

    return Scaffold(
      backgroundColor: bg,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isSquareOrTall = constraints.maxHeight >= 185 ||
              (constraints.maxWidth > 0 &&
                  constraints.maxHeight / constraints.maxWidth > 0.62);

          return Stack(
            children: [
              // Bottom layer: drag to move + double-click anywhere (except controls) to expand
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => tray.startDragging(),
                  onDoubleTap: tray.exitMiniPlayer,
                ),
              ),
              Column(
                children: [
                  Expanded(
                    child: isSquareOrTall
                        ? _buildSquareLayout(
                            context: context,
                            tray: tray,
                            player: player,
                            s: s,
                            track: track,
                            isPlaying: snap.isPlaying,
                            isBuffering: snap.isBuffering,
                            closeToTray: closeToTray,
                            bg: bg,
                            fg: fg,
                            muted: muted,
                          )
                        : _buildCompactBarLayout(
                            context: context,
                            tray: tray,
                            player: player,
                            s: s,
                            track: track,
                            isPlaying: snap.isPlaying,
                            isBuffering: snap.isBuffering,
                            closeToTray: closeToTray,
                            bg: bg,
                            fg: fg,
                            muted: muted,
                          ),
                  ),
                  _buildProgressBar(
                    player: player,
                    duration: snap.duration,
                    isDark: isDark,
                  ),
                ],
              ),
              // Generous 12px left/right edge hitboxes for horizontal window resizing
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 12,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) => tray.startResizingLeft(),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 12,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: (_) => tray.startResizingRight(),
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ColorFiltered(
                        colorFilter: ColorFilter.mode(
                          isDark
                              ? const Color(0xFFC8CDD4).withValues(alpha: 0.42)
                              : Colors.black.withValues(alpha: 0.35),
                          BlendMode.srcIn,
                        ),
                        child: Image.asset(
                          'assets/tray_icon.png',
                          width: 13,
                          height: 13,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'BeatBoss',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFFC8CDD4).withValues(alpha: 0.42)
                              : Colors.black.withValues(alpha: 0.35),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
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
    );
  }

  Widget _buildSquareLayout({
    required BuildContext context,
    required DesktopTrayService tray,
    required AudioPlayerService player,
    required AppStrings s,
    required Track? track,
    required bool isPlaying,
    required bool isBuffering,
    required bool closeToTray,
    required Color bg,
    required Color fg,
    required Color muted,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      child: Column(
        children: [
          Row(
            children: [
              IgnorePointer(
                child: Icon(Icons.drag_indicator_rounded,
                    size: 16, color: muted),
              ),
              const Spacer(),
              _windowActionButtons(
                tray: tray,
                s: s,
                closeToTray: closeToTray,
                muted: muted,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: IgnorePointer(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _buildArt(track, bg),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          IgnorePointer(
            child: Column(
              children: [
                MarqueeText(
                  track?.title ?? 'BeatBoss',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  track?.artist ?? s.nothingPlaying,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _transportControls(
            player: player,
            track: track,
            isPlaying: isPlaying,
            isBuffering: isBuffering,
            fg: fg,
            centered: true,
          ),
        ],
      ),
    );
  }

  Widget _buildCompactBarLayout({
    required BuildContext context,
    required DesktopTrayService tray,
    required AudioPlayerService player,
    required AppStrings s,
    required Track? track,
    required bool isPlaying,
    required bool isBuffering,
    required bool closeToTray,
    required Color bg,
    required Color fg,
    required Color muted,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
      child: Row(
        children: [
          IgnorePointer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 64,
                height: 64,
                child: _buildArt(track, bg),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: IgnorePointer(
                        child: MarqueeText(
                          track?.title ?? 'BeatBoss',
                          style: TextStyle(
                            color: fg,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _windowActionButtons(
                      tray: tray,
                      s: s,
                      closeToTray: closeToTray,
                      muted: muted,
                    ),
                  ],
                ),
                IgnorePointer(
                  child: Text(
                    track?.artist ?? s.nothingPlaying,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 11.5),
                  ),
                ),
                const SizedBox(height: 6),
                _transportControls(
                  player: player,
                  track: track,
                  isPlaying: isPlaying,
                  isBuffering: isBuffering,
                  fg: fg,
                  centered: false,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _windowActionButtons({
    required DesktopTrayService tray,
    required AppStrings s,
    required bool closeToTray,
    required Color muted,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _miniIconButton(
          icon: Icons.open_in_full_rounded,
          color: muted,
          onTap: tray.exitMiniPlayer,
        ),
        const SizedBox(width: 2),
        _miniIconButton(
          icon: Icons.close_rounded,
          color: muted,
          onTap: () {
            if (closeToTray) {
              tray.hideToTray();
            } else {
              tray.quitApp();
            }
          },
        ),
      ],
    );
  }

  Widget _miniIconButton({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 16, color: color),
          ),
        ),
      ),
    );
  }

  Widget _transportControls({
    required AudioPlayerService player,
    required Track? track,
    required bool isPlaying,
    required bool isBuffering,
    required Color fg,
    required bool centered,
  }) {
    return Row(
      mainAxisAlignment:
          centered ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        IconButton(
          icon: Icon(Icons.skip_previous_rounded, size: 22, color: fg),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: track != null ? player.previousTrack : null,
        ),
        const SizedBox(width: 6),
        Builder(
          builder: (context) {
            final uiStyle =
                context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
            final isAurora = uiStyle == AppUiStyle.aurora;
            final isMornye = uiStyle == AppUiStyle.mornye;
            final iconFg = isMornye ? fg : Colors.black;
            return Material(
              color: isMornye
                  ? fg.withValues(alpha: 0.12)
                  : AppTheme.primaryGreen,
              shape: isAurora
                  ? RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))
                  : const CircleBorder(),
              child: InkWell(
                borderRadius:
                    isAurora ? BorderRadius.circular(10) : null,
                customBorder: isAurora ? null : const CircleBorder(),
                onTap: track != null ? player.togglePlayPause : null,
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: isBuffering
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: iconFg,
                          ),
                        )
                      : Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: iconFg,
                          size: 20,
                        ),
                ),
              ),
            );
          },
        ),
        const SizedBox(width: 6),
        IconButton(
          icon: Icon(Icons.skip_next_rounded, size: 22, color: fg),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: track != null ? player.nextTrack : null,
        ),
      ],
    );
  }

  Widget _buildProgressBar({
    required AudioPlayerService player,
    required Duration duration,
    required bool isDark,
  }) {
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionNotifier,
      builder: (context, pos, _) {
        final totalMs = duration.inMilliseconds;
        final progress =
            totalMs > 0 ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
        return LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: totalMs > 0
                ? (details) {
                    final frac =
                        (details.localPosition.dx / constraints.maxWidth)
                            .clamp(0.0, 1.0);
                    player.seekToSlider((frac * 1000).round());
                  }
                : null,
            child: SizedBox(
              height: 8,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.08),
                  valueColor:
                      AlwaysStoppedAnimation<Color>(AppTheme.primaryGreen),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildArt(Track? track, Color bg) {
    if (track != null && track.displayImage.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: track.displayImage,
        fit: BoxFit.cover,
        memCacheWidth: 240,
        errorWidget: (_, __, ___) => _artFallback(bg),
      );
    }
    return _artFallback(bg);
  }

  Widget _artFallback(Color bg) {
    return ColoredBox(
      color: bg,
      child: const Center(
        child: Icon(Icons.music_note_rounded, size: 28, color: Colors.white54),
      ),
    );
  }
}
