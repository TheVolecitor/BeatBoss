import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/recommendations/recommendation_service.dart';
import '../../../core/recommendations/resolved_shelf.dart';
import '../../../core/recommendations/track_matching.dart';
import '../../../core/services/addon_service.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/services/settings_service.dart';
import '../../search/search_screen.dart';
import '../../shared/addon_detail_screen.dart';
import '../../shared/media_card.dart';
import '../../shared/mix_card.dart';
import '../../shared/quick_pick_tile.dart';
import '../../shared/shelf_section.dart';
import '../../shared/shelf_skeleton.dart';
import '../../shared/track_menu.dart';
import '../home_controller.dart';
import 'shelf_cards.dart';

Widget _title(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
    );

/// Up to 8 songs to start with: the last few played, then recommendations
/// (or charts when there is no personal source). Tapping plays the grid.
class QuickPicksSection extends StatelessWidget {
  final HomeController controller;
  final List<Track> recent;

  const QuickPicksSection(
      {super.key, required this.controller, required this.recent});

  @override
  Widget build(BuildContext context) {
    final source =
        controller.personal ? controller.recommended : controller.charts;
    final current =
        context.select<AudioPlayerService, String?>((p) => p.currentTrack?.id);

    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final seen = <String>{};
        final entries = <({
          String title,
          String? imageUrl,
          String? trackId,
          Track? track,
          int? shelfIndex,
        })>[];
        for (final t in recent.take(4)) {
          if (seen.add(matchKey(t.artist, t.title))) {
            entries.add((
              title: t.title,
              imageUrl: t.albumCover,
              trackId: t.id,
              track: t,
              shelfIndex: null,
            ));
          }
        }
        for (final item in source.items) {
          if (entries.length >= 8) break;
          final key = matchKey(item.rec.artist, item.rec.title);
          if (!seen.add(key)) continue;
          entries.add((
            title: item.track?.title ?? item.rec.title,
            imageUrl: item.track?.albumCover ?? item.rec.imageUrl,
            trackId: item.track?.id,
            track: item.track,
            shelfIndex: item.index,
          ));
        }

        if (entries.isEmpty) {
          if (!controller.loading || !controller.sourceEnabled) {
            return const SizedBox.shrink();
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(AppStrings.of(context).quickPicks),
              const ShelfSkeleton.quickPicks(),
            ],
          );
        }

        final resolvedTracks =
            entries.map((e) => e.track).whereType<Track>().toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(AppStrings.of(context).quickPicks),
            QuickPickGrid(
              tiles: [
                for (final entry in entries)
                  QuickPickTile(
                    title: entry.title,
                    imageUrl: entry.imageUrl,
                    playing: entry.trackId != null && entry.trackId == current,
                    onTap: () {
                      if (entry.track != null) {
                        final idx = resolvedTracks
                            .indexWhere((t) => t.id == entry.track!.id);
                        context.read<AudioPlayerService>().playAll(
                            resolvedTracks,
                            startIndex: idx < 0 ? 0 : idx);
                      } else if (entry.shelfIndex != null) {
                        playShelfIndex(context, source, entry.shelfIndex!);
                      }
                    },
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// "Made for you": the personal mixes as collage cards.
class MadeForYouSection extends StatelessWidget {
  final HomeController controller;
  const MadeForYouSection({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final shelves = [
      controller.recommended,
      controller.mix,
      controller.library,
      ...controller.artistMixes,
    ];

    return ListenableBuilder(
      listenable: Listenable.merge(shelves),
      builder: (context, _) {
        final shown = shelves.where((s) => s.hasData).toList();
        if (shown.isEmpty) {
          return controller.loading
              ? const ShelfSkeleton.cards()
              : const SizedBox.shrink();
        }
        final str = AppStrings.of(context);
        return ShelfSection(
          title: str.madeForYou,
          height: 215,
          itemWidth: MixCard.width,
          children: [
            for (final shelf in shown)
              MixCard(
                key: ValueKey(shelf.shelf?.id),
                title: str.localizeShelfTitle(shelf.title),
                subtitle: str.localizeShelfSubtitle(shelf.subtitle),
                covers: shelf.covers(4),
                onTap: () => openMix(context, shelf),
                onPlay: () => _play(context, shelf),
              ),
          ],
        );
      },
    );
  }

  Future<void> _play(BuildContext context, ResolvedShelf shelf) async {
    final player = context.read<AudioPlayerService>();
    final tracks = await shelf.playableWhenReady(min: 1);
    if (tracks.isEmpty) return;
    await player.playAll(tracks);
  }
}

/// The active addon's own catalog: songs, albums and playlists.
class AddonCatalogSection extends StatelessWidget {
  final HomeController controller;
  const AddonCatalogSection({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final tracks = controller.catalogTracks;
    final albums = controller.catalogAlbums;
    final playlists = controller.catalogPlaylists;
    final providerAddonId = tracks.firstOrNull?.addonId ??
        albums.firstOrNull?.addonId ??
        playlists.firstOrNull?.addonId;
    final addons = context.read<AddonService>();
    final providerAddon = providerAddonId != null
        ? addons.installedAddons
            .where((a) => a.id == providerAddonId)
            .firstOrNull
        : null;
    final addonName = providerAddon != null
        ? addons.displayNameFor(providerAddon)
        : (addons.activeAddon?.name ?? 'your addon');

    final s = AppStrings.of(context);
    final settings = context.watch<SettingsService>();
    final order = settings.addonCatalogShelfOrder;

    Widget buildTracksShelf() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShelfSection(
              title: s.fromSource(addonName),
              height: kCardRowHeight,
              children: [
                for (var i = 0; i < tracks.length; i++)
                  MediaCard(
                    key: ValueKey('catalog-${tracks[i].id}'),
                    imageUrl: tracks[i].albumCover,
                    title: tracks[i].title,
                    subtitle: tracks[i].artist,
                    onTap: () => context
                        .read<AudioPlayerService>()
                        .playAll(tracks, startIndex: i),
                    menu: TrackMenuButton(track: tracks[i]),
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
        );

    Widget buildAlbumsShelf() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShelfSection(
              title: s.albums,
              height: kCardRowHeight,
              children: [
                for (final album in albums)
                  MediaCard(
                    key: ValueKey('catalog-album-${album.id}'),
                    imageUrl: album.artworkURL,
                    title: album.title,
                    subtitle: album.artist,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AddonDetailScreen(
                          id: album.id,
                          type: AddonDetailType.album,
                          addonId: album.addonId,
                          initialTitle: album.title,
                          initialArtwork: album.artworkURL,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
        );

    Widget buildPlaylistsShelf() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShelfSection(
              title: s.playlists,
              height: kCardRowHeight,
              children: [
                for (final playlist in playlists)
                  MediaCard(
                    key: ValueKey('catalog-playlist-${playlist.id}'),
                    imageUrl: playlist.artworkURL,
                    title: playlist.title,
                    subtitle: playlist.creator ??
                        (playlist.trackCount != null
                            ? '${playlist.trackCount} tracks'
                            : null),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AddonDetailScreen(
                          id: playlist.id,
                          type: AddonDetailType.playlist,
                          addonId: playlist.addonId,
                          initialTitle: playlist.title,
                          initialArtwork: playlist.artworkURL,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 28),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final key in order)
          if (settings.isAddonCatalogShelfEnabled(key)) ...[
            if (key == 'tracks' && tracks.isNotEmpty) buildTracksShelf(),
            if (key == 'albums' && albums.isNotEmpty) buildAlbumsShelf(),
            if (key == 'playlists' && playlists.isNotEmpty)
              buildPlaylistsShelf(),
          ],
      ],
    );
  }
}

/// Recently played songs as cards.
class RecentlyPlayedSection extends StatelessWidget {
  final List<Track> recent;
  const RecentlyPlayedSection({super.key, required this.recent});

  @override
  Widget build(BuildContext context) {
    if (recent.isEmpty) return const SizedBox.shrink();
    return ShelfSection(
      title: AppStrings.of(context).recentlyPlayed,
      height: kCardRowHeight,
      children: [
        for (final track in recent)
          MediaCard(
            key: ValueKey('recent-${track.id}'),
            imageUrl: track.albumCover,
            title: track.title,
            subtitle: track.artist,
            onTap: () =>
                context.read<AudioPlayerService>().playSingleTrack(track),
            menu: TrackMenuButton(track: track),
          ),
      ],
    );
  }
}

/// What's popular right now, with rank badges, timeframe selector (ListenBrainz),
/// and "Load more" in its full list.
class ChartsSection extends StatelessWidget {
  final HomeController controller;
  const ChartsSection({super.key, required this.controller});

  static const _ranges = [
    ('week', 'This week'),
    ('month', 'This month'),
    ('all_time', 'All time'),
  ];

  @override
  Widget build(BuildContext context) {
    final shelfWidget = TrackShelfSection(
      shelf: controller.charts,
      loading: controller.loading && controller.sourceEnabled,
      loadMore: context.read<RecommendationService>().moreCharts,
    );

    if (!controller.supportsChartRanges) return shelfWidget;

    final s = AppStrings.of(context);
    final ranges = [
      ('week', s.thisWeek),
      ('month', s.thisMonth),
      ('all_time', s.allTime),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        shelfWidget,
        if (controller.charts.hasData) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final (value, label) in ranges)
                ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: controller.chartRange == value,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => controller.setChartRange(value),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Genre shelves, shown when there is no personal source.
class TagSections extends StatelessWidget {
  final HomeController controller;
  const TagSections({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.personal || !controller.sourceEnabled) {
      return const SizedBox.shrink();
    }
    final recs = context.read<RecommendationService>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final tag in kLoggedOutTags)
          if (controller.tags[tag] case final shelf?)
            Padding(
              padding: const EdgeInsets.only(top: 28),
              child: TrackShelfSection(
                shelf: shelf,
                loading: controller.loading,
                loadMore: (page) => recs.moreTagTracks(tag, page),
              ),
            ),
      ],
    );
  }
}
