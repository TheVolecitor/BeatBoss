import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/lyrics_script_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/utils/device_spec.dart';
import '../player/artwork_theme.dart';
import '../shared/marquee_text.dart';
import '../shared/tv_focus_style.dart';
import '../shared/universal_image.dart';
import 'lyrics_card_sheet.dart';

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
      minChildSize: 0.45,
      maxChildSize: 1.0,
      snap: true,
      snapSizes: const [0.7, 1.0],
        builder: (context, scrollController) {
          return ArtworkTheme(
            imageUrl: track?.displayImage,
            enabled: settings.useDynamicPlayerColors,
            builder: (context, scheme) {
              final uiStyle = settings.uiStyle;
              final topRadius = switch (uiStyle) {
                AppUiStyle.aurora => 28.0,
                AppUiStyle.mornye => 32.0,
                AppUiStyle.liquid => 26.0,
                AppUiStyle.monolith => 0.0,
                AppUiStyle.beatboss => 24.0,
              };
              final topPad = MediaQuery.viewPaddingOf(context).top;
              final content = SafeArea(
                top: false,
                bottom: false,
                child: Column(
                  children: [
                    // Drag handle
                    Container(
                      margin: EdgeInsets.only(
                          top: topPad > 0 ? topPad + 8 : 10, bottom: 6),
                      width: uiStyle == AppUiStyle.mornye ? 36 : 40,
                      height: uiStyle == AppUiStyle.mornye ? 5 : 4,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    // Compact track header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 10, 12),
                      child: Row(
                        children: [
                          if (track != null &&
                              track.displayImage.isNotEmpty) ...[
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  switch (uiStyle) {
                                    AppUiStyle.monolith => 0.0,
                                    AppUiStyle.aurora ||
                                    AppUiStyle.liquid =>
                                      12.0,
                                    AppUiStyle.mornye ||
                                    AppUiStyle.beatboss =>
                                      10.0,
                                  },
                                ),
                                boxShadow: uiStyle == AppUiStyle.monolith
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.28),
                                          blurRadius: 10,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  switch (uiStyle) {
                                    AppUiStyle.monolith => 0.0,
                                    AppUiStyle.aurora ||
                                    AppUiStyle.liquid =>
                                      12.0,
                                    AppUiStyle.mornye ||
                                    AppUiStyle.beatboss =>
                                      10.0,
                                  },
                                ),
                                child: AppArtworkImage(
                                  imageUrl: track.displayImage,
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                  memCacheWidth:
                                      artworkCacheWidth(context, 44),
                                ),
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
                                    fontFamily: uiStyle == AppUiStyle.mornye
                                        ? 'Google Sans Flex'
                                        : null,
                                    color: isDark ? Colors.white : Colors.black,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (track != null)
                                  MarqueeText(
                                    track.artist,
                                    style: TextStyle(
                                      color: (isDark
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.62),
                                      fontSize: 13,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 26,
                              color: (isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.72),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  Divider(
                    height: 1,
                    color: uiStyle == AppUiStyle.mornye
                        ? MornyeTheme.hairlineBorder(isDark)
                        : (isDark ? Colors.white : Colors.black)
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
            );

            if (uiStyle == AppUiStyle.mornye) {
              return ClipRRect(
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(topRadius)),
                child: MornyeTheme.glassBlur(
                  sigma: 32,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                        MornyeTheme.glassFill(isDark),
                      ),
                      borderRadius: BorderRadius.vertical(
                          top: Radius.circular(topRadius)),
                      border: Border(
                        top: BorderSide(
                          color: MornyeTheme.hairlineBorder(isDark),
                          width: 0.6,
                        ),
                      ),
                    ),
                    child: content,
                  ),
                ),
              );
            }

            if (uiStyle == AppUiStyle.monolith) {
              return Material(
                color: MonolithTheme.scaffoldBackground(isDark),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: MonolithTheme.border(isDark),
                        width: 1,
                      ),
                    ),
                  ),
                  child: content,
                ),
              );
            }

            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(topRadius)),
                border: Border(
                  top: BorderSide(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: ArtworkGradient(
                scheme: scheme,
                base:
                    isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(topRadius)),
                child: content,
              ),
            );
          },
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
  ScrollController? _activeScrollController;
  int _prevIndex = -1;
  bool _hasInitialCentered = false;
  int _scrollGen = 0;
  String? _prevTrackId;
  final Map<int, GlobalKey> _itemKeys = {};
  final Set<int> _selectedCardIndices = {};
  DateTime? _pauseAutoScrollUntil;
  String _scriptKey = '';
  List<String>? _scriptLines;
  List<List<String>>? _scriptWords;
  bool _scriptLoading = false;

  void _ensureTransliteration({
    required String trackId,
    required List<LyricLine> lyrics,
    required String mode,
  }) {
    if (mode == 'original' || lyrics.isEmpty) {
      if (_scriptKey.isNotEmpty ||
          _scriptLines != null ||
          _scriptWords != null ||
          _scriptLoading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _scriptKey = '';
            _scriptLines = null;
            _scriptWords = null;
            _scriptLoading = false;
          });
        });
      }
      return;
    }

    final targetKey = '$trackId|$mode|${lyrics.length}|${lyrics.first.text}';
    if (_scriptKey == targetKey) return;
    _scriptKey = targetKey;
    final raw = lyrics.map((l) => l.text).toList(growable: false);
    final hasAnyWordSync = lyrics.any((l) => l.hasWordSync);
    final rawWords = hasAnyWordSync
        ? lyrics
            .map((l) => l.words.map((w) => w.text).toList(growable: false))
            .toList(growable: false)
        : const <List<String>>[];

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scriptKey != targetKey) return;
      setState(() => _scriptLoading = true);
      final svc = LyricsScriptService.instance;
      Future.wait<dynamic>([
        svc.convert(trackId: trackId, rawLines: raw, mode: mode),
        if (hasAnyWordSync)
          svc.convertWordLists(
              trackId: trackId, rawWordLists: rawWords, mode: mode),
      ]).then((results) {
        if (!mounted || _scriptKey != targetKey) return;
        setState(() {
          _scriptLines = results[0] as List<String>;
          _scriptWords =
              hasAnyWordSync ? results[1] as List<List<String>> : null;
          _scriptLoading = false;
        });
        if (_prevIndex >= 0) {
          final paused = _pauseAutoScrollUntil != null &&
              DateTime.now().isBefore(_pauseAutoScrollUntil!);
          if (!paused) {
            final idx = _prevIndex;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToIndex(idx);
            });
          }
        }
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _activeScrollController = widget.scrollController;
  }

  Widget _buildLyricsScrollView(
    ScrollController controller,
    ScrollPhysics physics,
    AudioPlayerService player,
    ({
      double fontSize,
      double dimOpacity,
      bool centered,
      bool wordSync,
      bool dualScript,
    })
        lyricPrefs,
    Track? track,
    double viewportHeight,
  ) {
    _activeScrollController = controller;
    final align = DeviceSpec.isTv ? 0.50 : 0.40;
    final topCenterPad = widget.showHeader
        ? 0.0
        : (viewportHeight * (align - 0.12)).clamp(24.0, 260.0);
    final bottomCenterPad = (viewportHeight * (1.0 - align)).clamp(140.0, 520.0);
    return CustomScrollView(
      controller: controller,
      physics: physics,
      slivers: [
        if (topCenterPad > 0)
          SliverToBoxAdapter(child: SizedBox(height: topCenterPad)),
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
                final key = _itemKeys.putIfAbsent(index, () => GlobalKey());
                final overrideText =
                    (_scriptLines != null && index < _scriptLines!.length)
                        ? _scriptLines![index]
                        : null;
                final overrideWords =
                    (_scriptWords != null && index < _scriptWords!.length)
                        ? _scriptWords![index]
                        : null;

                return RepaintBoundary(
                  child: _LyricRow(
                    key: key,
                    lyric: lyric,
                    displayText: overrideText,
                    displayWords: overrideWords,
                    isActive: isActive,
                    isPlaying: player.isPlaying,
                    isDark: widget.isDark,
                    baseSize: lyricPrefs.fontSize,
                    dimOpacity: lyricPrefs.dimOpacity,
                    centered: lyricPrefs.centered,
                    wordSyncEnabled: lyricPrefs.wordSync,
                    dualScript: lyricPrefs.dualScript,
                    effectivePosition: player.effectiveLyricPosition,
                    isSelected: _selectedCardIndices.contains(index),
                    onLongPress: () {
                      setState(() {
                        if (!_selectedCardIndices.remove(index) &&
                            _selectedCardIndices.length < 6) {
                          _selectedCardIndices.add(index);
                        }
                      });
                    },
                    onTap: () {
                      if (_selectedCardIndices.isNotEmpty) {
                        setState(() {
                          if (!_selectedCardIndices.remove(index) &&
                              _selectedCardIndices.length < 6) {
                            _selectedCardIndices.add(index);
                          }
                        });
                        return;
                      }
                      _pauseAutoScrollUntil = null;
                      player.seekToLyric(index);
                    },
                  ),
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
        // Add proportional bottom padding so even the last lines center smoothly
        SliverToBoxAdapter(child: SizedBox(height: bottomCenterPad)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<AudioPlayerService>();
    final lyricPrefs = context.select<
        SettingsService,
        ({
          double fontSize,
          double dimOpacity,
          bool centered,
          bool wordSync,
          bool dualScript,
        })>(
      (s) => (
        fontSize: s.lyricsFontSize + (DeviceSpec.isTv ? 5.0 : 0.0),
        dimOpacity: s.lyricsDimOpacity,
        centered: s.lyricsCentered,
        wordSync: s.wordSyncedLyrics,
        dualScript: s.lyricsDualScript,
      ),
    );
    final scriptMode =
        context.select<SettingsService, String>((s) => s.lyricsScriptMode);
    final track = player.currentTrack;

    if (track?.id != _prevTrackId) {
      _prevTrackId = track?.id;
      _itemKeys.clear();
      _selectedCardIndices.clear();
      _prevIndex = -1;
      _hasInitialCentered = false;
      _scrollGen++;
    }

    _ensureTransliteration(
      trackId: track?.id.toString() ?? 'unknown',
      lyrics: player.lyrics,
      mode: scriptMode,
    );

    // Auto-scroll logic (paused briefly if user just scrolled manually)
    if (player.lyrics.isNotEmpty &&
        player.currentLyricIndex >= 0 &&
        (player.currentLyricIndex != _prevIndex || !_hasInitialCentered)) {
      final isInitial = !_hasInitialCentered;
      _prevIndex = player.currentLyricIndex;
      _hasInitialCentered = true;
      final paused = _pauseAutoScrollUntil != null &&
          DateTime.now().isBefore(_pauseAutoScrollUntil!);
      if (!paused) {
        final targetIdx = _prevIndex;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToIndex(targetIdx, jumpOnFirstLocate: isInitial);
        });
      }
    }

    void openCardEditor([List<int>? explicitIndices]) {
      if (track == null || player.lyrics.isEmpty) return;
      final int startIdx;
      final int count;
      if (explicitIndices != null && explicitIndices.isNotEmpty) {
        final sorted = List<int>.from(explicitIndices)..sort();
        startIdx = sorted.first;
        count = (sorted.last - sorted.first + 1).clamp(1, 6);
      } else {
        startIdx =
            player.currentLyricIndex >= 0 ? player.currentLyricIndex : 0;
        count = 3.clamp(1, player.lyrics.length - startIdx);
      }
      final allTexts = [
        for (var i = 0; i < player.lyrics.length; i++)
          (_scriptLines != null &&
                  i < _scriptLines!.length &&
                  _scriptLines![i].trim().isNotEmpty)
              ? _scriptLines![i]
              : player.lyrics[i].text,
      ];
      LyricsCardSheet.show(
        context,
        track: track,
        allLyrics: player.lyrics,
        allDisplayTexts: allTexts,
        initialStartIndex: startIdx,
        initialLineCount: count,
      );
    }

    return Stack(
      children: [
        Column(
          children: [
            // Quick lyrics header
            _LyricsQuickBar(
              isDark: widget.isDark,
              onClose: widget.onClose,
              scriptLoading: _scriptLoading,
              onShareCard: (track != null && player.lyrics.isNotEmpty)
                  ? () => openCardEditor(
                        _selectedCardIndices.isNotEmpty
                            ? _selectedCardIndices.toList()
                            : null,
                      )
                  : null,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final viewportH = constraints.maxHeight;
                  return NotificationListener<UserScrollNotification>(
                    onNotification: (notification) {
                      if (notification.direction != ScrollDirection.idle) {
                        _pauseAutoScrollUntil =
                            DateTime.now().add(const Duration(seconds: 3));
                      }
                      return false;
                    },
                    child: widget.scrollController != null
                        ? _buildLyricsScrollView(
                            widget.scrollController!,
                            const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            player,
                            lyricPrefs,
                            track,
                            viewportH,
                          )
                        : SilkyScroll(
                            builder: (context, controller, physics, _) =>
                                _buildLyricsScrollView(
                              controller,
                              AlwaysScrollableScrollPhysics(parent: physics),
                              player,
                              lyricPrefs,
                              track,
                              viewportH,
                            ),
                          ),
                  );
                },
              ),
            ),
          ],
        ),
        if (_selectedCardIndices.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(
                  context.read<SettingsService>().uiStyle == AppUiStyle.monolith
                      ? 0
                      : 20),
              color: widget.isDark
                  ? const Color(0xFF1E2028)
                  : const Color(0xFFFFFFFF),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    Text(
                      '${_selectedCardIndices.length} selected',
                      style: TextStyle(
                        color: widget.isDark ? Colors.white : Colors.black,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () =>
                          setState(() => _selectedCardIndices.clear()),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      onPressed: () {
                        final list = _selectedCardIndices.toList();
                        setState(() => _selectedCardIndices.clear());
                        openCardEditor(list);
                      },
                      icon: const Icon(Icons.style_rounded, size: 17),
                      label: const Text('Create Card'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _scrollToIndex(
    int index, {
    int step = 0,
    int? generation,
    bool jumpOnFirstLocate = false,
  }) {
    if (!mounted || index < 0) return;
    final gen = generation ?? ++_scrollGen;
    if (gen != _scrollGen) return;

    final scrollCtrl = _activeScrollController;
    if (scrollCtrl == null ||
        !scrollCtrl.hasClients ||
        !scrollCtrl.position.hasViewportDimension ||
        scrollCtrl.position.viewportDimension <= 0) {
      if (step < 8) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && gen == _scrollGen) {
            _scrollToIndex(
              index,
              step: step + 1,
              generation: gen,
              jumpOnFirstLocate: jumpOnFirstLocate,
            );
          }
        });
      }
      return;
    }

    final pos = scrollCtrl.position;
    final align = DeviceSpec.isTv ? 0.50 : 0.40;
    final ro = _itemKeys[index]?.currentContext?.findRenderObject();

    if (ro is RenderBox && ro.attached && ro.hasSize) {
      final vp = RenderAbstractViewport.of(ro);
      final target = vp
          .getOffsetToReveal(ro, align)
          .offset
          .clamp(pos.minScrollExtent, pos.maxScrollExtent)
          .toDouble();
      if ((scrollCtrl.offset - target).abs() <= 2.0) return;

      if (jumpOnFirstLocate) {
        scrollCtrl.jumpTo(target);
        if (step < 2) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || gen != _scrollGen) return;
            _scrollToIndex(
              index,
              step: step + 1,
              generation: gen,
              jumpOnFirstLocate: true,
            );
          });
        }
        return;
      }

      scrollCtrl
          .animateTo(
            target,
            duration: Duration(milliseconds: step == 0 ? 340 : 180),
            curve: Curves.easeOutCubic,
          )
          .then((_) {
        if (!mounted || gen != _scrollGen || step >= 1) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _scrollGen) return;
          final settledRo =
              _itemKeys[index]?.currentContext?.findRenderObject();
          if (settledRo is RenderBox &&
              settledRo.attached &&
              settledRo.hasSize) {
            final settledTarget = RenderAbstractViewport.of(settledRo)
                .getOffsetToReveal(settledRo, align)
                .offset
                .clamp(pos.minScrollExtent, pos.maxScrollExtent)
                .toDouble();
            if ((scrollCtrl.offset - settledTarget).abs() > 4.0) {
              scrollCtrl.animateTo(
                settledTarget,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
              );
            }
          }
        });
      });
      return;
    }

    // Target row isn't built in the SliverList yet: measure already laid-out
    // rows to extrapolate its offset accurately and converge until it mounts.
    if (step >= 8) return;
    int? minIdx;
    int? maxIdx;
    double minTop = 0;
    double maxBottom = 0;
    for (final entry in _itemKeys.entries) {
      final r = entry.value.currentContext?.findRenderObject();
      if (r is RenderBox && r.attached && r.hasSize) {
        final top = RenderAbstractViewport.of(r).getOffsetToReveal(r, 0.0).offset;
        final bottom = top + r.size.height;
        if (minIdx == null || entry.key < minIdx) {
          minIdx = entry.key;
          minTop = top;
        }
        if (maxIdx == null || entry.key > maxIdx) {
          maxIdx = entry.key;
          maxBottom = bottom;
        }
      }
    }

    final double avgPitch;
    if (minIdx != null && maxIdx != null && maxBottom > minTop) {
      avgPitch = (maxBottom - minTop) / (maxIdx - minIdx + 1);
    } else {
      final baseSize = context.read<SettingsService>().lyricsFontSize +
          (DeviceSpec.isTv ? 5.0 : 0.0);
      avgPitch = 28.0 + (baseSize + 2) * 1.4;
    }

    final double estimatedTop;
    if (minIdx != null && maxIdx != null) {
      if (index > maxIdx) {
        estimatedTop = maxBottom + (index - maxIdx - 1) * avgPitch;
      } else if (index < minIdx) {
        estimatedTop = minTop - (minIdx - index) * avgPitch;
      } else {
        estimatedTop = minTop + (index - minIdx) * avgPitch;
      }
    } else {
      final headerHeight = widget.showHeader ? 90.0 : 0.0;
      estimatedTop = headerHeight + index * avgPitch;
    }

    var target = (estimatedTop - pos.viewportDimension * align)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent)
        .toDouble();
    if ((target - scrollCtrl.offset).abs() < 2.0 && maxIdx != null) {
      final nudge = index > maxIdx
          ? pos.viewportDimension * 0.6
          : (index < (minIdx ?? index) ? -pos.viewportDimension * 0.6 : 0.0);
      if (nudge == 0.0) return;
      target = (scrollCtrl.offset + nudge)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent)
          .toDouble();
      if ((target - scrollCtrl.offset).abs() < 2.0) return;
    }

    scrollCtrl.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _scrollGen) return;
      _scrollToIndex(
        index,
        step: step + 1,
        generation: gen,
        jumpOnFirstLocate: jumpOnFirstLocate,
      );
    });
  }
}

class _LyricRow extends StatefulWidget {
  final LyricLine lyric;
  final String? displayText;
  final List<String>? displayWords;
  final bool isActive;
  final bool isPlaying;
  final bool isDark;
  final double baseSize;
  final double dimOpacity;
  final bool centered;
  final bool wordSyncEnabled;
  final bool dualScript;
  final Duration effectivePosition;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isSelected;

  const _LyricRow({
    super.key,
    required this.lyric,
    this.displayText,
    this.displayWords,
    required this.isActive,
    required this.isPlaying,
    required this.isDark,
    required this.baseSize,
    required this.dimOpacity,
    required this.centered,
    required this.wordSyncEnabled,
    this.dualScript = false,
    required this.effectivePosition,
    required this.onTap,
    this.onLongPress,
    this.isSelected = false,
  });

  @override
  State<_LyricRow> createState() => _LyricRowState();
}

class _LyricRowState extends State<_LyricRow>
    with SingleTickerProviderStateMixin {
  bool _hovered = false;
  Ticker? _syncTicker;
  Duration _anchorPos = Duration.zero;
  DateTime _anchorTime = DateTime.now();
  ValueNotifier<Duration>? _positionNotifier;

  bool get _shouldInterpolate =>
      widget.isActive &&
      widget.isPlaying &&
      widget.wordSyncEnabled &&
      widget.lyric.hasWordSync;

  void _onPositionTick() {
    if (!mounted) return;
    _anchorPos = context.read<AudioPlayerService>().effectiveLyricPosition;
    _anchorTime = DateTime.now();
  }

  void _syncPositionListener() {
    final notifier = _shouldInterpolate
        ? context.read<AudioPlayerService>().positionNotifier
        : null;
    if (notifier == _positionNotifier) return;
    _positionNotifier?.removeListener(_onPositionTick);
    _positionNotifier = notifier;
    _positionNotifier?.addListener(_onPositionTick);
  }

  @override
  void initState() {
    super.initState();
    _anchorPos = widget.effectivePosition;
    _anchorTime = DateTime.now();
    _syncTickerState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPositionListener();
  }

  @override
  void didUpdateWidget(covariant _LyricRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.effectivePosition != oldWidget.effectivePosition ||
        widget.isActive != oldWidget.isActive ||
        widget.isPlaying != oldWidget.isPlaying) {
      _anchorPos = widget.effectivePosition;
      _anchorTime = DateTime.now();
    }
    _syncPositionListener();
    _syncTickerState();
  }

  void _syncTickerState() {
    if (_shouldInterpolate) {
      _syncTicker ??= createTicker((_) {
        if (mounted) setState(() {});
      });
      if (!_syncTicker!.isActive) {
        _syncTicker!.start();
      }
    } else {
      _syncTicker?.stop();
    }
  }

  @override
  void dispose() {
    _positionNotifier?.removeListener(_onPositionTick);
    _syncTicker?.dispose();
    super.dispose();
  }

  Duration get _smoothPosition {
    if (!_shouldInterpolate) return widget.effectivePosition;
    final delta = DateTime.now().difference(_anchorTime);
    final capped = delta > const Duration(milliseconds: 220)
        ? const Duration(milliseconds: 220)
        : (delta.isNegative ? Duration.zero : delta);
    return _anchorPos + capped;
  }

  @override
  Widget build(BuildContext context) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final baseColor = widget.isDark ? Colors.white : Colors.black;
    final targetAlpha = widget.isActive
        ? 1.0
        : (_hovered
            ? (widget.dimOpacity + 0.30).clamp(0.42, 0.85)
            : widget.dimOpacity);

    // Keep layout fontSize constant across active/inactive states so lines never
    // suddenly wrap from 1 line to 2 lines; use paint-only AnimatedScale instead.
    // Merge onto the ambient body text style so custom fonts apply to both
    // active and non-active lyrics.
    final layoutFontSize = widget.baseSize + 2;
    final themeBody = Theme.of(context).textTheme.bodyMedium;
    final textStyle = (themeBody ?? const TextStyle()).copyWith(
      fontFamily: uiStyle == AppUiStyle.mornye
          ? 'Google Sans Flex'
          : (uiStyle == AppUiStyle.aurora ? 'LexendDeca' : null),
      color: baseColor.withValues(alpha: targetAlpha),
      fontSize: layoutFontSize,
      fontWeight: widget.isActive ? FontWeight.bold : FontWeight.w600,
      height: uiStyle == AppUiStyle.mornye ? 1.25 : 1.4,
    );

    final hasOverride =
        widget.displayText != null && widget.displayText != widget.lyric.text;
    final canWordSyncTrans = widget.wordSyncEnabled &&
        widget.isActive &&
        widget.lyric.hasWordSync &&
        (!hasOverride ||
            (widget.displayWords != null &&
                widget.displayWords!.length == widget.lyric.words.length));
    final canWordSyncOrig = widget.wordSyncEnabled &&
        widget.isActive &&
        widget.lyric.hasWordSync;

    Widget buildMainLine() {
      return canWordSyncTrans
          ? _WordSyncedLine(
              line: widget.lyric,
              displayWords: widget.displayWords,
              position: _smoothPosition,
              textAlign: widget.centered ? TextAlign.center : TextAlign.left,
              style: textStyle,
              activeColor: baseColor,
              dimmedColor: baseColor.withValues(alpha: 0.42),
            )
          : AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              textAlign: widget.centered ? TextAlign.center : TextAlign.left,
              style: textStyle,
              child: Text(widget.displayText ?? widget.lyric.text),
            );
    }

    Widget lineContent;
    if (widget.dualScript && hasOverride) {
      final origAlpha = (targetAlpha * 0.62).clamp(0.12, 0.72);
      final origStyle = textStyle.copyWith(
        fontSize: layoutFontSize * 0.84,
        fontWeight: widget.isActive ? FontWeight.w600 : FontWeight.w500,
        color: baseColor.withValues(alpha: origAlpha),
      );
      final origLine = canWordSyncOrig
          ? _WordSyncedLine(
              line: widget.lyric,
              displayWords: null,
              position: _smoothPosition,
              textAlign: widget.centered ? TextAlign.center : TextAlign.left,
              style: origStyle,
              activeColor: baseColor.withValues(alpha: 0.74),
              dimmedColor: baseColor.withValues(alpha: 0.30),
            )
          : AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              textAlign: widget.centered ? TextAlign.center : TextAlign.left,
              style: origStyle,
              child: Text(widget.lyric.text),
            );

      lineContent = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            widget.centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          origLine,
          const SizedBox(height: 3),
          buildMainLine(),
        ],
      );
    } else {
      lineContent = buildMainLine();
    }

    // Mornye signature: subtle blur on inactive lyrics lines when not hovered
    if (uiStyle == AppUiStyle.mornye && !widget.isActive && !_hovered) {
      lineContent = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 1.4, sigmaY: 1.4),
        child: lineContent,
      );
    }

    final row = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: (uiStyle == AppUiStyle.aurora && widget.isActive) ||
                  widget.isSelected
              ? const EdgeInsets.symmetric(horizontal: 14, vertical: 4)
              : EdgeInsets.zero,
          padding: EdgeInsets.symmetric(
            horizontal: (uiStyle == AppUiStyle.aurora && widget.isActive) ||
                    widget.isSelected
                ? 14
                : 26,
            vertical: (uiStyle == AppUiStyle.aurora && widget.isActive) ||
                    widget.isSelected
                ? 12
                : 14,
          ),
          decoration: widget.isSelected
              ? BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(
                      uiStyle == AppUiStyle.monolith ? 0 : 14),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.5),
                  ),
                )
              : (uiStyle == AppUiStyle.aurora && widget.isActive
                  ? BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(18),
                    )
                  : null),
          child: AnimatedScale(
            scale: widget.isActive ? 1.05 : 1.0,
            alignment:
                widget.centered ? Alignment.center : Alignment.centerLeft,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: lineContent,
          ),
        ),
      ),
    );
    if (!DeviceSpec.isTv) return row;
    return TvFocusable(
      showBorder: true,
      radius: uiStyle == AppUiStyle.monolith ? 0 : 14,
      onActivate: widget.onTap,
      child: row,
    );
  }
}

class _LyricsQuickBar extends StatefulWidget {
  final bool isDark;
  final VoidCallback? onClose;
  final bool scriptLoading;
  final VoidCallback? onShareCard;

  const _LyricsQuickBar({
    required this.isDark,
    this.onClose,
    this.scriptLoading = false,
    this.onShareCard,
  });

  @override
  State<_LyricsQuickBar> createState() => _LyricsQuickBarState();
}

class _LyricsQuickBarState extends State<_LyricsQuickBar> {
  bool _expanded = false;

  void _showTvLyricsSettingsDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _TvLyricsSettingsDialog(isDark: widget.isDark),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final addonService = context.watch<AddonService>();
    final player = context.watch<AudioPlayerService>();
    final lyricsAddons = addonService.installedAddons
        .where((a) => a.supportsLyrics && addonService.isAddonEnabled(a.id))
        .toList();
    final selectedProviderId = player.preferredLyricsAddonId;
    final selectedLabel = selectedProviderId == null
        ? 'Auto'
        : (lyricsAddons
                .where((a) => a.id == selectedProviderId)
                .map((a) => addonService.displayNameFor(a))
                .firstOrNull ??
            'Auto');
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final pillRadius = BorderRadius.circular(isMonolith ? 0 : 20);
    final actionRadius = BorderRadius.circular(isMonolith ? 0 : 18);
    final fg =
        (widget.isDark ? Colors.white : Colors.black).withValues(alpha: 0.72);
    final bg =
        (widget.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06);
    final primary = Theme.of(context).colorScheme.primary;

    if (DeviceSpec.isTv) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
        child: Row(
          children: [
            Text(
              'Lyrics',
              style: TextStyle(
                fontFamily: settings.uiStyle == AppUiStyle.mornye
                    ? 'Google Sans Flex'
                    : (settings.uiStyle == AppUiStyle.aurora
                        ? 'LexendDeca'
                        : null),
                color: widget.isDark ? Colors.white : Colors.black,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (widget.scriptLoading) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: primary,
                ),
              ),
            ],
            const Spacer(),
            TvFocusable(
              showBorder: false,
              radius: isMonolith ? 0 : 18,
              onActivate: () => _showTvLyricsSettingsDialog(context),
              child: InkWell(
                borderRadius: actionRadius,
                onTap: () => _showTvLyricsSettingsDialog(context),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: actionRadius,
                    border: Border.all(
                      color: (widget.isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.12),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune_rounded, size: 15, color: fg),
                      const SizedBox(width: 5),
                      Text(
                        'Settings',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.onClose != null) ...[
              const SizedBox(width: 6),
              TvFocusable(
                showBorder: false,
                onActivate: widget.onClose,
                child: IconButton(
                  icon: Icon(
                      settings.uiStyle == AppUiStyle.mornye
                          ? CupertinoIcons.xmark
                          : Icons.close_rounded,
                      size: 20),
                  color: fg,
                  tooltip: 'Close Lyrics (Esc)',
                  onPressed: widget.onClose,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 4),
      child: Row(
        children: [
          Text(
            'Lyrics',
            style: TextStyle(
              fontFamily: settings.uiStyle == AppUiStyle.mornye
                  ? 'Google Sans Flex'
                  : null,
              color: widget.isDark ? Colors.white : Colors.black,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_expanded) ...[
                      Flexible(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (lyricsAddons.isNotEmpty) ...[
                                _OverlayDropdownPill<String>(
                                  tooltip: 'Lyrics provider',
                                  label: selectedLabel,
                                  isActive: selectedProviderId != null,
                                  isDark: widget.isDark,
                                  fg: fg,
                                  bg: bg,
                                  selectedValue:
                                      selectedProviderId ?? '__auto__',
                                  items: [
                                    (value: '__auto__', label: 'Auto (Priority)'),
                                    for (final addon in lyricsAddons)
                                      (
                                        value: addon.id,
                                        label: addonService.displayNameFor(addon),
                                      ),
                                  ],
                                  onSelected: (val) =>
                                      player.reloadLyricsWithProvider(
                                          val == '__auto__' ? null : val),
                                ),
                                const SizedBox(width: 6),
                              ],
                              // Transliteration dropdown (Original / Romanised / Devanagari)
                              _OverlayDropdownPill<String>(
                                tooltip: 'Transliteration',
                                label: LyricsScriptService.shortLabelFor(
                                    settings.lyricsScriptMode),
                                isActive:
                                    settings.lyricsScriptMode != 'original',
                                isDark: widget.isDark,
                                fg: fg,
                                bg: bg,
                                loading: widget.scriptLoading,
                                selectedValue: settings.lyricsScriptMode,
                                items: [
                                  for (final m in LyricsScriptService.modes)
                                    (value: m.id, label: m.label),
                                ],
                                onSelected: settings.setLyricsScriptMode,
                              ),
                              if (settings.lyricsScriptMode != 'original') ...[
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: settings.lyricsDualScript
                                      ? 'Side-by-side original + transliteration: On'
                                      : 'Side-by-side original + transliteration: Off',
                                  child: InkWell(
                                    borderRadius: pillRadius,
                                    onTap: () => settings.setLyricsDualScript(
                                        !settings.lyricsDualScript),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: settings.lyricsDualScript
                                            ? primary.withValues(alpha: 0.18)
                                            : bg,
                                        borderRadius: pillRadius,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.view_agenda_outlined,
                                            size: 14,
                                            color: settings.lyricsDualScript
                                                ? primary
                                                : fg,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Dual',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: settings.lyricsDualScript
                                                  ? primary
                                                  : fg,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(width: 6),
                              // Word-sync icon toggle
                              Tooltip(
                                message: settings.wordSyncedLyrics
                                    ? 'Word-synced lyrics: On'
                                    : 'Word-synced lyrics: Off',
                                child: InkWell(
                                  borderRadius: pillRadius,
                                  onTap: () => settings.setWordSyncedLyrics(
                                      !settings.wordSyncedLyrics),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: settings.wordSyncedLyrics
                                          ? primary.withValues(alpha: 0.18)
                                          : bg,
                                      borderRadius: pillRadius,
                                    ),
                                    child: Icon(
                                      settings.uiStyle == AppUiStyle.aurora
                                          ? Broken.subtitle
                                          : settings.uiStyle == AppUiStyle.mornye
                                              ? CupertinoIcons.captions_bubble
                                              : Icons.subtitles_rounded,
                                      size: 16,
                                      color: settings.wordSyncedLyrics
                                          ? primary
                                          : fg,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                          ),
                        ),
                      ),
                    ],
                    // Stylised arrow toggle
                    Tooltip(
                      message:
                          _expanded ? 'Hide lyrics options' : 'Lyrics options',
                      child: InkWell(
                        borderRadius: actionRadius,
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: _expanded
                                ? primary.withValues(alpha: 0.16)
                                : bg,
                            borderRadius: actionRadius,
                            border: Border.all(
                              color: _expanded
                                  ? primary.withValues(alpha: 0.35)
                                  : (widget.isDark
                                          ? Colors.white
                                          : Colors.black)
                                      .withValues(alpha: 0.10),
                            ),
                          ),
                          child: AnimatedRotation(
                            turns: _expanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              Icons.keyboard_double_arrow_left_rounded,
                              size: 16,
                              color: _expanded ? primary : fg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.onShareCard != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'Share Lyrics Card',
              child: InkWell(
                onTap: widget.onShareCard,
                borderRadius: actionRadius,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.16),
                    borderRadius: actionRadius,
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.ios_share_rounded,
                        size: 13.5,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Card',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (widget.onClose != null) ...[
            const SizedBox(width: 6),
            IconButton(
              icon: Icon(
                  settings.uiStyle == AppUiStyle.mornye
                      ? CupertinoIcons.xmark
                      : Icons.close_rounded,
                  size: 20),
              color: fg,
              tooltip: 'Close Lyrics (Esc)',
              onPressed: widget.onClose,
            ),
          ],
        ],
      ),
    );
  }
}

class _TvLyricsSettingsDialog extends StatelessWidget {
  final bool isDark;

  const _TvLyricsSettingsDialog({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final addonService = context.watch<AddonService>();
    final player = context.watch<AudioPlayerService>();
    final primary = Theme.of(context).colorScheme.primary;
    final uiStyle = settings.uiStyle;
    final isMonolith = uiStyle == AppUiStyle.monolith;
    final radius =
        isMonolith ? 0.0 : (uiStyle == AppUiStyle.mornye ? 20.0 : 16.0);
    final chipRadius = isMonolith ? 0.0 : 10.0;
    final fg = isDark ? Colors.white : Colors.black;
    final muted = fg.withValues(alpha: 0.65);
    final surface = isDark ? const Color(0xFF1A1D24) : Colors.white;
    final chipBg = fg.withValues(alpha: 0.08);
    final fontFamily = uiStyle == AppUiStyle.mornye
        ? 'Google Sans Flex'
        : (uiStyle == AppUiStyle.aurora ? 'LexendDeca' : null);

    final lyricsAddons = addonService.installedAddons
        .where((a) => a.supportsLyrics && addonService.isAddonEnabled(a.id))
        .toList();
    final selectedProviderId = player.preferredLyricsAddonId;

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text(
            text.toUpperCase(),
            style: TextStyle(
              fontFamily: fontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: muted,
            ),
          ),
        );

    Widget toggleRow({
      required String label,
      required IconData icon,
      required bool value,
      required VoidCallback onTap,
    }) =>
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TvFocusable(
            showBorder: true,
            radius: chipRadius,
            onActivate: onTap,
            child: InkWell(
              borderRadius: BorderRadius.circular(chipRadius),
              onTap: onTap,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(chipRadius),
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: value ? primary : muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: fontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ),
                    Text(
                      value ? 'ON' : 'OFF',
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: value ? primary : muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Dialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: fg.withValues(alpha: 0.14)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, color: primary, size: 22),
                  const SizedBox(width: 10),
                  Text(
                    'Lyrics Settings',
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  const Spacer(),
                  TvFocusable(
                    showBorder: false,
                    autofocus: true,
                    onActivate: () => Navigator.of(context).pop(),
                    child: IconButton(
                      icon: Icon(Icons.close_rounded, color: muted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              if (lyricsAddons.isNotEmpty) ...[
                sectionTitle('Lyrics Source'),
                DropdownButtonFormField<String>(
                  initialValue: selectedProviderId ?? '__auto__',
                  dropdownColor: surface,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: chipBg,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(chipRadius),
                      borderSide:
                          BorderSide(color: fg.withValues(alpha: 0.14)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(chipRadius),
                      borderSide:
                          BorderSide(color: fg.withValues(alpha: 0.14)),
                    ),
                  ),
                  style: TextStyle(
                    fontFamily: fontFamily,
                    fontSize: 14,
                    color: fg,
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '__auto__',
                      child: Text('Auto (Priority)'),
                    ),
                    for (final addon in lyricsAddons)
                      DropdownMenuItem<String>(
                        value: addon.id,
                        child: Text(addonService.displayNameFor(addon)),
                      ),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    player.reloadLyricsWithProvider(
                        val == '__auto__' ? null : val);
                  },
                ),
              ],
              sectionTitle('Script / Transliteration'),
              DropdownButtonFormField<String>(
                initialValue: settings.lyricsScriptMode,
                dropdownColor: surface,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: chipBg,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(chipRadius),
                    borderSide: BorderSide(color: fg.withValues(alpha: 0.14)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(chipRadius),
                    borderSide: BorderSide(color: fg.withValues(alpha: 0.14)),
                  ),
                ),
                style: TextStyle(
                  fontFamily: fontFamily,
                  fontSize: 14,
                  color: fg,
                ),
                items: [
                  for (final m in LyricsScriptService.modes)
                    DropdownMenuItem<String>(
                      value: m.id,
                      child: Text(m.label),
                    ),
                ],
                onChanged: (val) {
                  if (val != null) settings.setLyricsScriptMode(val);
                },
              ),
              sectionTitle('Display'),
              if (settings.lyricsScriptMode != 'original')
                toggleRow(
                  label: 'Dual Script (Original + Transliteration)',
                  icon: Icons.view_agenda_outlined,
                  value: settings.lyricsDualScript,
                  onTap: () =>
                      settings.setLyricsDualScript(!settings.lyricsDualScript),
                ),
              toggleRow(
                label: 'Word-Synced Lyrics',
                icon: Icons.subtitles_rounded,
                value: settings.wordSyncedLyrics,
                onTap: () =>
                    settings.setWordSyncedLyrics(!settings.wordSyncedLyrics),
              ),
              toggleRow(
                label: 'Center Align Lyrics',
                icon: Icons.format_align_center_rounded,
                value: settings.lyricsCentered,
                onTap: () =>
                    settings.setLyricsCentered(!settings.lyricsCentered),
              ),
              sectionTitle('Font Size'),
              Row(
                children: [
                  TvFocusable(
                    showBorder: true,
                    radius: chipRadius,
                    onActivate: () => settings
                        .setLyricsFontSize(settings.lyricsFontSize - 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(chipRadius),
                      onTap: () => settings
                          .setLyricsFontSize(settings.lyricsFontSize - 2),
                      child: Container(
                        width: 44,
                        height: 40,
                        decoration: BoxDecoration(
                          color: chipBg,
                          borderRadius: BorderRadius.circular(chipRadius),
                        ),
                        child: Icon(Icons.remove_rounded, color: fg),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${settings.lyricsFontSize.round()} px',
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 16),
                  TvFocusable(
                    showBorder: true,
                    radius: chipRadius,
                    onActivate: () => settings
                        .setLyricsFontSize(settings.lyricsFontSize + 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(chipRadius),
                      onTap: () => settings
                          .setLyricsFontSize(settings.lyricsFontSize + 2),
                      child: Container(
                        width: 44,
                        height: 40,
                        decoration: BoxDecoration(
                          color: chipBg,
                          borderRadius: BorderRadius.circular(chipRadius),
                        ),
                        child: Icon(Icons.add_rounded, color: fg),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: TvFocusable(
                  showBorder: true,
                  radius: chipRadius,
                  onActivate: () => Navigator.of(context).pop(),
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Done',
                      style: TextStyle(
                        fontFamily: fontFamily,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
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

class _OverlayDropdownPill<T> extends StatefulWidget {
  final String tooltip;
  final String label;
  final bool isActive;
  final bool isDark;
  final Color fg;
  final Color bg;
  final bool loading;
  final T selectedValue;
  final List<({T value, String label})> items;
  final ValueChanged<T> onSelected;

  const _OverlayDropdownPill({
    required this.tooltip,
    required this.label,
    required this.isActive,
    required this.isDark,
    required this.fg,
    required this.bg,
    this.loading = false,
    required this.selectedValue,
    required this.items,
    required this.onSelected,
  });

  @override
  State<_OverlayDropdownPill<T>> createState() =>
      _OverlayDropdownPillState<T>();
}

class _OverlayDropdownPillState<T> extends State<_OverlayDropdownPill<T>> {
  OverlayEntry? _menuEntry;

  void _closeMenu() {
    _menuEntry?.remove();
    _menuEntry = null;
  }

  void _openMenu() {
    _closeMenu();
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final offset = box.localToGlobal(Offset.zero);
    final size = box.size;
    final screen = MediaQuery.sizeOf(context);
    final primary = Theme.of(context).colorScheme.primary;
    final menuBg = widget.isDark ? const Color(0xFF1E1F26) : Colors.white;
    final textColor = widget.isDark ? Colors.white : Colors.black87;

    const menuWidth = 190.0;
    final left = (offset.dx + size.width - menuWidth)
        .clamp(8.0, (screen.width - menuWidth - 8.0).clamp(8.0, screen.width));
    final estimatedHeight = widget.items.length * 40.0 + 12.0;
    final showAbove = offset.dy + size.height + estimatedHeight + 12 > screen.height;
    final top = showAbove
        ? (offset.dy - estimatedHeight - 6).clamp(8.0, screen.height)
        : offset.dy + size.height + 6;

    _menuEntry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closeMenu,
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: menuWidth,
            child: Material(
              elevation: 10,
              color: menuBg,
              borderRadius: BorderRadius.circular(
                  context.read<SettingsService>().uiStyle == AppUiStyle.monolith
                      ? 0
                      : 14),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in widget.items)
                      InkWell(
                        onTap: () {
                          _closeMenu();
                          widget.onSelected(item.value);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              if (widget.selectedValue == item.value)
                                Icon(Icons.check_rounded,
                                    size: 16, color: primary)
                              else
                                const SizedBox(width: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight:
                                        widget.selectedValue == item.value
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                    color: textColor,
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
          ),
        ],
      ),
    );
    overlay.insert(_menuEntry!);
  }

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isMonolith =
        context.watch<SettingsService>().uiStyle == AppUiStyle.monolith;
    final chipRadius = BorderRadius.circular(isMonolith ? 0 : 20);
    return Tooltip(
      message: widget.tooltip,
      child: InkWell(
        borderRadius: chipRadius,
        onTap: _openMenu,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: widget.isActive
                ? primary.withValues(alpha: 0.16)
                : widget.bg,
            borderRadius: chipRadius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.loading) ...[
                SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: primary,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: widget.isActive ? primary : widget.fg,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.arrow_drop_down_rounded,
                size: 16,
                color: widget.isActive ? primary : widget.fg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WordSyncedLine extends StatelessWidget {
  final LyricLine line;
  final List<String>? displayWords;
  final Duration position;
  final TextAlign textAlign;
  final TextStyle style;
  final Color activeColor;
  final Color dimmedColor;

  const _WordSyncedLine({
    required this.line,
    this.displayWords,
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

    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      final wordText = (displayWords != null &&
              i < displayWords!.length &&
              displayWords![i].trim().isNotEmpty)
          ? displayWords![i]
          : word.text;
      final startMs = word.start.inMilliseconds;
      final endMs = word.end?.inMilliseconds ?? (startMs + 400);

      if (posMs < startMs) {
        children.add(Text(
          wordText,
          style: style.copyWith(color: dimmedColor),
        ));
      } else if (posMs >= endMs || endMs <= startMs) {
        children.add(Text(
          wordText,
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
              wordText,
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
