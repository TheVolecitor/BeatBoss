import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/models/models.dart';

import '../shared/track_list_tile.dart';
import '../shared/expandable_search_button.dart';
import '../shared/batch_download_dialog.dart';
import '../../core/services/addon_service.dart';
import '../../core/utils/app_toast.dart';
import 'package:silky_scroll/silky_scroll.dart';

/// Favourites Screen - display liked songs from local storage
class FavouritesScreen extends StatefulWidget {
  const FavouritesScreen({super.key});

  @override
  State<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends State<FavouritesScreen> {
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    // Refresh favourites when the screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<LocalLibraryService>().getFavourites();
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final localLibrary = context.watch<LocalLibraryService>();
    final player = context.read<AudioPlayerService>();
    final isDark = settings.isDarkMode;
    
    final allFavourites = localLibrary.getFavourites();
    final q = _searchQuery.trim().toLowerCase();
    final favourites = q.isEmpty
        ? allFavourites
        : allFavourites
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                (t.albumTitle?.toLowerCase().contains(q) ?? false))
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ExpandableSearchButton(
                hintText: 'Search favourites...',
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
              const SizedBox(width: 4),
              if (favourites.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded),
                  iconSize: 40,
                  color: AppTheme.primaryGreen,
                  onPressed: () => player.playAll(favourites),
                ),
              IconButton(
                icon: const Icon(Icons.download_rounded),
                color: isDark ? Colors.white70 : Colors.black54,
                tooltip: AppStrings.of(context).downloadAllFavourites,
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (context) => BatchDownloadDialog(tracks: favourites),
                  );
                },
              ),
              // Cloud Sync Button
              IconButton(
                icon: const Icon(Icons.cloud_upload_rounded),
                color: AppTheme.primaryGreen,
                tooltip: AppStrings.of(context).syncToCloud,
                onPressed: () => _handleSync(context, favourites),
              ),
            ],
          ),
        ),
        
        Expanded(
          child: favourites.isEmpty
              ? _buildEmptyState(isDark)
              : SilkyScroll(
                  builder: (context, controller, physics, _) => ListView.builder(
                    controller: controller,
                    physics: physics,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    itemCount: favourites.length,
                    itemBuilder: (context, index) {
                      return TrackListTile(
                        track: favourites[index],
                        tracks: favourites,
                        index: index,
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _handleSync(BuildContext context, List<Track> favourites) async {
    final addonService = context.read<AddonService>();
    
    if (!addonService.supportsLibrary) {
      AppToast.show(context, 'No cloud sync addon active', isError: true);
      return;
    }

    // Sync is now path-based (personalized URLs), no in-app auth needed.
    
    // Show loading or progress
    if (!context.mounted) return;
    AppToast.show(context, 'Starting sync...');

    // Get libraries from addon
    final libraries = await addonService.getLibraries();
    
    if (!context.mounted) return;

    if (libraries.isEmpty) {
      // Create a default "My Favourites" library if none exists
      final success = await addonService.createLibrary('My Favourites');
      if (success) {
        // Retry fetch
        final newLibs = await addonService.getLibraries();
        if (newLibs.isNotEmpty) {
          await _performSync(context, newLibs.first.id, favourites);
        }
      } else {
        AppToast.show(context, 'Failed to create cloud library', isError: true);
      }
    } else {
      // For now, sync to the first library found
      await _performSync(context, libraries.first.id, favourites);
    }
  }

  Future<void> _performSync(BuildContext context, String libraryId, List<Track> tracks) async {
    final addonService = context.read<AddonService>();
    final success = await addonService.addTracksToLibrary(libraryId, tracks);
    
    if (context.mounted) {
      AppToast.show(
        context,
        success ? 'Sync successful!' : 'Sync failed',
        isError: !success,
      );
    }
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.favorite_border,
            size: 80,
            color: isDark ? Colors.white24 : Colors.black26,
          ),
          const SizedBox(height: 20),
          Text(
            AppStrings.of(context).noLikedSongsYet,
            style: TextStyle(
              color: isDark ? Colors.white54 : Colors.black45,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.of(context).likeSongsHint,
            style: TextStyle(
              color: isDark ? Colors.white30 : Colors.black38,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}
