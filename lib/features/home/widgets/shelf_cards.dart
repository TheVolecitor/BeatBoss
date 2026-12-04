import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/models.dart';
import '../../../core/recommendations/rec_models.dart';
import '../../../core/recommendations/recommendation_service.dart';
import '../../../core/recommendations/resolved_shelf.dart';
import '../../../core/services/audio_player_service.dart';
import '../../../core/utils/app_toast.dart';
import '../../mix/mix_screen.dart';
import '../../queue/queue_widgets.dart';
import '../../shared/media_card.dart';
import '../../shared/shelf_section.dart';
import '../../shared/shelf_skeleton.dart';
import '../../shared/track_menu.dart';

const double kCardRowHeight = 205;

/// Plays [shelf]'s songs as one queue, starting at [track].
void playFromShelf(BuildContext context, ResolvedShelf shelf, Track track) {
  final tracks = shelf.playable;
  final start = tracks.indexWhere((t) => t.id == track.id);
  if (start < 0) return;
  context.read<AudioPlayerService>().playAll(tracks, startIndex: start);
}

/// Resolves [index] on-demand (using MBID -> ISRC -> addon resolve/search)
/// if needed, then starts playback.
Future<void> playShelfIndex(
    BuildContext context, ResolvedShelf shelf, int index) async {
  final player = context.read<AudioPlayerService>();
  final track = await shelf.resolveAt(index);
  if (!context.mounted) return;
  if (track == null) {
    AppToast.show(context, 'Track not available on any enabled addon',
        isError: true);
    return;
  }
  final tracks = shelf.playable;
  final start = tracks.indexWhere((t) => t.id == track.id);
  if (start >= 0 && tracks.length > 1) {
    await player.playAll(tracks, startIndex: start);
  } else {
    await player.playSingleTrack(track);
  }
}

/// Opens the full list for [shelf].
void openMix(BuildContext context, ResolvedShelf shelf,
    {Future<List<RecTrack>> Function(int page)? loadMore}) {
  final data = shelf.shelf;
  if (data == null) return;
  Navigator.push(
    context,
    MaterialPageRoute(
        builder: (_) => MixScreen(shelf: data, loadMore: loadMore)),
  );
}

/// One card per entry of [shelf]: playable ones are tappable, ones still being
/// looked up show their recommended title greyed out.
List<Widget> trackCards(BuildContext context, ResolvedShelf shelf,
    {int maxCards = 16}) {
  final visible = shelf.items.take(maxCards);
  return [
    for (final item in visible)
      if (item.track case final track?)
        MediaCard(
          key: ValueKey(item.rec.key),
          imageUrl: track.albumCover ?? item.rec.imageUrl,
          title: track.title,
          subtitle: track.artist,
          onTap: () => playFromShelf(context, shelf, track),
          menu: TrackMenuButton(track: track),
        )
      else if (!shelf.eagerResolve)
        MediaCard(
          key: ValueKey(item.rec.key),
          imageUrl: item.rec.imageUrl,
          title: item.rec.title,
          subtitle: item.rec.artist,
          onTap: () => playShelfIndex(context, shelf, item.index),
        )
      else
        Opacity(
          key: ValueKey(item.rec.key),
          opacity: 0.5,
          child: MediaCard(
            imageUrl: item.rec.imageUrl,
            title: item.rec.title,
            subtitle: item.rec.artist,
          ),
        ),
  ];
}

/// A row of track cards for [shelf]. Shows a skeleton while the shelf has no
/// data and [loading], and nothing when it stays empty.
class TrackShelfSection extends StatelessWidget {
  final ResolvedShelf shelf;
  final bool loading;

  /// Overrides the shelf's own title.
  final String? title;
  final Future<List<RecTrack>> Function(int page)? loadMore;

  const TrackShelfSection({
    super.key,
    required this.shelf,
    required this.loading,
    this.title,
    this.loadMore,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: shelf,
      builder: (context, _) {
        if (!shelf.hasData) {
          return loading
              ? const ShelfSkeleton.cards()
              : const SizedBox.shrink();
        }
        final cards = trackCards(context, shelf);
        final hasUnpreviewed = shelf.limit != null &&
            (shelf.shelf?.tracks.length ?? 0) > shelf.limit!;
        if (cards.isEmpty && !shelf.isResolving && !hasUnpreviewed) {
          return const SizedBox.shrink();
        }
        final str = AppStrings.of(context);
        return ShelfSection(
          title: str.localizeShelfTitle(title ?? shelf.title),
          subtitle: str.localizeShelfSubtitle(shelf.subtitle),
          height: kCardRowHeight,
          onSeeAll: () => openMix(context, shelf, loadMore: loadMore),
          children: cards.isNotEmpty
              ? cards
              : [
                  Center(
                    child: OutlinedButton(
                      onPressed: () => openMix(context, shelf, loadMore: loadMore),
                      child: Text(str.exploreAllTracks),
                    ),
                  ),
                ],
        );
      },
    );
  }
}

/// "Fans who like <artist> also like": round artist cards. Tapping one starts
/// a radio from that artist's first playable top track.
class FansSection extends StatelessWidget {
  final RecShelf shelf;
  final String? artist;
  const FansSection({super.key, required this.shelf, this.artist});

  Future<void> _radio(BuildContext context, String artist) async {
    final recs = context.read<RecommendationService>();
    final player = context.read<AudioPlayerService>();
    final track = await recs.firstPlayableTopTrack(artist);
    if (!context.mounted) return;
    if (track == null) {
      AppToast.show(context, 'Couldn\'t find songs by $artist', isError: true);
      return;
    }
    await startRadioWithFeedback(context, player, track);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final artistName = artist?.trim();
    final title = (artistName != null && artistName.isNotEmpty)
        ? s.fansAlsoLike(artistName)
        : s.localizeShelfTitle(shelf.title);
    return ShelfSection(
      title: title,
      height: kCardRowHeight,
      children: [
        for (final artist in shelf.artists)
          MediaCard(
            key: ValueKey(artist.name),
            imageUrl: artist.imageUrl,
            title: artist.name,
            subtitle: s.artistRadio,
            circle: true,
            onTap: () => _radio(context, artist.name),
          ),
      ],
    );
  }
}
