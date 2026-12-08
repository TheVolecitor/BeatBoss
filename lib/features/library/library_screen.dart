import 'package:file_picker/file_picker.dart';
import '../../core/utils/platform_helper.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/navigation_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/models/models.dart';
import '../shared/track_list_tile.dart';
import '../shared/batch_download_dialog.dart';
import '../../core/utils/app_toast.dart';
import 'package:silky_scroll/silky_scroll.dart';
import '../favourites/favourites_screen.dart';
import '../downloads/downloads_screen.dart';
import '../import/playlist_import_dialog.dart';
import '../shared/addon_detail_screen.dart';
import '../../core/services/stream_cache_service.dart';
import 'cache_screen.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  // Addon State
  List<MusicLibrary> _addonLibraries = [];
  bool _isLoadingAddon = false;

  // Selected State
  MusicLibrary? _selectedLibrary;
  List<Track>? _libraryTracks;
  bool _isLocalSelected = false;

  @override
  void initState() {
    super.initState();
    _loadAddonLibraries();
    
    // Capture service to avoid context lookup after unmount
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AddonService>().addListener(_onAddonChanged);
      }
    });
  }

  @override
  void dispose() {
    // Safely remove listener - if we have access to context here, it's usually okay, 
    // but we check mounted to be sure.
    try {
      context.read<AddonService>().removeListener(_onAddonChanged);
    } catch (_) {}
    super.dispose();
  }

  void _onAddonChanged() {
    if (mounted) {
      _loadAddonLibraries();
    }
  }

  Future<void> _loadAddonLibraries() async {
    if (!mounted) return;
    
    final addonService = context.read<AddonService>();
    if (!addonService.supportsLibrary) {
      if (mounted) {
        setState(() {
          _addonLibraries = [];
          if (!_isLocalSelected && _selectedLibrary != null) {
            _selectedLibrary = null;
          }
        });
      }
      return;
    }

    if (mounted) setState(() => _isLoadingAddon = true);
    final libs = await addonService.getLibraries();

    if (!mounted) return;

    // Sort: Favourites to the top
    libs.sort((a, b) {
      bool aIsSys = addonService.isSystemLibrary(a.name);
      bool bIsSys = addonService.isSystemLibrary(b.name);
      if (aIsSys && !bIsSys) return -1;
      if (!aIsSys && bIsSys) return 1;
      return a.name.compareTo(b.name);
    });

    setState(() {
      _addonLibraries = libs;
      _isLoadingAddon = false;
    });
  }

  Future<void> _loadLibraryTracks(MusicLibrary library, bool isLocal) async {
    setState(() {
      _selectedLibrary = library;
      _isLocalSelected = isLocal;
      _libraryTracks = null;
    });

    if (mounted) {
      context.read<NavigationService>().setBackHandler(_goBack);
    }

    List<Track> tracks = [];
    if (isLocal) {
      final localService = context.read<LocalLibraryService>();
      tracks = localService.getLibraryTracks(library.id);
    } else {
      final addonService = context.read<AddonService>();
      tracks = await addonService.getLibraryTracks(library.id, limit: 1000);
    }

    if (mounted) {
      setState(() => _libraryTracks = tracks);
    }
  }

  void _goBack() {
    if (!mounted) return;
    setState(() {
      _selectedLibrary = null;
      _libraryTracks = null;
    });

    if (mounted) {
      try {
        context.read<NavigationService>().clearBackHandler();
      } catch (_) {}
    }

    // Refresh to update track counts
    if (!_isLocalSelected) {
      _loadAddonLibraries();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final addonService = context.watch<AddonService>();
    final hasAddonLibrary = addonService.supportsLibrary;
    final hasCache = context.watch<StreamCacheService>().isSupported;

    return _selectedLibrary != null
        ? _buildLibraryDetail(isDark, settings)
        : DefaultTabController(
            length: (hasAddonLibrary ? 5 : 4) + (hasCache ? 1 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
                  child: Row(
                    children: [
                      Text(
                        AppStrings.of(context).library,
                        style: TextStyle(
                          fontFamily: settings.uiStyle == AppUiStyle.mornye
                              ? 'Google Sans Flex'
                              : null,
                          color: isDark ? Colors.white : Colors.black,
                          fontSize:
                              settings.uiStyle == AppUiStyle.mornye ? 34 : 30,
                          fontWeight: FontWeight.bold,
                          letterSpacing:
                              settings.uiStyle == AppUiStyle.mornye ? -0.6 : 0,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicatorPadding: const EdgeInsets.symmetric(vertical: 4),
                    indicator: BoxDecoration(
                      color: switch (settings.uiStyle) {
                        AppUiStyle.aurora =>
                          Theme.of(context).colorScheme.primaryContainer,
                        AppUiStyle.mornye =>
                          MornyeTheme.cardBackground(isDark),
                        AppUiStyle.monolith =>
                          Theme.of(context).colorScheme.surface,
                        AppUiStyle.liquid =>
                          Theme.of(context).colorScheme.surface.withValues(alpha: 0.72),
                        AppUiStyle.beatboss => AppTheme.primaryGreen
                            .withValues(alpha: isDark ? 0.18 : 0.14),
                      },
                      borderRadius: BorderRadius.circular(
                        switch (settings.uiStyle) {
                          AppUiStyle.monolith => 0.0,
                          AppUiStyle.mornye => 10.0,
                          AppUiStyle.liquid => 16.0,
                          AppUiStyle.aurora || AppUiStyle.beatboss => 20.0,
                        },
                      ),
                      border: settings.uiStyle == AppUiStyle.aurora
                          ? null
                          : Border.all(
                              color: settings.uiStyle == AppUiStyle.mornye
                                  ? MornyeTheme.hairlineBorder(isDark)
                                  : AppTheme.primaryGreen
                                      .withValues(alpha: 0.45),
                              width:
                                  settings.uiStyle == AppUiStyle.mornye ? 0.6 : 1,
                            ),
                    ),
                    labelColor: switch (settings.uiStyle) {
                      AppUiStyle.aurora =>
                        Theme.of(context).colorScheme.onPrimaryContainer,
                      AppUiStyle.mornye => isDark ? Colors.white : Colors.black,
                      AppUiStyle.monolith =>
                        Theme.of(context).colorScheme.primary,
                      AppUiStyle.liquid =>
                        Theme.of(context).colorScheme.primary,
                      AppUiStyle.beatboss => AppTheme.primaryGreen,
                    },
                    unselectedLabelColor:
                        isDark ? Colors.white60 : Colors.black54,
                    labelStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5),
                    unselectedLabelStyle: const TextStyle(
                        fontWeight: FontWeight.w500, fontSize: 13.5),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 16),
                    dividerColor: Colors.transparent,
                    splashBorderRadius: BorderRadius.circular(20),
                    tabs: [
                      Tab(height: 36, text: AppStrings.of(context).likedSongs),
                      if (hasAddonLibrary)
                        Tab(height: 36, text: AppStrings.of(context).cloud),
                      Tab(height: 36, text: AppStrings.of(context).playlists),
                      Tab(height: 36, text: AppStrings.of(context).albums),
                      Tab(height: 36, text: AppStrings.of(context).downloads),
                      if (hasCache)
                        Tab(height: 36, text: AppStrings.of(context).cache),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: TabBarView(
                    children: [
                      const FavouritesScreen(),
                      if (hasAddonLibrary)
                        _buildAddonLibraryList(isDark, settings),
                      _buildLocalLibraryList(isDark, settings),
                      _buildSavedAlbumsList(isDark, settings),
                      const DownloadsScreen(),
                      if (hasCache) const CacheScreen(),
                    ],
                  ),
                ),
              ],
            ),
          );
  }

  // ========== LOCAL LIBRARY LIST ==========
  Widget _buildLocalLibraryList(bool isDark, SettingsService settings) {
    final localService = context.watch<LocalLibraryService>();
    final libs = localService.getLibraries();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (settings.uiStyle == AppUiStyle.liquid)
                GlassButton.custom(
                  onTap: () => _showCreateLibraryDialog(isLocal: true),
                  style: GlassButtonStyle.prominent,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 19),
                  height: 38,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(CupertinoIcons.add, size: 17),
                        const SizedBox(width: 6),
                        Text(
                          AppStrings.of(context).newPlaylist,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: () => _showCreateLibraryDialog(isLocal: true),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(AppStrings.of(context).newPlaylist),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              PopupMenuButton<String>(
                onSelected: (choice) async {
                  final s = AppStrings.of(context);
                  if (choice == 'json') {
                    final imported = await localService.importLibraries();
                    if (mounted && imported > 0) {
                      AppToast.show(context, s.importedPlaylistsCount(imported));
                    }
                  } else if (choice == 'url_csv') {
                    if (mounted) PlaylistImportDialog.show(context);
                  }
                },
                itemBuilder: (ctx) {
                  final s = AppStrings.of(ctx);
                  return [
                    PopupMenuItem(
                      value: 'url_csv',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.table_chart_outlined, size: 18),
                        title: Text(s.importCsvOrUrl),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'json',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.data_object_rounded, size: 18),
                        title: Text(s.importJsonBackup),
                      ),
                    ),
                  ];
                },
                child: IgnorePointer(
                  child: OutlinedButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: Text(AppStrings.of(context).importLabel),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white70 : Colors.black87,
                      side: BorderSide(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.14),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20)),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (choice) async {
                  final s = AppStrings.of(context);
                  final path = choice == 'csv'
                      ? await localService.exportLibrariesCsv()
                      : await localService.exportLibraries();
                  if (mounted && path != null) {
                    AppToast.show(context, s.exportedToPath(path));
                  }
                },
                itemBuilder: (ctx) {
                  final s = AppStrings.of(ctx);
                  return [
                    PopupMenuItem(
                      value: 'csv',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.table_chart_outlined, size: 18),
                        title: Text(s.exportAllCsv),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'json',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.data_object_rounded, size: 18),
                        title: Text(s.exportJsonBackup),
                      ),
                    ),
                  ];
                },
                child: IgnorePointer(
                  child: OutlinedButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.file_upload_outlined, size: 18),
                    label: Text(AppStrings.of(context).exportLabel),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? Colors.white70 : Colors.black87,
                      side: BorderSide(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.14),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20)),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: libs.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.library_music_outlined,
                          size: 48,
                          color: isDark ? Colors.white24 : Colors.black26,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          AppStrings.of(context).noLocalPlaylistsYet,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white54 : Colors.black54),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppStrings.of(context).createOrImportPlaylistHint,
                          style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.white38 : Colors.black38),
                        ),
                      ],
                    ),
                  )
                : SilkyScroll(
                    builder: (context, controller, physics, _) =>
                        ListView.builder(
                      controller: controller,
                      physics: physics,
                      itemCount: libs.length,
                      itemBuilder: (context, index) => _buildLibraryItem(
                        libs[index],
                        isDark,
                        true,
                        settings,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ========== ADDON LIBRARY LIST ==========
  Widget _buildAddonLibraryList(bool isDark, SettingsService settings) {
    final supportsCloud = context.watch<AddonService>().supportsLibrary;
    final s = AppStrings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: [
              if (settings.uiStyle == AppUiStyle.liquid)
                GlassButton.custom(
                  onTap: supportsCloud
                      ? () => _showCreateLibraryDialog(isLocal: false)
                      : () => _showCreateLibraryDialog(isLocal: true),
                  style: GlassButtonStyle.prominent,
                  shape: const LiquidRoundedSuperellipse(borderRadius: 19),
                  height: 38,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(CupertinoIcons.add, size: 17),
                        const SizedBox(width: 6),
                        Text(
                          supportsCloud
                              ? s.newCloudPlaylist
                              : s.newLocalPlaylist,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: supportsCloud
                      ? () => _showCreateLibraryDialog(isLocal: false)
                      : () => _showCreateLibraryDialog(isLocal: true),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                      supportsCloud ? s.newCloudPlaylist : s.newLocalPlaylist),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                color: isDark ? Colors.white60 : Colors.black54,
                tooltip: s.refreshCloudLibrary,
                onPressed: _loadAddonLibraries,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _isLoadingAddon
                ? Center(
                    child: CircularProgressIndicator(
                        color: AppTheme.primaryGreen))
                : _addonLibraries.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 48,
                              color: isDark ? Colors.white24 : Colors.black26,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.noCloudPlaylistsFound,
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      isDark ? Colors.white54 : Colors.black54),
                            ),
                          ],
                        ),
                      )
                    : SilkyScroll(
                        builder: (context, controller, physics, _) =>
                            ListView.builder(
                          controller: controller,
                          physics: physics,
                          itemCount: _addonLibraries.length,
                          itemBuilder: (context, index) => _buildLibraryItem(
                            _addonLibraries[index],
                            isDark,
                            false,
                            settings,
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedAlbumsList(bool isDark, SettingsService settings) {
    final localService = context.watch<LocalLibraryService>();
    final albums = localService.getSavedAlbums();
    final radius = BorderRadius.circular(
      settings.uiStyle == AppUiStyle.aurora
          ? 16
          : (settings.uiStyle == AppUiStyle.mornye
              ? MornyeTheme.radiusCard
              : settings.cardRadius),
    );

    if (albums.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.album_outlined,
              size: 48,
              color: isDark ? Colors.white24 : Colors.black26,
            ),
            const SizedBox(height: 12),
            Text(
              'No saved albums yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white54 : Colors.black54,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Open any album and tap Save to keep it here',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white38 : Colors.black38,
              ),
            ),
          ],
        ),
      );
    }

    if (settings.uiStyle == AppUiStyle.aurora ||
        settings.uiStyle == AppUiStyle.mornye) {
      final isAurora = settings.uiStyle == AppUiStyle.aurora;
      final scheme = Theme.of(context).colorScheme;
      return SilkyScroll(
        builder: (context, controller, physics, _) => GridView.builder(
          controller: controller,
          physics: physics,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 190,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 0.78,
          ),
          itemCount: albums.length,
          itemBuilder: (context, index) {
            final album = albums[index];
            final id = (album['id'] as String?) ?? '';
            final addonId = (album['addonId'] as String?) ?? '';
            final title = (album['title'] as String?) ?? 'Album';
            final artist = album['artist'] as String?;
            final artworkUrl = album['artworkUrl'] as String?;

            void openAlbum() => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddonDetailScreen(
                      id: id,
                      type: AddonDetailType.album,
                      addonId: addonId,
                      initialTitle: title,
                      initialArtwork: artworkUrl,
                    ),
                  ),
                );

            final cover = ClipRRect(
              borderRadius: BorderRadius.circular(isAurora ? 16 : 10),
              child: AspectRatio(
                aspectRatio: 1,
                child: artworkUrl != null && artworkUrl.isNotEmpty
                    ? Image.network(artworkUrl, fit: BoxFit.cover)
                    : Container(
                        color: isDark ? Colors.white10 : Colors.black12,
                        child: const Icon(Icons.album_rounded, size: 42),
                      ),
              ),
            );

            if (isAurora) {
              return Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  onTap: openAlbum,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        cover,
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        if (artist != null && artist.isNotEmpty)
                          Text(
                            artist,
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
              );
            }

            return GestureDetector(
              onTap: openAlbum,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: MornyeTheme.hairlineBorder(isDark),
                        width: 0.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.45 : 0.14),
                          blurRadius: 12,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: cover,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  if (artist != null && artist.isNotEmpty)
                    Text(
                      artist,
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
            );
          },
        ),
      );
    }

    return SilkyScroll(
      builder: (context, controller, physics, _) => ListView.builder(
        controller: controller,
        physics: physics,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final album = albums[index];
          final id = (album['id'] as String?) ?? '';
          final addonId = (album['addonId'] as String?) ?? '';
          final title = (album['title'] as String?) ?? 'Album';
          final artist = album['artist'] as String?;
          final artworkUrl = album['artworkUrl'] as String?;
          final rawTracks = (album['tracks'] as List?) ?? const [];

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: AppTheme.cardBackground(isDark, settings.uiStyle),
              borderRadius: radius,
              border: Border.all(
                color: settings.uiStyle == AppUiStyle.mornye
                    ? MornyeTheme.hairlineBorder(isDark)
                    : (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.06),
              ),
            ),
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: artworkUrl != null && artworkUrl.isNotEmpty
                      ? Image.network(
                          artworkUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              _fallbackArtBox(isDark, true, false),
                        )
                      : _fallbackArtBox(isDark, true, false),
                ),
              ),
              title: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                [
                  if (artist != null && artist.isNotEmpty) artist,
                  AppStrings.of(context).nSongs(rawTracks.length),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? Colors.white54 : Colors.black54,
                  fontSize: 12.5,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rawTracks.isNotEmpty)
                    IconButton(
                      icon: Icon(
                        Icons.play_arrow_rounded,
                        color: AppTheme.primaryGreen,
                      ),
                      onPressed: () {
                        final tracks = rawTracks
                            .whereType<Map>()
                            .map((e) =>
                                Track.fromJson(Map<String, dynamic>.from(e)))
                            .toList();
                        if (tracks.isNotEmpty) {
                          context.read<AudioPlayerService>().playAll(tracks);
                        }
                      },
                    ),
                  IconButton(
                    icon: Icon(
                      Icons.bookmark_remove_outlined,
                      size: 20,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                    onPressed: () => localService.removeSavedAlbum(id),
                  ),
                ],
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AddonDetailScreen(
                    id: id,
                    type: AddonDetailType.album,
                    addonId: addonId,
                    initialTitle: title,
                    initialArtwork: artworkUrl,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCollageOrIcon(
      MusicLibrary lib, bool isDark, bool isLocal, bool isSystem) {
    final customPath = isLocal
        ? context.read<LocalLibraryService>().getLibraryArtwork(lib.id)
        : null;
    if (!kIsWeb &&
        customPath != null &&
        customPath.isNotEmpty &&
        PlatformHelper.fileExists(customPath)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 52,
          height: 52,
          child: PlatformHelper.buildLocalFileImage(
            customPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                _fallbackArtBox(isDark, isLocal, isSystem),
          ),
        ),
      );
    }
    final covers = isLocal
        ? context
            .read<LocalLibraryService>()
            .getLibraryTracks(lib.id)
            .map((t) => t.displayImage)
            .where((u) => u.isNotEmpty)
            .take(4)
            .toList()
        : const <String>[];

    if (covers.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 52,
          height: 52,
          child: covers.length < 4
              ? Image.network(
                  covers.first,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _fallbackArtBox(
                      isDark, isLocal, isSystem),
                )
              : GridView.count(
                  crossAxisCount: 2,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  children: [
                    for (final c in covers)
                      Image.network(
                        c,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.06),
                        ),
                      ),
                  ],
                ),
        ),
      );
    }
    return _fallbackArtBox(isDark, isLocal, isSystem);
  }

  Widget _fallbackArtBox(bool isDark, bool isLocal, bool isSystem) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        isLocal
            ? Icons.queue_music_rounded
            : (isSystem ? Icons.favorite_rounded : Icons.cloud_outlined),
        color: isSystem
            ? AppTheme.primaryGreen
            : (isDark ? Colors.white70 : Colors.black54),
        size: 24,
      ),
    );
  }

  Widget _buildLibraryItem(
      MusicLibrary lib, bool isDark, bool isLocal, SettingsService settings) {
    final addonService = context.read<AddonService>();
    final isSystem = !isLocal && addonService.isSystemLibrary(lib.name);
    final radius = BorderRadius.circular(
      settings.uiStyle == AppUiStyle.aurora
          ? 16
          : (settings.uiStyle == AppUiStyle.mornye
              ? MornyeTheme.radiusCard
              : settings.cardRadius),
    );
    final s = AppStrings.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground(isDark, settings.uiStyle),
        borderRadius: radius,
        border: Border.all(
          color: settings.uiStyle == AppUiStyle.mornye
              ? MornyeTheme.hairlineBorder(isDark)
              : (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => _loadLibraryTracks(lib, isLocal),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                _buildCollageOrIcon(lib, isDark, isLocal, isSystem),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lib.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black,
                          fontWeight: FontWeight.w600,
                          fontSize: 15.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          isLocal ? s.localPlaylistLabel : s.cloudPlaylistLabel,
                          if (lib.trackCount != null)
                            s.nSongs(lib.trackCount!),
                        ].join(' · '),
                        style: TextStyle(
                          color: isDark ? Colors.white54 : Colors.black54,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isSystem)
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                    onSelected: (value) async {
                      if (value == 'rename') {
                        _showEditLibraryDialog(lib, isLocal);
                      } else if (value == 'change_cover' && isLocal) {
                        final res = await FilePicker.platform.pickFiles(
                          type: FileType.image,
                        );
                        final path = res?.files.single.path;
                        if (path != null && mounted) {
                          await context
                              .read<LocalLibraryService>()
                              .setLibraryArtwork(lib.id, path);
                        }
                      } else if (value == 'reset_cover' && isLocal) {
                        await context
                            .read<LocalLibraryService>()
                            .setLibraryArtwork(lib.id, null);
                      } else if (value == 'export_csv') {
                        final tracks = isLocal
                            ? context
                                .read<LocalLibraryService>()
                                .getLibraryTracks(lib.id)
                            : await context
                                .read<AddonService>()
                                .getLibraryTracks(lib.id);
                        if (!mounted) return;
                        final path = await context
                            .read<LocalLibraryService>()
                            .exportPlaylistCsv(lib.name, tracks);
                        if (mounted && path != null) {
                          AppToast.show(context, s.exportedToPath(path));
                        }
                      } else if (value == 'delete') {
                        _confirmDeleteLibrary(lib, isLocal);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'export_csv',
                        child: Row(
                          children: [
                            const Icon(Icons.table_chart_outlined, size: 18),
                            const SizedBox(width: 10),
                            Text(s.exportCsv),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'rename',
                        child: Row(
                          children: [
                            const Icon(Icons.edit_outlined, size: 18),
                            const SizedBox(width: 10),
                            Text(s.renameLabel),
                          ],
                        ),
                      ),
                      if (isLocal)
                        const PopupMenuItem(
                          value: 'change_cover',
                          child: Row(
                            children: [
                              Icon(Icons.image_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Change cover'),
                            ],
                          ),
                        ),
                      if (isLocal &&
                          context
                                  .read<LocalLibraryService>()
                                  .getLibraryArtwork(lib.id) !=
                              null)
                        const PopupMenuItem(
                          value: 'reset_cover',
                          child: Row(
                            children: [
                              Icon(Icons.hide_image_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Reset cover'),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            const Icon(Icons.delete_outline,
                                size: 18, color: Colors.redAccent),
                            const SizedBox(width: 10),
                            Text(s.deleteLabel,
                                style: const TextStyle(color: Colors.redAccent)),
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ========== LIBRARY DETAILS ==========
  Widget _buildLibraryDetail(bool isDark, SettingsService settings) {
    final player = context.read<AudioPlayerService>();
    final tracks = _libraryTracks;
    final hasTracks = tracks != null && tracks.isNotEmpty;
    final s = AppStrings.of(context);
    final totalSecs = tracks?.fold<int>(
            0,
            (sum, t) =>
                sum +
                ((t.duration ?? 0) > 10000
                    ? (t.duration! ~/ 1000)
                    : (t.duration ?? 0))) ??
        0;
    final mins = totalSecs ~/ 60;
    final hrs = mins ~/ 60;
    final durLabel = hrs > 0
        ? '${hrs}h ${mins % 60}m'
        : (mins > 0 ? '$mins min' : '');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                color: isDark ? Colors.white : Colors.black,
                onPressed: _goBack,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selectedLibrary!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        _isLocalSelected
                            ? s.localPlaylistLabel
                            : s.cloudPlaylistLabel,
                        if (tracks != null) s.nSongs(tracks.length),
                        if (durLabel.isNotEmpty) durLabel,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hasTracks) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () => player.playAll(tracks),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(s.playLabel),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    player.playAllShuffled(tracks);
                  },
                  icon: const Icon(Icons.shuffle_rounded, size: 18),
                  label: Text(s.shuffleLabel),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? Colors.white : Colors.black,
                    side: BorderSide(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.16),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.download_rounded),
                  color: isDark ? Colors.white70 : Colors.black54,
                  tooltip: s.downloadAll,
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (context) => BatchDownloadDialog(tracks: tracks),
                    );
                  },
                ),
                if (_isLocalSelected)
                  IconButton(
                    icon: const Icon(Icons.cloud_upload_outlined),
                    color: AppTheme.primaryGreen,
                    tooltip: s.syncToCloud,
                    onPressed: () => _handleSync(context, tracks),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Expanded(
            child: tracks == null
                ? Center(
                    child: CircularProgressIndicator(
                        color: AppTheme.primaryGreen))
                : tracks.isEmpty
                    ? Center(
                        child: Text(
                          s.noTracksInPlaylist,
                          style: TextStyle(
                              color: isDark ? Colors.white54 : Colors.black45),
                        ),
                      )
                    : SilkyScroll(
                        builder: (context, controller, physics, _) =>
                            ListView.builder(
                          controller: controller,
                          physics: physics,
                          itemCount: tracks.length,
                          itemBuilder: (context, index) {
                            return TrackListTile(
                              track: tracks[index],
                              tracks: tracks,
                              index: index,
                              libraryId: _selectedLibrary!.id,
                              onPlay: () =>
                                  player.playAll(tracks.sublist(index)),
                              onRemove: () => _removeTrackFromLibrary(index),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  // ========== DIALOGS ==========

  void _showCreateLibraryDialog({required bool isLocal}) {
    final controller = TextEditingController();
    final s = AppStrings.of(context);

    showDialog(
      context: context,
      builder: (dialogContext) {
        Future<void> submit() async {
          final name = controller.text.trim();
          if (name.isEmpty) return;
          if (isLocal) {
            await context.read<LocalLibraryService>().createLibrary(name);
            if (mounted) Navigator.pop(dialogContext);
          } else {
            final ok = await context.read<AddonService>().createLibrary(name);
            if (mounted) {
              Navigator.pop(dialogContext);
              if (ok) {
                _loadAddonLibraries();
              } else {
                AppToast.show(
                  context,
                  s.createCloudLibError,
                  isError: true,
                );
              }
            }
          }
        }

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.add_box, color: AppTheme.primaryGreen),
              const SizedBox(width: 10),
              Text(isLocal ? s.newLocalPlaylist : s.newCloudPlaylist),
            ],
          ),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(labelText: s.libraryNameLabel),
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(s.cancel),
            ),
            ElevatedButton(
              onPressed: submit,
              child: Text(s.createLabel),
            ),
          ],
        );
      },
    );
  }

  void _showEditLibraryDialog(MusicLibrary lib, bool isLocal) {
    final controller = TextEditingController(text: lib.name);
    final s = AppStrings.of(context);

    showDialog(
      context: context,
      builder: (dialogContext) {
        Future<void> submit() async {
          final name = controller.text.trim();
          if (name.isEmpty) return;
          if (isLocal) {
            await context
                .read<LocalLibraryService>()
                .updateLibrary(lib.id, name);
          } else {
            await context
                .read<AddonService>()
                .updateLibrary(lib.id, name: name);
          }
          if (mounted) {
            Navigator.pop(dialogContext);
            if (!isLocal) _loadAddonLibraries();
          }
        }

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.edit, color: AppTheme.primaryGreen),
              const SizedBox(width: 10),
              Text(s.editLibrary),
            ],
          ),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(labelText: s.libraryNameLabel),
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(s.cancel),
            ),
            ElevatedButton(
              onPressed: submit,
              child: Text(s.saveLabel),
            ),
          ],
        );
      },
    );
  }

  void _confirmDeleteLibrary(MusicLibrary lib, bool isLocal) {
    final s = AppStrings.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.deleteLibraryTitle),
        content: Text(s.deleteLibraryConfirm(lib.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              if (isLocal) {
                await context.read<LocalLibraryService>().deleteLibrary(lib.id);
              } else {
                await context.read<AddonService>().deleteLibrary(lib.id);
              }
              if (mounted) {
                Navigator.pop(dialogContext);
                if (!isLocal) _loadAddonLibraries();
              }
            },
            child: Text(s.deleteLabel),
          ),
        ],
      ),
    );
  }

  void _removeTrackFromLibrary(int index) async {
    final track = _libraryTracks![index];
    final s = AppStrings.of(context);
    bool success = false;

    if (_isLocalSelected) {
      final localService = context.read<LocalLibraryService>();
      success = await localService.removeTrackFromLibrary(_selectedLibrary!.id, track.id);
    } else {
      final addonService = context.read<AddonService>();
      success = await addonService.removeTrackFromLibrary(_selectedLibrary!.id, track.id);
    }

    if (success && mounted) {
      setState(() {
        _libraryTracks!.removeAt(index);
      });
      AppToast.show(context, s.removedFromLibrary(track.title));
    }
  }

  Future<void> _handleSync(BuildContext context, List<Track> tracks) async {
    final addonService = context.read<AddonService>();
    final s = AppStrings.of(context);

    if (!addonService.supportsLibrary) {
      AppToast.show(context, s.noCloudSyncAddon, isError: true);
      return;
    }

    if (!context.mounted) return;
    AppToast.show(context, s.startingSync);

    // Get libraries from addon
    final libraries = await addonService.getLibraries();
    
    if (!context.mounted) return;

    if (libraries.isEmpty) {
      // Create a default "My Library" library if none exists
      final success = await addonService.createLibrary('My Library');
      if (success) {
        final newLibs = await addonService.getLibraries();
        if (newLibs.isNotEmpty) {
          await _performSync(context, newLibs.first.id, tracks);
        }
      } else {
        AppToast.show(context, s.failedCreateCloudLib, isError: true);
      }
    } else {
      // Sync to the first library found
      await _performSync(context, libraries.first.id, tracks);
    }
  }

  Future<void> _performSync(BuildContext context, String libraryId, List<Track> tracks) async {
    final addonService = context.read<AddonService>();
    final s = AppStrings.of(context);
    final success = await addonService.addTracksToLibrary(libraryId, tracks);
    
    if (context.mounted) {
      AppToast.show(
        context,
        success ? s.syncSuccessful : s.syncFailed,
        isError: !success,
      );
    }
  }
}
