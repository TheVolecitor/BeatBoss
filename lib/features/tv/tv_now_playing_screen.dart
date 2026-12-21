import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../shared/tv_focus_style.dart';
import '../shared/universal_image.dart';
import 'tv_theme.dart';

/// Complete 16:9 widescreen 10-foot Now Playing screen for TV:
/// - Left: large cover art, metadata, quality badge, D-pad seekbar (±10s),
///   full transport controls, Favourite / Radio / Lyrics-vs-Queue toggle.
/// - Right: auto-scrolling synced lyrics OR interactive Up Next queue.
class TvNowPlayingScreen extends StatefulWidget {
  final VoidCallback onBack;

  const TvNowPlayingScreen({super.key, required this.onBack});

  @override
  State<TvNowPlayingScreen> createState() => _TvNowPlayingScreenState();
}

class _TvNowPlayingScreenState extends State<TvNowPlayingScreen> {
  final ScrollController _lyricsScroll = ScrollController();
  bool _showQueue = false;
  int _lastScrolledLyricIdx = -1;
  bool _seekFocused = false;

  @override
  void dispose() {
    _lyricsScroll.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _scrollToLyric(int activeIdx) {
    if (activeIdx < 0 || activeIdx == _lastScrolledLyricIdx || _showQueue) {
      return;
    }
    _lastScrolledLyricIdx = activeIdx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_lyricsScroll.hasClients) return;
      final target = (activeIdx * 58.0 - 140.0)
          .clamp(0.0, _lyricsScroll.position.maxScrollExtent);
      _lyricsScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _showLyricsProviderPicker(
    BuildContext context,
    AudioPlayerService player,
  ) async {
    final addonService = context.read<AddonService>();
    final providers = addonService.installedAddons
        .where((a) => addonService.isAddonEnabled(a.id) && a.supportsLyrics)
        .toList();
    final current = player.preferredLyricsAddonId;

    final chosen = await showDialog<String?>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Lyrics Provider'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Row(
              children: [
                Icon(
                  current == null
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 20,
                ),
                const SizedBox(width: 12),
                const Text('Auto (Default)'),
              ],
            ),
          ),
          for (final p in providers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p.id),
              child: Row(
                children: [
                  Icon(
                    current == p.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(addonService.displayNameFor(p))),
                ],
              ),
            ),
        ],
      ),
    );

    if (chosen == null || !mounted) return;
    await player.reloadLyricsWithProvider(chosen.isEmpty ? null : chosen);
  }

  String _nextScriptMode(String current) => switch (current) {
        'original' => 'romanised',
        'romanised' => 'devanagari',
        _ => 'original',
      };

  String _scriptLabel(String mode) => switch (mode) {
        'romanised' => 'ROM',
        'devanagari' => 'DEV',
        _ => 'ORIG',
      };

  @override
  Widget build(BuildContext context) {
    final player = context.watch<AudioPlayerService>();
    final localLib = context.watch<LocalLibraryService>();
    final settings = context.watch<SettingsService>();
    final style = settings.uiStyle;
    final isDark = settings.isDarkMode;
    final accent = Theme.of(context).colorScheme.primary;
    final track = player.currentTrack;

    if (track == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.music_off_rounded, size: 64, color: accent),
            const SizedBox(height: 16),
            Text(
              'Nothing playing right now',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 20),
            TvFocusable(
              autofocus: true,
              radius: TvFocusStyle.radiusFor(style, fallback: 24),
              onActivate: widget.onBack,
              child: FilledButton(
                onPressed: widget.onBack,
                child: const Text('Back to Home'),
              ),
            ),
          ],
        ),
      );
    }

    _scrollToLyric(player.currentLyricIndex);

    final cover = track.albumCover;
    final dur = player.duration;
    final pos = player.position;
    final progress = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final fg = isDark ? Colors.white : Colors.black87;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final isFav = localLib.isFavourite(track.id);
    final radius = TvTheme.cardRadius(style, fallback: 16);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null && cover.isNotEmpty) ...[
          AppArtworkImage(imageUrl: cover, fit: BoxFit.cover),
          BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 55, sigmaY: 55),
            child: Container(
              color: (isDark ? Colors.black : Colors.white)
                  .withValues(alpha: isDark ? 0.72 : 0.80),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(36, 22, 36, 22),
          child: Row(
            children: [
              // Left column: artwork, metadata, D-pad seekbar, transport
              Expanded(
                flex: 5,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TvFocusable(
                          radius: 20,
                          onActivate: widget.onBack,
                          child: IconButton(
                            icon: Icon(TvTheme.backIcon(style)),
                            color: fg,
                            tooltip: 'Back',
                            onPressed: widget.onBack,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (player.qualityLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(
                                style == AppUiStyle.monolith ? 0 : 8,
                              ),
                              border: style == AppUiStyle.monolith
                                  ? Border.all(color: accent)
                                  : null,
                            ),
                            child: Text(
                              player.qualityLabel!.toUpperCase(),
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        if (player.providerAddonName != null) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              player.providerAddonName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: AnimatedScale(
                        scale: player.isPlaying ? 1.0 : 0.94,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            TvTheme.coverRadius(style),
                          ),
                          child: (cover != null && cover.isNotEmpty)
                              ? AppArtworkImage(
                                  imageUrl: cover,
                                  width: 280,
                                  height: 280,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  width: 280,
                                  height: 280,
                                  color: accent.withValues(alpha: 0.16),
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    size: 88,
                                    color: accent,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      TvTheme.label(track.title, style),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TvTheme.displayStyle(
                        style: style,
                        isDark: isDark,
                        size: 28,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        track.artist,
                        if (track.albumTitle != null &&
                            track.albumTitle!.isNotEmpty)
                          track.albumTitle!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, color: muted),
                    ),
                    const SizedBox(height: 18),
                    // Interactive D-pad Seekbar (Left/Right seeks ±10s when focused)
                    Focus(
                      onFocusChange: (f) => setState(() => _seekFocused = f),
                      onKeyEvent: (node, event) {
                        if (event is! KeyDownEvent) {
                          return KeyEventResult.ignored;
                        }
                        if (event.logicalKey ==
                            LogicalKeyboardKey.arrowRight) {
                          player.skipForward(const Duration(seconds: 10));
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                          player.skipBackward(const Duration(seconds: 10));
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                style == AppUiStyle.monolith ? 0 : 4,
                              ),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: _seekFocused ? 10 : 6,
                                backgroundColor:
                                    (isDark ? Colors.white : Colors.black)
                                        .withValues(alpha: 0.16),
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(accent),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_fmt(pos),
                                    style:
                                        TextStyle(color: muted, fontSize: 13)),
                                if (_seekFocused)
                                  Text(
                                    '◄ / ► Seek 10s',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                Text(_fmt(dur),
                                    style:
                                        TextStyle(color: muted, fontSize: 13)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Primary transport row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TvFocusable(
                          radius: 24,
                          showBorder: false,
                          onActivate: player.toggleShuffle,
                          child: IconButton(
                            iconSize: 24,
                            tooltip: 'Shuffle',
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: player.shuffleEnabled ? accent : muted,
                            ),
                            onPressed: player.toggleShuffle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        TvFocusable(
                          radius: 28,
                          showBorder: false,
                          onActivate: player.previousTrack,
                          child: IconButton(
                            iconSize: 36,
                            tooltip: 'Previous',
                            icon: Icon(TvTheme.prevIcon(style), color: fg),
                            onPressed: player.previousTrack,
                          ),
                        ),
                        const SizedBox(width: 14),
                        TvFocusable(
                          autofocus: true,
                          showBorder: false,
                          radius: style == AppUiStyle.monolith ? 0 : 34,
                          onActivate: player.togglePlayPause,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              shape: style == AppUiStyle.monolith
                                  ? const RoundedRectangleBorder()
                                  : const CircleBorder(),
                              padding: const EdgeInsets.all(16),
                            ),
                            onPressed: player.togglePlayPause,
                            child: Icon(
                              TvTheme.playIcon(style, player.isPlaying),
                              size: 36,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        TvFocusable(
                          radius: 28,
                          showBorder: false,
                          onActivate: player.nextTrack,
                          child: IconButton(
                            iconSize: 36,
                            tooltip: 'Next',
                            icon: Icon(TvTheme.nextIcon(style), color: fg),
                            onPressed: player.nextTrack,
                          ),
                        ),
                        const SizedBox(width: 10),
                        TvFocusable(
                          radius: 24,
                          showBorder: false,
                          onActivate: player.toggleLoop,
                          child: IconButton(
                            iconSize: 24,
                            tooltip: 'Loop',
                            icon: Icon(
                              player.loopMode == LoopMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              color: player.loopMode != LoopMode.off
                                  ? accent
                                  : muted,
                            ),
                            onPressed: player.toggleLoop,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // Bottom 3 quick actions: Favourite, Lyrics, Queue only.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TvFocusable(
                          radius: 22,
                          showBorder: false,
                          onActivate: () => localLib.toggleFavourite(track),
                          child: IconButton(
                            tooltip: isFav ? 'Unfavourite' : 'Favourite',
                            icon: Icon(
                              isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFav ? accent : muted,
                            ),
                            onPressed: () => localLib.toggleFavourite(track),
                          ),
                        ),
                        const SizedBox(width: 16),
                        TvFocusable(
                          radius: 22,
                          showBorder: false,
                          onActivate: () => setState(() => _showQueue = false),
                          child: IconButton(
                            tooltip: 'Lyrics',
                            icon: Icon(
                              Icons.lyrics_rounded,
                              color: !_showQueue ? accent : muted,
                            ),
                            onPressed: () => setState(() => _showQueue = false),
                          ),
                        ),
                        const SizedBox(width: 16),
                        TvFocusable(
                          radius: 22,
                          showBorder: false,
                          onActivate: () => setState(() => _showQueue = true),
                          child: IconButton(
                            tooltip: 'Queue',
                            icon: Icon(
                              Icons.queue_music_rounded,
                              color: _showQueue ? accent : muted,
                            ),
                            onPressed: () => setState(() => _showQueue = true),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 36),
              // Right column: direct Lyrics (with options, minus sharing) or Queue
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_showQueue)
                      Row(
                        children: [
                          Text(
                            TvTheme.label('Lyrics', style),
                            style: TvTheme.bodyStyle(
                              style: style,
                              isDark: isDark,
                              size: 16,
                              weight: FontWeight.w800,
                              color: fg,
                            ),
                          ),
                          const Spacer(),
                          // Lyrics timing offset controls
                          IconButton(
                            tooltip: 'Lyrics -0.5s',
                            iconSize: 18,
                            icon: Icon(Icons.remove_rounded, color: muted),
                            onPressed: () => player.adjustLyricsOffset(-500),
                          ),
                          TextButton(
                            onPressed: player.resetLyricsOffset,
                            child: Text(
                              '${(player.lyricsOffsetMs / 1000).toStringAsFixed(1)}s',
                              style: TextStyle(
                                fontSize: 12,
                                color: player.lyricsOffsetMs == 0
                                    ? muted
                                    : accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Lyrics +0.5s',
                            iconSize: 18,
                            icon: Icon(Icons.add_rounded, color: muted),
                            onPressed: () => player.adjustLyricsOffset(500),
                          ),
                          const SizedBox(width: 6),
                          // Script mode toggle
                          TextButton(
                            onPressed: () => settings.setLyricsScriptMode(
                              _nextScriptMode(settings.lyricsScriptMode),
                            ),
                            child: Text(
                              _scriptLabel(settings.lyricsScriptMode),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: settings.lyricsScriptMode == 'original'
                                    ? muted
                                    : accent,
                              ),
                            ),
                          ),
                          // Provider picker
                          IconButton(
                            tooltip: 'Lyrics Provider',
                            iconSize: 20,
                            icon: Icon(Icons.tune_rounded, color: muted),
                            onPressed: () =>
                                _showLyricsProviderPicker(context, player),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          Text(
                            TvTheme.label(
                              'Up Next (${player.queue.length})',
                              style,
                            ),
                            style: TvTheme.bodyStyle(
                              style: style,
                              isDark: isDark,
                              size: 16,
                              weight: FontWeight.w800,
                              color: fg,
                            ),
                          ),
                          const Spacer(),
                          if (player.queue.length > 1)
                            TextButton(
                              onPressed: player.clearQueueKeepCurrent,
                              child: const Text('Clear Queue'),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.black : Colors.white)
                              .withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(radius),
                          border: style == AppUiStyle.monolith
                              ? Border.all(color: MonolithTheme.border(isDark))
                              : null,
                        ),
                        child: _showQueue
                            ? _TvQueuePane(
                                player: player,
                                style: style,
                                isDark: isDark,
                                accent: accent,
                              )
                            : _TvLyricsPane(
                                player: player,
                                scrollController: _lyricsScroll,
                                isDark: isDark,
                                accent: accent,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TvLyricsPane extends StatelessWidget {
  final AudioPlayerService player;
  final ScrollController scrollController;
  final bool isDark;
  final Color accent;

  const _TvLyricsPane({
    required this.player,
    required this.scrollController,
    required this.isDark,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final lyrics = player.lyrics;
    final activeIdx = player.currentLyricIndex;

    if (player.isFetchingLyrics) {
      return Center(child: CircularProgressIndicator(color: accent));
    }
    if (lyrics.isEmpty) {
      return Center(
        child: Text(
          'No lyrics available',
          style: TextStyle(
            fontSize: 22,
            color: isDark ? Colors.white38 : Colors.black38,
          ),
        ),
      );
    }

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(vertical: 100, horizontal: 28),
      itemCount: lyrics.length,
      itemBuilder: (context, index) {
        final line = lyrics[index];
        final isActive = index == activeIdx;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: TvFocusable(
            radius: 10,
            onActivate: () {
              if (line.timestamp > Duration.zero) {
                player.seekTo(line.timestamp);
              }
            },
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                if (line.timestamp > Duration.zero) {
                  player.seekTo(line.timestamp);
                }
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: TextStyle(
                    fontSize: isActive ? 28 : 20,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                    color: isActive
                        ? (isDark ? Colors.white : Colors.black)
                        : (isDark ? Colors.white38 : Colors.black38),
                    height: 1.25,
                  ),
                  child: Text(line.text),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TvQueuePane extends StatelessWidget {
  final AudioPlayerService player;
  final AppUiStyle style;
  final bool isDark;
  final Color accent;

  const _TvQueuePane({
    required this.player,
    required this.style,
    required this.isDark,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final queue = player.queue;
    if (queue.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty',
          style: TextStyle(
            fontSize: 18,
            color: isDark ? Colors.white38 : Colors.black38,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: queue.length,
      itemBuilder: (context, index) {
        final track = queue[index];
        final isCurrent = index == player.currentIndex;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: TvFocusable(
            radius: style == AppUiStyle.monolith ? 0 : 12,
            onActivate: () => player.playFromQueue(index),
            child: InkWell(
              borderRadius:
                  BorderRadius.circular(style == AppUiStyle.monolith ? 0 : 12),
              onTap: () => player.playFromQueue(index),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? accent.withValues(alpha: 0.16)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(
                    style == AppUiStyle.monolith ? 0 : 12,
                  ),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        style == AppUiStyle.monolith ? 0 : 8,
                      ),
                      child: (track.albumCover != null &&
                              track.albumCover!.isNotEmpty)
                          ? AppArtworkImage(
                              imageUrl: track.albumCover!,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              color: accent.withValues(alpha: 0.14),
                              child: Icon(Icons.music_note_rounded,
                                  color: accent, size: 22),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: isCurrent
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: isCurrent
                                  ? accent
                                  : (isDark ? Colors.white : Colors.black87),
                            ),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isCurrent)
                      Icon(Icons.equalizer_rounded, color: accent, size: 22),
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
