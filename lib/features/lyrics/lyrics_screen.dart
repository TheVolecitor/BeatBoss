import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../player/artwork_theme.dart';
import '../shared/marquee_text.dart';

/// Lyrics Screen - album-themed draggable lyrics card for mobile fullscreen.
class LyricsScreen extends StatelessWidget {
  const LyricsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final player = context.watch<AudioPlayerService>();
    final track = player.currentTrack;
    final isDark = settings.isDarkMode;

    return DraggableScrollableSheet(
      initialChildSize: 1.0,
      minChildSize: 0.4,
      maxChildSize: 1.0,
      snap: true,
      snapSizes: const [0.7, 1.0],
      builder: (context, scrollController) {
        return ArtworkTheme(
          imageUrl: track?.displayImage,
          enabled: settings.useDynamicPlayerColors,
          builder: (context, scheme) => ArtworkGradient(
            scheme: scheme,
            base: isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // Drag handle
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 6),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  // Compact track header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
                    child: Row(
                      children: [
                        if (track != null && track.displayImage.isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedNetworkImage(
                              imageUrl: track.displayImage,
                              width: 42,
                              height: 42,
                              fit: BoxFit.cover,
                              memCacheWidth: 160,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MarqueeText(
                                track?.title ?? 'Lyrics',
                                style: TextStyle(
                                  color: isDark ? Colors.white : Colors.black,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (track != null)
                                MarqueeText(
                                  track.artist,
                                  style: TextStyle(
                                    color: (isDark ? Colors.white : Colors.black)
                                        .withValues(alpha: 0.6),
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.08),
                  ),
                  Expanded(
                    child: LyricsList(
                      scrollController: scrollController,
                      isDark: isDark,
                      showHeader: false,
                    ),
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

class LyricsList extends StatefulWidget {
  final ScrollController? scrollController;
  final bool isDark;
  final bool showHeader;
  final VoidCallback? onClose;

  const LyricsList({
    this.scrollController,
    required this.isDark,
    this.showHeader = true,
    this.onClose,
    super.key,
  });

  @override
  State<LyricsList> createState() => _LyricsListState();
}

class _LyricsListState extends State<LyricsList> {
  late ScrollController _autoScrollController;
  int _prevIndex = -1;
  String? _prevTrackId;
  final Map<int, GlobalKey> _itemKeys = {};
  DateTime? _pauseAutoScrollUntil;

  @override
  void initState() {
    super.initState();
    _autoScrollController = widget.scrollController ?? ScrollController();
  }

  @override
  void dispose() {
    if (widget.scrollController == null) {
      _autoScrollController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<AudioPlayerService>();
    final track = player.currentTrack;

    if (track?.id != _prevTrackId) {
      _prevTrackId = track?.id;
      _itemKeys.clear();
      _prevIndex = -1;
    }

    // Auto-scroll logic (paused briefly if user just scrolled manually)
    if (player.currentLyricIndex != _prevIndex) {
      _prevIndex = player.currentLyricIndex;
      final paused = _pauseAutoScrollUntil != null &&
          DateTime.now().isBefore(_pauseAutoScrollUntil!);
      if (_prevIndex != -1 && !paused) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToIndex(_prevIndex);
        });
      }
    }

    return Column(
      children: [
        // Quick lyrics header
        _LyricsQuickBar(
          isDark: widget.isDark,
          onClose: widget.onClose,
        ),
        Expanded(
          child: NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              _pauseAutoScrollUntil =
                  DateTime.now().add(const Duration(seconds: 3));
              return false;
            },
            child: CustomScrollView(
              controller: _autoScrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
        if (widget.showHeader)
          SliverToBoxAdapter(
            child: Column(
              children: [
                // Handle
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: widget.isDark ? Colors.white30 : Colors.black26,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                // Header
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Text(
                        'Lyrics',
                        style: TextStyle(
                          color: widget.isDark ? Colors.white : Colors.black,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      if (track != null)
                        Expanded(
                          child: Text(
                            track.title,
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color:
                                  widget.isDark ? Colors.white54 : Colors.black45,
                              fontSize: 14,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (player.isFetchingLyrics)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: CircularProgressIndicator(color: AppTheme.primaryGreen),
            ),
          )
        else if (player.lyrics.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                'No lyrics loaded. Play a track to see lyrics.',
                style: TextStyle(
                  color: widget.isDark ? Colors.white54 : Colors.black45,
                  fontSize: 16,
                ),
              ),
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final lyric = player.lyrics[index];
                final isActive = index == player.currentLyricIndex;
                final settings = context.watch<SettingsService>();
                final key = _itemKeys.putIfAbsent(index, () => GlobalKey());

                return _LyricRow(
                  key: key,
                  lyric: lyric,
                  isActive: isActive,
                  isDark: widget.isDark,
                  baseSize: settings.lyricsFontSize,
                  dimOpacity: settings.lyricsDimOpacity,
                  centered: settings.lyricsCentered,
                  wordSyncEnabled: settings.wordSyncedLyrics,
                  effectivePosition: player.effectiveLyricPosition,
                  onTap: () {
                    _pauseAutoScrollUntil = null;
                    player.seekToLyric(index);
                  },
                );
              },
              childCount: player.lyrics.length,
            ),
          ),
        // Fill remaining space to ensure drag works on empty areas
        const SliverFillRemaining(
          hasScrollBody: false,
          child: SizedBox.shrink(),
        ),
        // Add some bottom padding so last lines can center smoothly
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
            ),
          ),
        ),
      ],
    );
  }

  void _scrollToIndex(int index) {
    if (!mounted || !_autoScrollController.hasClients) return;

    final ctx = _itemKeys[index]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.40,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    // Fallback when target row hasn't been laid out yet in SliverList.
    final baseSize = context.read<SettingsService>().lyricsFontSize;
    final approxLineHeight = 28.0 + (baseSize + 2) * 1.4;
    final headerHeight = widget.showHeader ? 90.0 : 0.0;
    final viewportHeight = _autoScrollController.position.viewportDimension;
    var target = headerHeight + (index * approxLineHeight) - viewportHeight * 0.40;
    target = target.clamp(0.0, _autoScrollController.position.maxScrollExtent);

    _autoScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }
}

class _LyricRow extends StatefulWidget {
  final LyricLine lyric;
  final bool isActive;
  final bool isDark;
  final double baseSize;
  final double dimOpacity;
  final bool centered;
  final bool wordSyncEnabled;
  final Duration effectivePosition;
  final VoidCallback onTap;

  const _LyricRow({
    super.key,
    required this.lyric,
    required this.isActive,
    required this.isDark,
    required this.baseSize,
    required this.dimOpacity,
    required this.centered,
    required this.wordSyncEnabled,
    required this.effectivePosition,
    required this.onTap,
  });

  @override
  State<_LyricRow> createState() => _LyricRowState();
}

class _LyricRowState extends State<_LyricRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.isDark ? Colors.white : Colors.black;
    final targetAlpha = widget.isActive
        ? 1.0
        : (_hovered
            ? (widget.dimOpacity + 0.30).clamp(0.42, 0.85)
            : widget.dimOpacity);

    // Keep layout fontSize constant across active/inactive states so lines never
    // suddenly wrap from 1 line to 2 lines; use paint-only AnimatedScale instead.
    final layoutFontSize = widget.baseSize + 2;
    final textStyle = TextStyle(
      color: baseColor.withValues(alpha: targetAlpha),
      fontSize: layoutFontSize,
      fontWeight: widget.isActive ? FontWeight.bold : FontWeight.w600,
      height: 1.4,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
          child: AnimatedScale(
            scale: widget.isActive ? 1.05 : 1.0,
            alignment:
                widget.centered ? Alignment.center : Alignment.centerLeft,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: (widget.wordSyncEnabled &&
                    widget.isActive &&
                    widget.lyric.hasWordSync)
                ? _WordSyncedLine(
                    line: widget.lyric,
                    position: widget.effectivePosition,
                    textAlign:
                        widget.centered ? TextAlign.center : TextAlign.left,
                    style: textStyle,
                    activeColor: baseColor,
                    dimmedColor: baseColor.withValues(alpha: 0.42),
                  )
                : AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    textAlign:
                        widget.centered ? TextAlign.center : TextAlign.left,
                    style: textStyle,
                    child: Text(widget.lyric.text),
                  ),
          ),
        ),
      ),
    );
  }
}

class _LyricsQuickBar extends StatelessWidget {
  final bool isDark;
  final VoidCallback? onClose;

  const _LyricsQuickBar({
    required this.isDark,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final fg = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.72);
    final bg = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 4),
      child: Row(
        children: [
          Text(
            'Lyrics',
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          // Word-sync icon toggle
          Tooltip(
            message: settings.wordSyncedLyrics
                ? 'Word-synced lyrics: On'
                : 'Word-synced lyrics: Off',
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () =>
                  settings.setWordSyncedLyrics(!settings.wordSyncedLyrics),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: settings.wordSyncedLyrics
                      ? AppTheme.primaryGreen.withValues(alpha: 0.18)
                      : bg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.subtitles_rounded,
                  size: 16,
                  color: settings.wordSyncedLyrics
                      ? AppTheme.primaryGreen
                      : fg,
                ),
              ),
            ),
          ),
          if (onClose != null) ...[
            const SizedBox(width: 6),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              color: fg,
              tooltip: 'Close Lyrics (Esc)',
              onPressed: onClose,
            ),
          ],
        ],
      ),
    );
  }
}

class _WordSyncedLine extends StatelessWidget {
  final LyricLine line;
  final Duration position;
  final TextAlign textAlign;
  final TextStyle style;
  final Color activeColor;
  final Color dimmedColor;

  const _WordSyncedLine({
    required this.line,
    required this.position,
    required this.textAlign,
    required this.style,
    required this.activeColor,
    required this.dimmedColor,
  });

  @override
  Widget build(BuildContext context) {
    final posMs = position.inMilliseconds;
    final children = <Widget>[];

    for (final word in line.words) {
      final startMs = word.start.inMilliseconds;
      final endMs = word.end?.inMilliseconds ?? (startMs + 400);

      if (posMs < startMs) {
        children.add(Text(
          word.text,
          style: style.copyWith(color: dimmedColor),
        ));
      } else if (posMs >= endMs || endMs <= startMs) {
        children.add(Text(
          word.text,
          style: style.copyWith(color: activeColor),
        ));
      } else {
        final t = ((posMs - startMs) / (endMs - startMs)).clamp(0.0, 1.0);
        final softEdge = (t + 0.14).clamp(0.0, 1.0);
        children.add(
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: [activeColor, activeColor, dimmedColor, dimmedColor],
              stops: [0.0, t, softEdge, 1.0],
            ).createShader(bounds),
            child: Text(
              word.text,
              style: style.copyWith(color: Colors.white),
            ),
          ),
        );
      }
    }

    return Wrap(
      alignment: textAlign == TextAlign.center
          ? WrapAlignment.center
          : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: children,
    );
  }
}
