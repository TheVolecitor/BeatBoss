import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../player/desktop_fullscreen_player.dart';
import '../shared/tv_focus_style.dart';
import '../shared/universal_image.dart';
import 'tv_theme.dart';

/// Right-hand side mini-player sidebar used inside the real [AppShell]
/// when `DeviceSpec.isTv` is true (replaces the bottom [PlayerBar]).
class TvMiniPlayerSidebar extends StatefulWidget {
  final FocusNode? fullscreenBtnFocus;

  const TvMiniPlayerSidebar({
    super.key,
    this.fullscreenBtnFocus,
  });

  @override
  State<TvMiniPlayerSidebar> createState() => _TvMiniPlayerSidebarState();
}

class _TvMiniPlayerSidebarState extends State<TvMiniPlayerSidebar> {
  final FocusNode _localFullscreenFocus =
      FocusNode(debugLabel: TvFocusable.focusDebugLabel);
  final FocusNode _prevFocus =
      FocusNode(debugLabel: TvFocusable.focusDebugLabel);
  final FocusNode _playPauseFocus =
      FocusNode(debugLabel: TvFocusable.focusDebugLabel);
  final FocusNode _nextFocus =
      FocusNode(debugLabel: TvFocusable.focusDebugLabel);

  FocusNode get _fsFocus => widget.fullscreenBtnFocus ?? _localFullscreenFocus;

  @override
  void dispose() {
    _localFullscreenFocus.dispose();
    _prevFocus.dispose();
    _playPauseFocus.dispose();
    _nextFocus.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _openFullscreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const DesktopFullscreenPlayer(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final player = context.watch<AudioPlayerService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final isMonolith = style == AppUiStyle.monolith;
    final isLiquid = style == AppUiStyle.liquid;
    final isMornye = style == AppUiStyle.mornye;
    final isAurora = style == AppUiStyle.aurora;
    final accent = Theme.of(context).colorScheme.primary;
    final sidebarBg = AppTheme.sidebarBackground(isDark, style);

    final track = player.currentTrack;
    final fg = isDark ? Colors.white : Colors.black87;
    final muted = isMonolith
        ? MonolithTheme.mutedText(isDark)
        : (isDark ? Colors.white60 : Colors.black54);
    final coverR = TvTheme.coverRadius(style);
    final btnR = isMonolith ? 0.0 : (isAurora || isLiquid ? 14.0 : 12.0);
    final barR = isMonolith ? 0.0 : 3.0;

    final dur = player.duration;
    final pos = player.position;
    final progress = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final media = MediaQuery.sizeOf(context);
    final isCompactTv = media.width < 1150 || media.height < 640;
    final sidebarWidth = isCompactTv ? 208.0 : 256.0;
    final content = Actions(
      actions: <Type, Action<Intent>>{
        DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
          onInvoke: (intent) {
            final primary = FocusManager.instance.primaryFocus;
            final dir = intent.direction;
            final hasTrack = player.currentTrack != null;
            if (primary == _fsFocus) {
              if (dir == TraversalDirection.down && hasTrack) {
                _playPauseFocus.requestFocus();
                return null;
              }
              if (dir == TraversalDirection.left) {
                FocusScope.of(context)
                    .focusInDirection(TraversalDirection.left);
                return null;
              }
              if (dir == TraversalDirection.up) {
                FocusScope.of(context).focusInDirection(TraversalDirection.up);
                return null;
              }
              return null;
            }
            if (primary == _prevFocus ||
                primary == _playPauseFocus ||
                primary == _nextFocus) {
              if (dir == TraversalDirection.up) {
                _fsFocus.requestFocus();
                return null;
              }
              if (dir == TraversalDirection.left) {
                if (primary == _nextFocus) {
                  _playPauseFocus.requestFocus();
                } else if (primary == _playPauseFocus) {
                  _prevFocus.requestFocus();
                } else {
                  FocusScope.of(context)
                      .focusInDirection(TraversalDirection.left);
                }
                return null;
              }
              if (dir == TraversalDirection.right) {
                if (primary == _prevFocus) {
                  _playPauseFocus.requestFocus();
                } else if (primary == _playPauseFocus) {
                  _nextFocus.requestFocus();
                }
                return null;
              }
              return null;
            }
            primary?.focusInDirection(dir);
            return null;
          },
        ),
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tight = isCompactTv ||
              (constraints.hasBoundedHeight && constraints.maxHeight < 420);
          final gap = tight ? 8.0 : 14.0;
          final btnH = tight ? 38.0 : 44.0;
          final iconSz = tight ? 24.0 : 28.0;

          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: constraints.hasBoundedHeight
                ? MainAxisSize.max
                : MainAxisSize.min,
            children: [
              // Fullscreen button at the top of the sidebar.
              TvFocusable(
                focusNode: _fsFocus,
                radius: btnR,
                onActivate: () => _openFullscreen(context),
                child: ExcludeFocus(
                  child: FilledButton.tonalIcon(
                    onPressed: () => _openFullscreen(context),
                    icon: const Icon(Icons.fullscreen_rounded, size: 18),
                    label: Text(
                      TvTheme.label('Fullscreen', style),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TvTheme.bodyStyle(
                        style: style,
                        isDark: isDark,
                        size: tight ? 12.5 : 13.5,
                        weight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: Size.fromHeight(btnH),
                      backgroundColor: isMonolith
                          ? Colors.transparent
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.09)
                              : Colors.black.withValues(alpha: 0.07)),
                      foregroundColor: fg,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      side: isMonolith
                          ? BorderSide(color: MonolithTheme.border(isDark))
                          : (isMornye
                              ? BorderSide(
                                  color: MornyeTheme.hairlineBorder(isDark),
                                  width: 0.7,
                                )
                              : null),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(btnR),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: gap),
              if (track == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.music_note_rounded,
                          size: 42, color: accent.withValues(alpha: 0.45)),
                      const SizedBox(height: 10),
                      Text(
                        TvTheme.label('Nothing Playing', style),
                        textAlign: TextAlign.center,
                        style: TvTheme.bodyStyle(
                          style: style,
                          isDark: isDark,
                          size: 15,
                          weight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Pick a song to start listening.',
                        textAlign: TextAlign.center,
                        style: TvTheme.mutedStyle(
                            style: style, isDark: isDark, size: 12),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  children: [
                    Text(
                      TvTheme.label(
                        player.isPlaying ? 'NOW PLAYING' : 'PAUSED',
                        style,
                      ),
                      style: TvTheme.bodyStyle(
                        style: style,
                        isDark: isDark,
                        size: 11,
                        weight: FontWeight.w800,
                        color: accent,
                      ).copyWith(letterSpacing: 1.2),
                    ),
                    const Spacer(),
                    if (player.qualityLabel != null)
                      Builder(
                        builder: (_) {
                          final isHiRes = player.qualityLabel!
                                  .toLowerCase()
                                  .contains('hi-res') ||
                              player.qualityLabel!
                                  .toLowerCase()
                                  .contains('hires') ||
                              player.qualityLabel!
                                  .toLowerCase()
                                  .contains('flac') ||
                              player.qualityLabel!.toLowerCase().contains('24');
                          final badgeColor =
                              isHiRes ? const Color(0xFFFFC107) : accent;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.16),
                              borderRadius:
                                  BorderRadius.circular(isMonolith ? 0 : 5),
                              border: isMonolith
                                  ? Border.all(
                                      color: badgeColor.withValues(alpha: 0.65),
                                      width: 0.8)
                                  : null,
                            ),
                            child: Text(
                              player.qualityLabel!.toUpperCase(),
                              style: TvTheme.bodyStyle(
                                style: style,
                                isDark: isDark,
                                size: 9.5,
                                weight: FontWeight.w800,
                                color: badgeColor,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                SizedBox(height: tight ? 6 : 10),
                if (constraints.hasBoundedHeight)
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(coverR),
                          child: (track.albumCover != null &&
                                  track.albumCover!.isNotEmpty)
                              ? AppArtworkImage(
                                  imageUrl: track.albumCover!,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  color: accent.withValues(alpha: 0.14),
                                  child: Icon(Icons.music_note_rounded,
                                      size: 48, color: accent),
                                ),
                        ),
                      ),
                    ),
                  )
                else
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(coverR),
                      child: (track.albumCover != null &&
                              track.albumCover!.isNotEmpty)
                          ? AppArtworkImage(
                              imageUrl: track.albumCover!,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              color: accent.withValues(alpha: 0.14),
                              child: Icon(Icons.music_note_rounded,
                                  size: 48, color: accent),
                            ),
                    ),
                  ),
                SizedBox(height: tight ? 8 : 12),
                Text(
                  TvTheme.label(track.title, style),
                  maxLines: tight ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TvTheme.bodyStyle(
                    style: style,
                    isDark: isDark,
                    size: tight ? 15.0 : 16.5,
                    weight: FontWeight.w800,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TvTheme.mutedStyle(
                      style: style, isDark: isDark, size: tight ? 12.0 : 13.0),
                ),
                SizedBox(height: gap),
                ClipRRect(
                  borderRadius: BorderRadius.circular(barR),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _fmt(pos),
                      style: TvTheme.mutedStyle(
                          style: style, isDark: isDark, size: 11.0),
                    ),
                    Text(
                      _fmt(dur),
                      style: TvTheme.mutedStyle(
                          style: style, isDark: isDark, size: 11.0),
                    ),
                  ],
                ),
                SizedBox(height: gap),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TvFocusable(
                      focusNode: _prevFocus,
                      radius: 22,
                      showBorder: false,
                      onActivate: player.previousTrack,
                      child: ExcludeFocus(
                        child: IconButton(
                          iconSize: iconSz,
                          padding: EdgeInsets.all(tight ? 6 : 8),
                          constraints: const BoxConstraints(),
                          icon: Icon(TvTheme.prevIcon(style), color: fg),
                          onPressed: player.previousTrack,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TvFocusable(
                      focusNode: _playPauseFocus,
                      radius: isMonolith ? 0 : 28,
                      showBorder: false,
                      onActivate: player.togglePlayPause,
                      child: ExcludeFocus(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: isMonolith
                                ? Colors.white
                                : (isDark ? Colors.black : Colors.white),
                            elevation: 0,
                            shape: isMonolith
                                ? const RoundedRectangleBorder()
                                : const CircleBorder(),
                            padding: EdgeInsets.all(tight ? 10 : 14),
                            minimumSize: Size.zero,
                          ),
                          onPressed: player.togglePlayPause,
                          child: Icon(
                            TvTheme.playIcon(style, player.isPlaying),
                            size: iconSz,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TvFocusable(
                      focusNode: _nextFocus,
                      radius: 22,
                      showBorder: false,
                      onActivate: player.nextTrack,
                      child: ExcludeFocus(
                        child: IconButton(
                          iconSize: iconSz,
                          padding: EdgeInsets.all(tight ? 6 : 8),
                          constraints: const BoxConstraints(),
                          icon: Icon(TvTheme.nextIcon(style), color: fg),
                          onPressed: player.nextTrack,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );

          return constraints.hasBoundedHeight
              ? content
              : SingleChildScrollView(child: content);
        },
      ),
    );

    final pad = isCompactTv
        ? const EdgeInsets.fromLTRB(12, 12, 12, 14)
        : const EdgeInsets.fromLTRB(18, 18, 18, 20);

    if (isLiquid) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, 4, 12, 12),
        child: LiquidGlassTheme.glassSurface(
          width: sidebarWidth,
          radius: LiquidGlassTheme.radiusLarge,
          padding: pad,
          child: content,
        ),
      );
    }

    if (isAurora) {
      return Container(
        width: sidebarWidth,
        margin: const EdgeInsets.fromLTRB(0, 4, 12, 12),
        padding: pad,
        decoration: BoxDecoration(
          color: sidebarBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color:
                (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
            width: 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    return Container(
      width: sidebarWidth,
      margin: const EdgeInsets.fromLTRB(0, 4, 12, 12),
      decoration: BoxDecoration(
        color: isMornye ? MornyeTheme.glassFill(isDark) : sidebarBg,
        borderRadius: BorderRadius.circular(
          isMonolith ? 0 : (isMornye ? 16 : 14),
        ),
        border: Border.all(
          color: isMonolith
              ? MonolithTheme.border(isDark)
              : (isMornye
                  ? MornyeTheme.hairlineBorder(isDark)
                  : (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.10)),
          width: isMornye ? 0.8 : 1.0,
        ),
      ),
      padding: pad,
      child: content,
    );
  }
}
