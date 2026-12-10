import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/recommendations/resolved_shelf.dart';
import '../../../core/recommendations/track_matching.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/services/history_service.dart';
import '../../../core/services/local_library_service.dart';
import '../../../core/theme/aurora_icons.dart';
import '../../shared/media_card.dart';
import '../../shared/track_menu.dart';
import '../home_controller.dart';
import '../widgets/home_header.dart';
import '../widgets/home_sections.dart';
import '../widgets/shelf_cards.dart';

/// Aurora-styled Home: LexendDeca typography, Broken icons, tonal pill chips,
/// padded M3 tonal cards, 2x2 collage mix cards, and custom horizontal shelves.
class AuroraHomeView extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;
  final ValueChanged<int>? onNavigate;

  const AuroraHomeView({
    super.key,
    required this.controller,
    required this.recent,
    this.onNavigate,
  });

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppStrings.of(context);
    final history = context.watch<HistoryService>();
    final localLib = context.watch<LocalLibraryService>();
    final player = context.read<AudioPlayerService>();
    final loggedOut = !controller.personal;

    return RefreshIndicator(
      onRefresh: () => controller.refresh(force: true),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          return SilkyScroll(
            builder: (context, scrollController, physics, _) => CustomScrollView(
              controller: scrollController,
              cacheExtent: 350,
              physics: AlwaysScrollableScrollPhysics(parent: physics),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    MediaQuery.paddingOf(context).top > 14
                        ? MediaQuery.paddingOf(context).top + 6
                        : 14,
                    20,
                    32,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      // Aurora Greeting + Stats Pill Row
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _greeting(),
                                  style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${history.recentlyPlayed.length} recent • ${localLib.getFavourites().length} favourites',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (recent.isNotEmpty)
                            FilledButton.tonalIcon(
                              onPressed: () => player.playAllShuffled(recent),
                              icon: const Icon(Broken.shuffle, size: 18),
                              label: const Text('Shuffle'),
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Quick-jump tonal filter pills
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _AuroraActionPill(
                              icon: Broken.search_normal_1,
                              label: s.search,
                              onTap: () => onNavigate?.call(3),
                            ),
                            const SizedBox(width: 10),
                            _AuroraActionPill(
                              icon: Broken.music_library_2,
                              label: s.library,
                              onTap: () => onNavigate?.call(1),
                            ),
                            const SizedBox(width: 10),
                            _AuroraActionPill(
                              icon: Broken.setting_2,
                              label: s.settings,
                              onTap: () => onNavigate?.call(2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Recent Listens Carousel
                      if (recent.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        const _AuroraSectionHeader(
                          icon: Broken.clock,
                          title: 'Recent Listens',
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 222,
                          child: SilkyScroll(
                            direction: Axis.horizontal,
                            builder: (context, hCtrl, hPhysics, _) =>
                                ListView.separated(
                              controller: hCtrl,
                              physics: hPhysics,
                              scrollDirection: Axis.horizontal,
                              itemCount: recent.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (context, i) => _AuroraTonalCard(
                                track: recent[i],
                                onTap: () =>
                                    player.playAll(recent, startIndex: i),
                                onLongPress: () => showAddTracksToLibrarySheet(
                                    context, [recent[i]]),
                              ),
                            ),
                          ),
                        ),
                      ],

                      // Aurora Quick Picks (Tonal Pill Grid)
                      const SizedBox(height: 26),
                      _AuroraQuickPicks(controller: controller, recent: recent),

                      if (controller.sourceEnabled) ...[
                        if (loggedOut) ...[
                          const SizedBox(height: 26),
                          _AuroraShelfRow(
                            icon: Broken.chart_2,
                            title: controller.charts.title,
                            shelf: controller.charts,
                          ),
                        ],
                        _AuroraMixesRow(controller: controller),
                        for (final shelf in controller.because) ...[
                          const SizedBox(height: 26),
                          _AuroraShelfRow(
                            icon: Broken.music_playlist,
                            title: shelf.title,
                            shelf: shelf,
                          ),
                        ],
                        if (controller.fans case final fans?
                            when !fans.isEmpty) ...[
                          const SizedBox(height: 26),
                          FansSection(
                              shelf: fans, artist: controller.fansArtist),
                        ],
                      ],
                      const SizedBox(height: 26),
                      AddonCatalogSection(controller: controller),
                      if (controller.sourceEnabled && !loggedOut) ...[
                        const SizedBox(height: 26),
                        _AuroraShelfRow(
                          icon: Broken.chart_2,
                          title: controller.charts.title,
                          shelf: controller.charts,
                        ),
                      ],
                      const SizedBox(height: 26),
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

class _AuroraActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _AuroraActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuroraSectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;

  const _AuroraSectionHeader({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 22, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

/// Aurora-style padded tonal card (artwork sits inside a rounded tonal surface).
class _AuroraTonalCard extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _AuroraTonalCard({
    required this.track,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onLongPress: onLongPress,
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            width: 158,
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        width: 138,
                        height: 138,
                        child: CoverArt(
                          imageUrl: track.displayImage,
                          seed: track.title,
                          cacheWidth: 300,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Broken.play,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuroraQuickPicks extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;

  const _AuroraQuickPicks({required this.controller, required this.recent});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
          if (tracks.length >= 8) break;
          final t = item.track;
          if (t != null && seen.add(matchKey(t.artist, t.title))) {
            tracks.add(t);
          }
        }
        if (tracks.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AuroraSectionHeader(
              icon: Broken.flash_1,
              title: AppStrings.of(context).quickPicks,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 960
                    ? 3
                    : (constraints.maxWidth >= 580 ? 2 : 1);
                const spacing = 10.0;
                final w = (constraints.maxWidth - spacing * (cols - 1)) / cols;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (int idx = 0; idx < tracks.length; idx++)
                      SizedBox(
                        width: w,
                        child: Material(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            onTap: () =>
                                player.playAll(tracks, startIndex: idx),
                            onLongPress: () => showAddTracksToLibrarySheet(
                                context, [tracks[idx]]),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: CoverArt(
                                        imageUrl: tracks[idx].displayImage,
                                        seed: tracks[idx].title,
                                        cacheWidth: 140,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tracks[idx].title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          tracks[idx].artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      Broken.play,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _AuroraMixesRow extends StatelessWidget {
  final HomeController controller;
  const _AuroraMixesRow({required this.controller});

  @override
  Widget build(BuildContext context) {
    final shelves = <ResolvedShelf>[
      if (controller.mix.items.isNotEmpty) controller.mix,
      if (controller.library.items.isNotEmpty) controller.library,
      ...controller.artistMixes.where((m) => m.items.isNotEmpty),
    ];
    if (shelves.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 26),
        _AuroraSectionHeader(
          icon: Broken.magic_star,
          title: AppStrings.of(context).madeForYou,
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 192,
          child: SilkyScroll(
            direction: Axis.horizontal,
            builder: (context, hCtrl, hPhysics, _) => ListView.separated(
              controller: hCtrl,
              physics: hPhysics,
              scrollDirection: Axis.horizontal,
              itemCount: shelves.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
              final shelf = shelves[i];
              return ListenableBuilder(
                listenable: shelf,
                builder: (context, _) {
                  final covers = shelf.covers(4);
                  return Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => openMix(context, shelf),
                      child: SizedBox(
                        width: 196,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: covers.length >= 4
                                      ? GridView.count(
                                          crossAxisCount: 2,
                                          physics:
                                              const NeverScrollableScrollPhysics(),
                                          padding: EdgeInsets.zero,
                                          children: [
                                            for (final c in covers)
                                              CoverArt(
                                                  imageUrl: c,
                                                  seed: shelf.title,
                                                  cacheWidth: 140),
                                          ],
                                        )
                                      : CoverArt(
                                          imageUrl: covers.firstOrNull,
                                          seed: shelf.title,
                                          cacheWidth: 260,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      shelf.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Broken.play_circle,
                                    size: 18,
                                    color: scheme.primary,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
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

class _AuroraShelfRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final ResolvedShelf shelf;

  const _AuroraShelfRow({
    required this.icon,
    required this.title,
    required this.shelf,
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
            _AuroraSectionHeader(icon: icon, title: title),
            const SizedBox(height: 12),
            SizedBox(
              height: 222,
              child: SilkyScroll(
                direction: Axis.horizontal,
                builder: (context, hCtrl, hPhysics, _) => ListView.separated(
                  controller: hCtrl,
                  physics: hPhysics,
                  scrollDirection: Axis.horizontal,
                  itemCount: tracks.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, i) => _AuroraTonalCard(
                    track: tracks[i],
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
