import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/recommendations/resolved_shelf.dart';
import '../../../core/recommendations/track_matching.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/theme/mornye_theme.dart';
import '../../shared/media_card.dart';
import '../../shared/track_menu.dart';
import '../home_controller.dart';
import '../widgets/home_header.dart';
import '../widgets/home_sections.dart';
import '../widgets/shelf_cards.dart';

/// Mornye-styled Home: Google Sans Flex large display header, frosted glass
/// toolbar capsule, blurred-artwork hero Mix banner, bare 10px squircle
/// artwork shelves with soft drop shadows, and hairline-divided compact track rows.
class MornyeHomeView extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;
  final ValueChanged<int>? onNavigate;

  const MornyeHomeView({
    super.key,
    required this.controller,
    required this.recent,
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final player = context.read<AudioPlayerService>();
    final loggedOut = !controller.personal;

    return RefreshIndicator(
      onRefresh: () => controller.refresh(force: true),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final heroTrack = recent.isNotEmpty
              ? recent.first
              : controller.recommended.items
                  .map((e) => e.track)
                  .whereType<Track>()
                  .firstOrNull;

          return SilkyScroll(
            builder: (context, scrollController, physics, _) =>
                CustomScrollView(
              controller: scrollController,
              cacheExtent: 350,
              physics: AlwaysScrollableScrollPhysics(parent: physics),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    MediaQuery.paddingOf(context).top > 14
                        ? MediaQuery.paddingOf(context).top + 6
                        : 16,
                    20,
                    32,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      // Mornye Header: Bold Google Sans Flex title + Frosted Glass Capsule
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.home,
                              style: const TextStyle(
                                fontFamily: 'Google Sans Flex',
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.7,
                              ),
                            ),
                          ),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: MornyeTheme.glassBlur(
                              sigma: 16,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 4),
                                decoration: BoxDecoration(
                                  color: MornyeTheme.glassFill(isDark),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: MornyeTheme.hairlineBorder(isDark),
                                    width: 0.6,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(CupertinoIcons.search,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(3),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                          CupertinoIcons.music_albums,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(1),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(CupertinoIcons.gear_alt,
                                          size: 19),
                                      onPressed: () => onNavigate?.call(2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Mornye Hero Mix Banner
                      if (heroTrack != null) ...[
                        const SizedBox(height: 16),
                        _MornyeHeroBanner(
                          track: heroTrack,
                          recent: recent,
                          isDark: isDark,
                          accent: scheme.primary,
                          onPlay: () {
                            final queue =
                                recent.isNotEmpty ? recent : [heroTrack];
                            player.playAll(queue);
                          },
                        ),
                      ],

                      // Mornye Hairline-Divided Quick Picks List (no card boxes!)
                      const SizedBox(height: 26),
                      _MornyeTrackListSection(
                        controller: controller,
                        recent: recent,
                        isDark: isDark,
                      ),

                      if (controller.sourceEnabled) ...[
                        if (loggedOut) ...[
                          const SizedBox(height: 28),
                          _MornyeBareShelf(
                            title: controller.charts.title,
                            shelf: controller.charts,
                            isDark: isDark,
                          ),
                        ],
                        _MornyeMixesShelf(
                          controller: controller,
                          isDark: isDark,
                        ),
                        for (final shelf in controller.because) ...[
                          const SizedBox(height: 28),
                          _MornyeBareShelf(
                            title: shelf.title,
                            shelf: shelf,
                            isDark: isDark,
                          ),
                        ],
                        if (controller.fans case final fans?
                            when !fans.isEmpty) ...[
                          const SizedBox(height: 28),
                          FansSection(
                              shelf: fans, artist: controller.fansArtist),
                        ],
                      ],
                      if (recent.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        _MornyeSectionTitle(
                            title: s.recentlyPlayed, isDark: isDark),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 204,
                          child: SilkyScroll(
                            direction: Axis.horizontal,
                            builder: (context, hCtrl, hPhysics, _) =>
                                ListView.separated(
                              controller: hCtrl,
                              physics: hPhysics,
                              scrollDirection: Axis.horizontal,
                              itemCount: recent.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 14),
                              itemBuilder: (context, i) => _MornyeBareCoverCard(
                                track: recent[i],
                                isDark: isDark,
                                onTap: () =>
                                    player.playAll(recent, startIndex: i),
                                onLongPress: () => showAddTracksToLibrarySheet(
                                    context, [recent[i]]),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      AddonCatalogSection(controller: controller),
                      if (controller.sourceEnabled && !loggedOut) ...[
                        const SizedBox(height: 28),
                        _MornyeBareShelf(
                          title: controller.charts.title,
                          shelf: controller.charts,
                          isDark: isDark,
                        ),
                      ],
                      const SizedBox(height: 28),
                      TagSections(controller: controller),
                    ]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MornyeSectionTitle extends StatelessWidget {
  final String title;
  final bool isDark;
  const _MornyeSectionTitle({required this.title, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Google Sans Flex',
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        Icon(
          CupertinoIcons.chevron_forward,
          size: 16,
          color: isDark ? Colors.white38 : Colors.black38,
        ),
      ],
    );
  }
}

/// Mornye bare 10px squircle artwork card (no card background box, Apple Music style).
class _MornyeBareCoverCard extends StatelessWidget {
  final Track track;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _MornyeBareCoverCard({
    required this.track,
    required this.isDark,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: 148,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 148,
              height: 148,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: MornyeTheme.hairlineBorder(isDark),
                  width: 0.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: CoverArt(
                imageUrl: track.displayImage,
                seed: track.title,
                cacheWidth: 320,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                color: isDark ? Colors.white54 : Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mornye hairline-divided track rows (no card backgrounds around tracks).
class _MornyeTrackListSection extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;
  final bool isDark;

  const _MornyeTrackListSection({
    required this.controller,
    required this.recent,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final source =
        controller.personal ? controller.recommended : controller.charts;

    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final seen = <String>{};
        final tracks = <Track>[];
        for (final t in recent.take(4)) {
          if (seen.add(matchKey(t.artist, t.title))) tracks.add(t);
        }
        for (final item in source.items) {
          if (tracks.length >= 6) break;
          final t = item.track;
          if (t != null && seen.add(matchKey(t.artist, t.title))) {
            tracks.add(t);
          }
        }
        if (tracks.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MornyeSectionTitle(
              title: AppStrings.of(context).quickPicks,
              isDark: isDark,
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < tracks.length; i++) ...[
              InkWell(
                onTap: () => player.playAll(tracks, startIndex: i),
                onLongPress: () =>
                    showAddTracksToLibrarySheet(context, [tracks[i]]),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: CoverArt(
                            imageUrl: tracks[i].displayImage,
                            seed: tracks[i].title,
                            cacheWidth: 140,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tracks[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tracks[i].artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.2,
                                color: isDark ? Colors.white54 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          CupertinoIcons.ellipsis,
                          size: 18,
                          color: isDark ? Colors.white54 : Colors.black45,
                        ),
                        onPressed: () =>
                            showAddTracksToLibrarySheet(context, [tracks[i]]),
                      ),
                    ],
                  ),
                ),
              ),
              if (i < tracks.length - 1)
                Divider(
                  height: 1,
                  indent: 62,
                  color: MornyeTheme.hairlineBorder(isDark),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _MornyeMixesShelf extends StatelessWidget {
  final HomeController controller;
  final bool isDark;
  const _MornyeMixesShelf({required this.controller, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final shelves = <ResolvedShelf>[
      if (controller.mix.items.isNotEmpty) controller.mix,
      if (controller.library.items.isNotEmpty) controller.library,
      ...controller.artistMixes.where((m) => m.items.isNotEmpty),
    ];
    if (shelves.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        _MornyeSectionTitle(
          title: AppStrings.of(context).madeForYou,
          isDark: isDark,
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 204,
          child: SilkyScroll(
            direction: Axis.horizontal,
            builder: (context, hCtrl, hPhysics, _) => ListView.separated(
              controller: hCtrl,
              physics: hPhysics,
              scrollDirection: Axis.horizontal,
              itemCount: shelves.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final shelf = shelves[i];
                return ListenableBuilder(
                  listenable: shelf,
                  builder: (context, _) {
                    final firstCover = shelf.covers(1).firstOrNull;
                    return GestureDetector(
                      onTap: () => openMix(context, shelf),
                      child: SizedBox(
                        width: 152,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 152,
                              height: 152,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: MornyeTheme.hairlineBorder(isDark),
                                  width: 0.5,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CoverArt(
                                    imageUrl: firstCover,
                                    seed: shelf.title,
                                    cacheWidth: 320,
                                  ),
                                  Positioned(
                                    left: 8,
                                    right: 8,
                                    bottom: 8,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: MornyeTheme.glassBlur(
                                        sigma: 12,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 5),
                                          color: Colors.black
                                              .withValues(alpha: 0.45),
                                          child: Text(
                                            shelf.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${shelf.items.length} tracks',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white54 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _MornyeBareShelf extends StatelessWidget {
  final String title;
  final ResolvedShelf shelf;
  final bool isDark;

  const _MornyeBareShelf({
    required this.title,
    required this.shelf,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    return ListenableBuilder(
      listenable: shelf,
      builder: (context, _) {
        final tracks =
            shelf.items.map((e) => e.track).whereType<Track>().toList();
        if (tracks.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MornyeSectionTitle(title: title, isDark: isDark),
            const SizedBox(height: 12),
            SizedBox(
              height: 204,
              child: SilkyScroll(
                direction: Axis.horizontal,
                builder: (context, hCtrl, hPhysics, _) => ListView.separated(
                  controller: hCtrl,
                  physics: hPhysics,
                  scrollDirection: Axis.horizontal,
                  itemCount: tracks.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (context, i) => _MornyeBareCoverCard(
                    track: tracks[i],
                    isDark: isDark,
                    onTap: () => player.playAll(tracks, startIndex: i),
                    onLongPress: () =>
                        showAddTracksToLibrarySheet(context, [tracks[i]]),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MornyeHeroBanner extends StatelessWidget {
  final Track track;
  final List<Track> recent;
  final bool isDark;
  final Color accent;
  final VoidCallback onPlay;

  const _MornyeHeroBanner({
    required this.track,
    required this.recent,
    required this.isDark,
    required this.accent,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final mosaic = recent.take(4).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 152),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: MornyeTheme.hairlineBorder(isDark),
              width: 0.6,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: CoverArt(
                      imageUrl: track.displayImage,
                      seed: track.title,
                      cacheWidth: 160,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.45),
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 112,
                        height: 112,
                        child: mosaic.length >= 4
                            ? GridView.count(
                                crossAxisCount: 2,
                                physics: const NeverScrollableScrollPhysics(),
                                padding: EdgeInsets.zero,
                                children: [
                                  for (final t in mosaic)
                                    CoverArt(
                                      imageUrl: t.displayImage,
                                      seed: t.title,
                                      cacheWidth: 160,
                                    ),
                                ],
                              )
                            : CoverArt(
                                imageUrl: track.displayImage,
                                seed: track.title,
                                cacheWidth: 260,
                              ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'UP NEXT',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Google Sans Flex',
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 10),
                          GestureDetector(
                            onTap: onPlay,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.play_fill,
                                      size: 14, color: accent),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Play',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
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
          ),
        ),
      ),
    );
  }
}
