import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/stream_cache_service.dart';
import '../../core/utils/app_toast.dart';
import '../shared/expandable_search_button.dart';
import '../shared/track_list_tile.dart';

String _formatBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes >= 1024 * mb) {
    return '${(bytes / (1024 * mb)).toStringAsFixed(1)} GB';
  }
  return '${(bytes / mb).toStringAsFixed(1)} MB';
}

/// The songs the player has cached while you listened. Only those songs are
/// listed, and playing one plays through the list.
class CacheScreen extends StatefulWidget {
  const CacheScreen({super.key});

  @override
  State<CacheScreen> createState() => _CacheScreenState();
}

class _CacheScreenState extends State<CacheScreen> {
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    final cache = context.watch<StreamCacheService>();
    final enabled =
        context.select<SettingsService, bool>((s) => s.localCacheEnabled);
    final scheme = Theme.of(context).colorScheme;
    final allTracks = cache.cachedTracks;
    final q = _searchQuery.trim().toLowerCase();
    final tracks = q.isEmpty
        ? allTracks
        : allTracks
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                (t.albumTitle?.toLowerCase().contains(q) ?? false))
            .toList();
    final s = AppStrings.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SilkyScroll(
        builder: (context, controller, physics, _) => CustomScrollView(
          controller: controller,
          physics: physics,
          slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s.nSongs(tracks.length)} · ${_formatBytes(cache.usedBytes)}',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  ExpandableSearchButton(
                    hintText: 'Search cache...',
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                  const SizedBox(width: 8),
                  if (tracks.isNotEmpty)
                    ElevatedButton.icon(
                      onPressed: () =>
                          context.read<AudioPlayerService>().playAll(tracks),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(s.playAll),
                    ),
                ],
              ),
            ),
          ),
          if (!enabled)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  s.cachingOffNotice,
                  style:
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                ),
              ),
            ),
          if (tracks.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.storage_outlined,
                        size: 64,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.5)),
                    const SizedBox(height: 15),
                    Text(s.noCachedSongsYet,
                        style: TextStyle(
                            color: scheme.onSurfaceVariant, fontSize: 16)),
                  ],
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final track = tracks[index];
                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    child: TrackListTile(
                      key: ValueKey(StreamCacheService.keyFor(track)),
                      track: track,
                      tracks: tracks,
                      index: index,
                      removeLabel: s.removeFromCache,
                      onRemove: () {
                        if (!cache.remove(track)) {
                          AppToast.show(
                            context,
                            s.cannotRemoveWhilePlaying,
                            isError: true,
                          );
                        }
                      },
                      onPlay: () => context
                          .read<AudioPlayerService>()
                          .playAll(tracks, startIndex: index),
                    ),
                  );
                },
                childCount: tracks.length,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ),
      ),
    );
  }
}
