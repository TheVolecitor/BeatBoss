import 'package:file_picker/file_picker.dart';
import '../../core/utils/platform_helper.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_theme.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/local_folder_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/navigation_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/models/models.dart';
import '../shared/track_list_tile.dart';
import '../shared/tv_focus_style.dart';
import '../shared/expandable_search_button.dart';
import '../shared/batch_download_dialog.dart';
import '../../core/utils/app_toast.dart';
import 'package:silky_scroll/silky_scroll.dart';
import '../favourites/favourites_screen.dart';
import '../downloads/downloads_screen.dart';
import '../import/playlist_import_dialog.dart';
import '../shared/addon_detail_screen.dart';
import '../../core/services/stream_cache_service.dart';
import 'cache_screen.dart';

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
  String? _selectedSection;
  LocalFolderEntry? _selectedLocalFolder;
  MusicLibrary? _selectedLibrary;
  List<Track>? _libraryTracks;
  bool _isLocalSelected = false;
  bool _reorderingHub = false;
  bool _reorderingPlaylists = false;
  String? _selectedPlaylistFolderId;
  String _detailSearchQuery = '';
  String _folderSearchQuery = '';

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
      _detailSearchQuery = '';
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

  void _openSection(String section) {
    setState(() {
      _selectedSection = section;
      _selectedLocalFolder = null;
      _selectedPlaylistFolderId = null;
      _selectedLibrary = null;
      _libraryTracks = null;
      _reorderingPlaylists = false;
    });
    if (mounted) {
      context.read<NavigationService>().setBackHandler(_goBack);
    }
  }

  void _openPlaylistFolder(String folderId) {
    setState(() {
      _selectedPlaylistFolderId = folderId;
      _reorderingPlaylists = false;
    });
    if (mounted) {
      context.read<NavigationService>().setBackHandler(_goBack);
    }
  }

  void _openLocalFolder(LocalFolderEntry folder) {
    setState(() {
      _selectedLocalFolder = folder;
    });
    if (mounted) {
      context.read<NavigationService>().setBackHandler(_goBack);
    }
  }

  void _goBack() {
    if (!mounted) return;
    if (_selectedLibrary != null) {
      final wasAddon = !_isLocalSelected;
      setState(() {
        _selectedLibrary = null;
        _libraryTracks = null;
      });
      if (_selectedSection == null) {
        try {
          context.read<NavigationService>().clearBackHandler();
        } catch (_) {}
      }
      if (wasAddon) {
        _loadAddonLibraries();
      }
      return;
    }

    if (_selectedLocalFolder != null) {
      setState(() {
        _selectedLocalFolder = null;
      });
      return;
    }

    if (_selectedPlaylistFolderId != null) {
      setState(() {
        _selectedPlaylistFolderId = null;
        _reorderingPlaylists = false;
      });
      return;
    }

    if (_selectedSection != null) {
      setState(() {
        _selectedSection = null;
      });
      try {
        context.read<NavigationService>().clearBackHandler();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final addonService = context.watch<AddonService>();
    final hasAddonLibrary = addonService.supportsLibrary;
    final hasCache = context.watch<StreamCacheService>().isSupported;

    if (_selectedLibrary != null) {
      return _buildLibraryDetail(isDark, settings);
    }
    if (_selectedLocalFolder != null) {
      return _buildLocalFolderDetail(isDark, settings, _selectedLocalFolder!);
    }
    if (_selectedPlaylistFolderId != null) {
      return _buildPlaylistFolderDetail(
          isDark, settings, _selectedPlaylistFolderId!);
    }
    if (_selectedSection != null) {
      return _buildSectionView(
        isDark,
        settings,
        _selectedSection!,
        hasAddonLibrary: hasAddonLibrary,
        hasCache: hasCache,
      );
    }

    return _buildLibraryHub(
      isDark,
      settings,
      hasAddonLibrary: hasAddonLibrary,
      hasCache: hasCache,
    );
  }

  Widget _buildLibraryHub(
    bool isDark,
    SettingsService settings, {
    required bool hasAddonLibrary,
    required bool hasCache,
  }) {
    final s = AppStrings.of(context);
    final localLib = context.watch<LocalLibraryService>();
    final localFolders = context.watch<LocalFolderService>();
    final streamCache = context.watch<StreamCacheService>();

    final favCount = localLib.getFavourites().length;
    final playlistCount = localLib.getLibraries().length;
    final albumCount = localLib.getSavedAlbums().length;
    final downloadCount = settings.downloadedCount;
    final folderCount = localFolders.folders.length;
    final localTrackCount = localFolders.totalTrackCount;
    final topPad = MediaQuery.paddingOf(context).top;

    final items = <_LibrarySectionItem>[
      _LibrarySectionItem(
        id: 'favourites',
        icon: Icons.favorite_rounded,
        title: s.likedSongs,
        subtitle: '$favCount ${favCount == 1 ? 'track' : 'tracks'}',
        accent: Colors.pinkAccent,
      ),
      _LibrarySectionItem(
        id: 'playlists',
        icon: Icons.queue_music_rounded,
        title: s.playlists,
        subtitle:
            '$playlistCount ${playlistCount == 1 ? 'playlist' : 'playlists'}',
      ),
      _LibrarySectionItem(
        id: 'albums',
        icon: Icons.album_rounded,
        title: s.albums,
        subtitle: '$albumCount ${albumCount == 1 ? 'album' : 'albums'}',
      ),
      _LibrarySectionItem(
        id: 'downloads',
        icon: Icons.download_done_rounded,
        title: s.downloads,
        subtitle: '$downloadCount ${downloadCount == 1 ? 'track' : 'tracks'}',
      ),
      if (localFolders.isSupported)
        _LibrarySectionItem(
          id: 'local_folders',
          icon: Icons.folder_rounded,
          title: s.localFolders,
          subtitle: folderCount == 0
              ? s.attachLocalFoldersSub
              : '$folderCount ${folderCount == 1 ? 'folder' : 'folders'} · $localTrackCount ${localTrackCount == 1 ? 'track' : 'tracks'}',
        ),
      if (hasAddonLibrary)
        _LibrarySectionItem(
          id: 'cloud',
          icon: Icons.cloud_queue_rounded,
          title: s.cloud,
          subtitle: _isLoadingAddon
              ? 'Loading...'
              : '${_addonLibraries.length} ${_addonLibraries.length == 1 ? 'library' : 'libraries'}',
        ),
      if (hasCache)
        _LibrarySectionItem(
          id: 'cache',
          icon: Icons.cached_rounded,
          title: s.cache,
          subtitle: '${streamCache.entryCount} cached',
        ),
    ];

    final savedOrder = settings.librarySectionOrder;
    items.sort((a, b) {
      final ia = savedOrder.indexOf(a.id);
      final ib = savedOrder.indexOf(b.id);
      if (ia == -1 && ib == -1) return 0;
      if (ia == -1) return 1;
      if (ib == -1) return -1;
      return ia.compareTo(ib);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            topPad > 14 ? topPad + 6 : 24,
            20,
            14,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  settings.uiStyle == AppUiStyle.monolith
                      ? s.library.toUpperCase()
                      : s.library,
                  style: TextStyle(
                    fontFamily: settings.uiStyle == AppUiStyle.mornye
                        ? 'Google Sans Flex'
                        : settings.uiStyle == AppUiStyle.monolith
                            ? 'LexendDeca'
                            : null,
                    color: isDark ? Colors.white : Colors.black,
                    fontSize: settings.uiStyle == AppUiStyle.mornye ? 34 : 30,
                    fontWeight: FontWeight.bold,
                    letterSpacing: settings.uiStyle == AppUiStyle.mornye
                        ? -0.6
                        : (settings.uiStyle == AppUiStyle.monolith ? 1.4 : 0),
                  ),
                ),
              ),
              IconButton(
                tooltip: _reorderingHub ? s.doneLabel : 'Reorder',
                icon: Icon(
                  _reorderingHub ? Icons.check_rounded : Icons.reorder_rounded,
                  color: _reorderingHub
                      ? Theme.of(context).colorScheme.primary
                      : (isDark ? Colors.white60 : Colors.black54),
                ),
                onPressed: () =>
                    setState(() => _reorderingHub = !_reorderingHub),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              LiquidGlassTheme.scrollBottomClearance(context, base: 24),
            ),
            proxyDecorator: (child, index, animation) => Material(
              color: Colors.transparent,
              elevation: 4,
              child: child,
            ),
            itemCount: items.length,
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex -= 1;
              if (oldIndex == newIndex) return;
              final reordered = List<_LibrarySectionItem>.from(items);
              final moved = reordered.removeAt(oldIndex);
              reordered.insert(newIndex, moved);
              final visibleIds = reordered.map((e) => e.id).toList();
              final hiddenIds =
                  savedOrder.where((id) => !visibleIds.contains(id)).toList();
              settings.setLibrarySectionOrder([...visibleIds, ...hiddenIds]);
            },
            itemBuilder: (context, index) {
              final item = items[index];
              final tile = Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildLibraryMenuTile(
                  item,
                  index,
                  isDark,
                  settings.uiStyle,
                ),
              );
              return KeyedSubtree(
                key: ValueKey('lib_hub_${item.id}'),
                child: _reorderingHub
                    ? tile
                    : ReorderableDelayedDragStartListener(
                        index: index,
                        child: tile,
                      ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryMenuTile(
    _LibrarySectionItem item,
    int index,
    bool isDark,
    AppUiStyle style,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final accent = item.accent ??
        (style == AppUiStyle.beatboss ? AppTheme.primaryGreen : scheme.primary);
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.white60 : Colors.black54;

    final inner = Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: accent.withValues(
                alpha: style == AppUiStyle.monolith ? 0.14 : 0.16),
            borderRadius: BorderRadius.circular(
              style == AppUiStyle.monolith ? 0 : 12,
            ),
            border: style == AppUiStyle.monolith
                ? Border.all(color: accent.withValues(alpha: 0.4))
                : null,
          ),
          child: Icon(item.icon, color: accent, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                style == AppUiStyle.monolith
                    ? item.title.toUpperCase()
                    : item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: style == AppUiStyle.monolith
                      ? 'LexendDeca'
                      : (style == AppUiStyle.mornye
                          ? 'Google Sans Flex'
                          : null),
                  color: fg,
                  fontSize: style == AppUiStyle.monolith ? 14 : 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: style == AppUiStyle.monolith ? 0.6 : 0,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 12.5),
              ),
            ],
          ),
        ),
        if (_reorderingHub)
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Icon(Icons.drag_handle_rounded, color: muted, size: 22),
            ),
          )
        else
          Icon(
            style == AppUiStyle.liquid
                ? CupertinoIcons.chevron_forward
                : Icons.chevron_right_rounded,
            color: muted,
            size: 20,
          ),
      ],
    );

    if (style == AppUiStyle.liquid) {
      return TvFocusable(
        radius: LiquidGlassTheme.radiusMedium,
        onActivate: () => _openSection(item.id),
        child: GestureDetector(
          onTap: () => _openSection(item.id),
          child: LiquidGlassTheme.glassSurface(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            radius: LiquidGlassTheme.radiusMedium,
            child: inner,
          ),
        ),
      );
    }

    final radius = switch (style) {
      AppUiStyle.monolith => 0.0,
      AppUiStyle.mornye => 14.0,
      AppUiStyle.aurora => 16.0,
      AppUiStyle.beatboss || AppUiStyle.liquid => 14.0,
    };

    final bg = switch (style) {
      AppUiStyle.monolith => MonolithTheme.surfaceRaised(isDark),
      AppUiStyle.mornye => MornyeTheme.cardBackground(isDark),
      AppUiStyle.aurora => AuroraTheme.cardBackground(isDark, scheme.primary),
      AppUiStyle.beatboss ||
      AppUiStyle.liquid =>
        AppTheme.cardBackground(isDark, style),
    };

    final border = switch (style) {
      AppUiStyle.monolith => Border.all(color: MonolithTheme.border(isDark)),
      AppUiStyle.mornye =>
        Border.all(color: MornyeTheme.hairlineBorder(isDark), width: 0.6),
      AppUiStyle.aurora =>
        Border.all(color: scheme.primary.withValues(alpha: 0.14)),
      AppUiStyle.beatboss || AppUiStyle.liquid => Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
        ),
    };

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: () => _openSection(item.id),
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: border,
          ),
          child: inner,
        ),
      ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    bool isDark,
    SettingsService settings, {
    List<Widget> actions = const [],
  }) {
    final topPad = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, topPad > 14 ? topPad + 2 : 12, 16, 8),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              settings.uiStyle == AppUiStyle.liquid
                  ? CupertinoIcons.back
                  : Icons.arrow_back_rounded,
              color: isDark ? Colors.white : Colors.black,
            ),
            onPressed: _goBack,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              settings.uiStyle == AppUiStyle.monolith
                  ? title.toUpperCase()
                  : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: settings.uiStyle == AppUiStyle.mornye
                    ? 'Google Sans Flex'
                    : settings.uiStyle == AppUiStyle.monolith
                        ? 'LexendDeca'
                        : null,
                color: isDark ? Colors.white : Colors.black,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }

  Widget _buildSectionView(
    bool isDark,
    SettingsService settings,
    String section, {
    required bool hasAddonLibrary,
    required bool hasCache,
  }) {
    final s = AppStrings.of(context);
    final title = switch (section) {
      'favourites' => s.likedSongs,
      'playlists' => s.playlists,
      'albums' => s.albums,
      'downloads' => s.downloads,
      'local_folders' => s.localFolders,
      'cloud' => s.cloud,
      'cache' => s.cache,
      _ => s.library,
    };

    final Widget body = switch (section) {
      'favourites' => const FavouritesScreen(),
      'playlists' => _buildLocalLibraryList(isDark, settings),
      'albums' => _buildSavedAlbumsList(isDark, settings),
      'downloads' => const DownloadsScreen(),
      'local_folders' => _buildLocalFoldersHub(isDark, settings),
      'cloud' => hasAddonLibrary
          ? _buildAddonLibraryList(isDark, settings)
          : const SizedBox.shrink(),
      'cache' => hasCache ? const CacheScreen() : const SizedBox.shrink(),
      _ => const SizedBox.shrink(),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title,
          isDark,
          settings,
          actions: section == 'local_folders'
              ? [
                  IconButton(
                    tooltip: s.attachFolder,
                    icon: Icon(Icons.create_new_folder_outlined,
                        color: isDark ? Colors.white : Colors.black),
                    onPressed: () =>
                        context.read<LocalFolderService>().attachFolder(),
                  ),
                ]
              : const [],
        ),
        Expanded(child: body),
      ],
    );
  }

  Widget _buildLocalFoldersHub(bool isDark, SettingsService settings) {
    final s = AppStrings.of(context);
    final folderService = context.watch<LocalFolderService>();
    final folders = folderService.folders;
    final muted = isDark ? Colors.white60 : Colors.black54;
    final fg = isDark ? Colors.white : Colors.black;

    if (folders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_open_rounded, size: 56, color: muted),
              const SizedBox(height: 12),
              Text(
                s.noLocalFolders,
                style: TextStyle(
                    color: fg, fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                s.noLocalFoldersSub,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: folderService.isScanning
                    ? null
                    : () => folderService.attachFolder(),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: Text(s.attachFolder),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (folderService.isScanning)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              LiquidGlassTheme.scrollBottomClearance(context, base: 24),
            ),
            itemCount: folders.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final f = folders[idx];
              final tileRadius = BorderRadius.circular(
                settings.uiStyle == AppUiStyle.monolith ? 0 : 12,
              );
              return Material(
                color: AppTheme.cardBackground(isDark, settings.uiStyle),
                borderRadius: tileRadius,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: tileRadius),
                  leading: const Icon(Icons.folder_rounded),
                  title: Text(
                    f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${f.trackCount} ${f.trackCount == 1 ? 'track' : 'tracks'} · ${f.path}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: s.rescan,
                        icon:
                            Icon(Icons.refresh_rounded, color: muted, size: 20),
                        onPressed: folderService.isScanning
                            ? null
                            : () => folderService.rescanFolder(f.id),
                      ),
                      IconButton(
                        tooltip: s.removeFolder,
                        icon: Icon(Icons.delete_outline_rounded,
                            color: Colors.redAccent.withValues(alpha: 0.85),
                            size: 20),
                        onPressed: () => folderService.removeFolder(f.id),
                      ),
                    ],
                  ),
                  onTap: () => _openLocalFolder(f),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLocalFolderDetail(
    bool isDark,
    SettingsService settings,
    LocalFolderEntry folder,
  ) {
    final s = AppStrings.of(context);
    final folderService = context.watch<LocalFolderService>();
    final allTracks = folderService.getTracksForFolder(folder.id);
    final fq = _folderSearchQuery.trim().toLowerCase();
    final tracks = fq.isEmpty
        ? allTracks
        : allTracks
            .where((t) =>
                t.title.toLowerCase().contains(fq) ||
                t.artist.toLowerCase().contains(fq) ||
                (t.albumTitle?.toLowerCase().contains(fq) ?? false))
            .toList();
    final player = context.read<AudioPlayerService>();

    return Column(
      children: [
        _buildSectionHeader(
          folder.name,
          isDark,
          settings,
          actions: [
            ExpandableSearchButton(
              hintText: 'Search folder...',
              onChanged: (v) => setState(() => _folderSearchQuery = v),
            ),
            if (tracks.isNotEmpty)
              IconButton(
                tooltip: s.playAll,
                icon: Icon(Icons.play_arrow_rounded,
                    color: isDark ? Colors.white : Colors.black),
                onPressed: () => player.playAll(tracks),
              ),
            IconButton(
              tooltip: s.rescan,
              icon: Icon(Icons.refresh_rounded,
                  color: isDark ? Colors.white70 : Colors.black54),
              onPressed: folderService.isScanning
                  ? null
                  : () => folderService.rescanFolder(folder.id),
            ),
          ],
        ),
        if (folderService.isScanning)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: tracks.isEmpty
              ? Center(
                  child: Text(
                    s.noAudioFilesInFolder,
                    style: TextStyle(
                        color: isDark ? Colors.white60 : Colors.black54),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.only(
                    bottom: LiquidGlassTheme.scrollBottomClearance(context,
                        base: 24),
                  ),
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return TrackListTile(
                      track: track,
                      tracks: tracks,
                      index: index,
                      onPlay: () => player.playAll(tracks, startIndex: index),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ========== LOCAL LIBRARY LIST ==========
  Widget _buildLocalLibraryList(bool isDark, SettingsService settings) {
    final localService = context.watch<LocalLibraryService>();
    final entries = localService.getTopLevelPlaylistEntries();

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
                TvFocusable(
                  radius: 19,
                  showBorder: false,
                  onActivate: () => _showCreateLibraryDialog(isLocal: true),
                  child: GlassButton.custom(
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
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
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
                      AppToast.show(
                          context, s.importedPlaylistsCount(imported));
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
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading:
                              const Icon(Icons.table_chart_outlined, size: 18),
                          title: Text(s.importCsvOrUrl),
                        ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'json',
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading:
                              const Icon(Icons.data_object_rounded, size: 18),
                          title: Text(s.importJsonBackup),
                        ),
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
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading:
                              const Icon(Icons.table_chart_outlined, size: 18),
                          title: Text(s.exportAllCsv),
                        ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'json',
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading:
                              const Icon(Icons.data_object_rounded, size: 18),
                          title: Text(s.exportJsonBackup),
                        ),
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
              if (entries.length > 1)
                IconButton(
                  tooltip: _reorderingPlaylists
                      ? AppStrings.of(context).doneLabel
                      : 'Reorder',
                  icon: Icon(
                    _reorderingPlaylists
                        ? Icons.check_rounded
                        : Icons.reorder_rounded,
                    color: _reorderingPlaylists
                        ? Theme.of(context).colorScheme.primary
                        : (isDark ? Colors.white60 : Colors.black54),
                  ),
                  onPressed: () => setState(
                      () => _reorderingPlaylists = !_reorderingPlaylists),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: entries.isEmpty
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
                : (_reorderingPlaylists
                    ? ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: entries.length,
                        onReorder: (oldIndex, newIndex) => localService
                            .reorderTopLevelPlaylists(oldIndex, newIndex),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final keyId = entry.isFolder
                              ? entry.folder!.id
                              : entry.playlist!.id;
                          final dragHandle = ReorderableDragStartListener(
                            index: index,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: isDark ? Colors.white38 : Colors.black38,
                              ),
                            ),
                          );
                          return KeyedSubtree(
                            key: ValueKey('pl_reord_$keyId'),
                            child: entry.isFolder
                                ? _wrapFolderDropTarget(
                                    folder: entry.folder!,
                                    localService: localService,
                                    isDark: isDark,
                                    settings: settings,
                                    trailingOverride: dragHandle,
                                  )
                                : _wrapPlaylistDragAndDrop(
                                    lib: entry.playlist!,
                                    localService: localService,
                                    isDark: isDark,
                                    settings: settings,
                                    trailingOverride: dragHandle,
                                  ),
                          );
                        },
                      )
                    : SilkyScroll(
                        builder: (context, controller, physics, _) =>
                            ListView.builder(
                          controller: controller,
                          physics: physics,
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            if (entry.isFolder) {
                              return _wrapFolderDropTarget(
                                folder: entry.folder!,
                                localService: localService,
                                isDark: isDark,
                                settings: settings,
                              );
                            }
                            return _wrapPlaylistDragAndDrop(
                              lib: entry.playlist!,
                              localService: localService,
                              isDark: isDark,
                              settings: settings,
                            );
                          },
                        ),
                      )),
          ),
        ],
      ),
    );
  }

  Widget _wrapFolderDropTarget({
    required PlaylistFolder folder,
    required LocalLibraryService localService,
    required bool isDark,
    required SettingsService settings,
    Widget? trailingOverride,
  }) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          !folder.playlistIds.contains(details.data),
      onAcceptWithDetails: (details) async {
        await localService.movePlaylistToFolder(details.data, folder.id);
        if (mounted) {
          AppToast.show(context, 'Added to "${folder.name}"');
        }
      },
      builder: (ctx, candidateData, _) => _buildPlaylistFolderItem(
        folder,
        isDark,
        settings,
        trailingOverride: trailingOverride,
        dropHighlight: candidateData.isNotEmpty,
      ),
    );
  }

  Widget _wrapPlaylistDragAndDrop({
    required MusicLibrary lib,
    required LocalLibraryService localService,
    required bool isDark,
    required SettingsService settings,
    Widget? trailingOverride,
  }) {
    final tile = DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != lib.id,
      onAcceptWithDetails: (details) async {
        await localService.createFolderFromPlaylists(details.data, lib.id);
        if (mounted) {
          AppToast.show(context, 'Created playlist folder');
        }
      },
      builder: (ctx, candidateData, _) => _buildLibraryItem(
        lib,
        isDark,
        true,
        settings,
        trailingOverride: trailingOverride,
        dropHighlight: candidateData.isNotEmpty,
      ),
    );
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 280,
        child: Opacity(
          opacity: 0.92,
          child: _buildLibraryItem(lib, isDark, true, settings),
        ),
      ),
    );
    final ghost = Opacity(opacity: 0.35, child: tile);

    if (PlatformHelper.isWindows ||
        PlatformHelper.isLinux ||
        PlatformHelper.isMacOS) {
      return Draggable<String>(
        data: lib.id,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: feedback,
        childWhenDragging: ghost,
        child: tile,
      );
    }
    return LongPressDraggable<String>(
      data: lib.id,
      delay: const Duration(milliseconds: 200),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: feedback,
      childWhenDragging: ghost,
      child: tile,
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
                TvFocusable(
                  radius: 19,
                  showBorder: false,
                  onActivate: supportsCloud
                      ? () => _showCreateLibraryDialog(isLocal: false)
                      : () => _showCreateLibraryDialog(isLocal: true),
                  child: GlassButton.custom(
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
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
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
                    child:
                        CircularProgressIndicator(color: AppTheme.primaryGreen))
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
            child: Material(
              color: Colors.transparent,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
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
                              .whereType()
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
                  errorBuilder: (_, __, ___) =>
                      _fallbackArtBox(isDark, isLocal, isSystem),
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
    MusicLibrary lib,
    bool isDark,
    bool isLocal,
    SettingsService settings, {
    Widget? trailingOverride,
    bool dropHighlight = false,
    String? insideFolderId,
  }) {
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
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: dropHighlight
            ? primary.withValues(alpha: 0.14)
            : AppTheme.cardBackground(isDark, settings.uiStyle),
        borderRadius: radius,
        border: Border.all(
          color: dropHighlight
              ? primary
              : (settings.uiStyle == AppUiStyle.mornye
                  ? MornyeTheme.hairlineBorder(isDark)
                  : (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.06)),
          width: dropHighlight ? 1.8 : 1.0,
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
                          isLocal
                              ? s.localPlaylistLabel
                              : (addonService.libraryAddonName != null
                                  ? '${s.cloudPlaylistLabel} · ${addonService.libraryAddonName}'
                                  : s.cloudPlaylistLabel),
                          if (lib.trackCount != null) s.nSongs(lib.trackCount!),
                        ].join(' · '),
                        style: TextStyle(
                          color: isDark ? Colors.white54 : Colors.black54,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailingOverride != null)
                  trailingOverride
                else if (!isSystem)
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
                      } else if (value == 'move_to_folder' && isLocal) {
                        await _showMoveToFolderDialog(lib);
                      } else if (value == 'move_out' &&
                          isLocal &&
                          insideFolderId != null) {
                        await context
                            .read<LocalLibraryService>()
                            .removePlaylistFromFolder(lib.id, insideFolderId);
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
                      if (isLocal && insideFolderId == null)
                        const PopupMenuItem(
                          value: 'move_to_folder',
                          child: Row(
                            children: [
                              Icon(Icons.create_new_folder_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Move to folder...'),
                            ],
                          ),
                        ),
                      if (isLocal && insideFolderId != null)
                        const PopupMenuItem(
                          value: 'move_out',
                          child: Row(
                            children: [
                              Icon(Icons.drive_file_move_rtl_outlined,
                                  size: 18),
                              SizedBox(width: 10),
                              Text('Move out of folder'),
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
                                style:
                                    const TextStyle(color: Colors.redAccent)),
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

  Widget _buildFolderArtwork(
    PlaylistFolder folder,
    bool isDark,
    LocalLibraryService localService,
  ) {
    final customPath = folder.coverPath;
    Widget base;
    if (!kIsWeb &&
        customPath != null &&
        customPath.isNotEmpty &&
        PlatformHelper.fileExists(customPath)) {
      base = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 52,
          height: 52,
          child: PlatformHelper.buildLocalFileImage(
            customPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _folderFallbackArt(isDark),
          ),
        ),
      );
    } else {
      final covers = <String>[];
      for (final pid in folder.playlistIds) {
        for (final t in localService.getLibraryTracks(pid)) {
          if (t.displayImage.isNotEmpty) {
            covers.add(t.displayImage);
            if (covers.length >= 4) break;
          }
        }
        if (covers.length >= 4) break;
      }
      if (covers.isNotEmpty) {
        base = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 52,
            height: 52,
            child: covers.length < 4
                ? Image.network(
                    covers.first,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _folderFallbackArt(isDark),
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
      } else {
        base = _folderFallbackArt(isDark);
      }
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        base,
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark ? Colors.black : Colors.white,
                width: 1.5,
              ),
            ),
            child: const Icon(
              Icons.folder_rounded,
              size: 11,
              color: Colors.black,
            ),
          ),
        ),
      ],
    );
  }

  Widget _folderFallbackArt(bool isDark) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        Icons.folder_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 26,
      ),
    );
  }

  Widget _buildPlaylistFolderItem(
    PlaylistFolder folder,
    bool isDark,
    SettingsService settings, {
    Widget? trailingOverride,
    bool dropHighlight = false,
  }) {
    final localService = context.read<LocalLibraryService>();
    final allLibs = {for (final l in localService.getLibraries()) l.id: l};
    final count = folder.playlistIds.where(allLibs.containsKey).length;
    final primary = Theme.of(context).colorScheme.primary;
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
        color: dropHighlight
            ? primary.withValues(alpha: 0.14)
            : AppTheme.cardBackground(isDark, settings.uiStyle),
        borderRadius: radius,
        border: Border.all(
          color: dropHighlight
              ? primary
              : (settings.uiStyle == AppUiStyle.mornye
                  ? MornyeTheme.hairlineBorder(isDark)
                  : (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.08)),
          width: dropHighlight ? 1.8 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => _openPlaylistFolder(folder.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                _buildFolderArtwork(folder, isDark, localService),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              folder.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isDark ? Colors.white : Colors.black,
                                fontWeight: FontWeight.w700,
                                fontSize: 15.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'FOLDER',
                              style: TextStyle(
                                color: primary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Folder · $count ${count == 1 ? 'playlist' : 'playlists'}',
                        style: TextStyle(
                          color: isDark ? Colors.white54 : Colors.black54,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailingOverride != null)
                  trailingOverride
                else
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                    onSelected: (value) async {
                      if (value == 'rename') {
                        _showRenameFolderDialog(folder);
                      } else if (value == 'change_cover') {
                        final res = await FilePicker.platform.pickFiles(
                          type: FileType.image,
                        );
                        final path = res?.files.single.path;
                        if (path != null && mounted) {
                          await localService.setFolderArtwork(folder.id, path);
                        }
                      } else if (value == 'reset_cover') {
                        await localService.setFolderArtwork(folder.id, null);
                      } else if (value == 'disband') {
                        await localService.disbandFolder(folder.id);
                        if (mounted) {
                          AppToast.show(context, 'Disbanded "${folder.name}"');
                        }
                      }
                    },
                    itemBuilder: (_) => [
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
                      if (folder.coverPath != null)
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
                      const PopupMenuItem(
                        value: 'disband',
                        child: Row(
                          children: [
                            Icon(Icons.folder_off_outlined,
                                size: 18, color: Colors.orangeAccent),
                            SizedBox(width: 10),
                            Text('Disband folder',
                                style: TextStyle(color: Colors.orangeAccent)),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistFolderDetail(
    bool isDark,
    SettingsService settings,
    String folderId,
  ) {
    final localService = context.watch<LocalLibraryService>();
    final folder =
        localService.getFolders().where((f) => f.id == folderId).firstOrNull;
    if (folder == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedPlaylistFolderId == folderId) {
          setState(() => _selectedPlaylistFolderId = null);
        }
      });
      return const SizedBox.shrink();
    }
    final libById = {for (final l in localService.getLibraries()) l.id: l};
    final items = [
      for (final pid in folder.playlistIds)
        if (libById[pid] != null) libById[pid]!,
    ];

    return Column(
      children: [
        _buildSectionHeader(
          folder.name,
          isDark,
          settings,
          actions: [
            if (items.length > 1)
              IconButton(
                tooltip: _reorderingPlaylists
                    ? AppStrings.of(context).doneLabel
                    : 'Reorder',
                icon: Icon(
                  _reorderingPlaylists
                      ? Icons.check_rounded
                      : Icons.reorder_rounded,
                  color: _reorderingPlaylists
                      ? Theme.of(context).colorScheme.primary
                      : (isDark ? Colors.white70 : Colors.black54),
                ),
                onPressed: () => setState(
                    () => _reorderingPlaylists = !_reorderingPlaylists),
              ),
            IconButton(
              tooltip: 'Rename folder',
              icon: Icon(Icons.edit_outlined,
                  color: isDark ? Colors.white70 : Colors.black54),
              onPressed: () => _showRenameFolderDialog(folder),
            ),
            IconButton(
              tooltip: 'Disband folder',
              icon: const Icon(Icons.folder_off_outlined,
                  color: Colors.orangeAccent),
              onPressed: () async {
                await localService.disbandFolder(folder.id);
                if (mounted) {
                  setState(() => _selectedPlaylistFolderId = null);
                  AppToast.show(context, 'Disbanded "${folder.name}"');
                }
              },
            ),
          ],
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    'Folder is empty',
                    style: TextStyle(
                        color: isDark ? Colors.white54 : Colors.black54),
                  ),
                )
              : (_reorderingPlaylists
                  ? ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.fromLTRB(
                        20,
                        12,
                        20,
                        LiquidGlassTheme.scrollBottomClearance(context,
                            base: 24),
                      ),
                      itemCount: items.length,
                      onReorder: (oldIdx, newIdx) => localService
                          .reorderFolderPlaylists(folder.id, oldIdx, newIdx),
                      itemBuilder: (ctx, i) => KeyedSubtree(
                        key: ValueKey('f_pl_${items[i].id}'),
                        child: _buildLibraryItem(
                          items[i],
                          isDark,
                          true,
                          settings,
                          insideFolderId: folder.id,
                          trailingOverride: ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: isDark ? Colors.white38 : Colors.black38,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : SilkyScroll(
                      builder: (context, controller, physics, _) =>
                          ListView.builder(
                        controller: controller,
                        physics: physics,
                        padding: EdgeInsets.fromLTRB(
                          20,
                          12,
                          20,
                          LiquidGlassTheme.scrollBottomClearance(context,
                              base: 24),
                        ),
                        itemCount: items.length,
                        itemBuilder: (ctx, i) => _buildLibraryItem(
                          items[i],
                          isDark,
                          true,
                          settings,
                          insideFolderId: folder.id,
                        ),
                      ),
                    )),
        ),
      ],
    );
  }

  Future<void> _showRenameFolderDialog(PlaylistFolder folder) async {
    final ctrl = TextEditingController(text: folder.name);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Folder'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Folder name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppStrings.of(ctx).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(AppStrings.of(ctx).saveLabel),
          ),
        ],
      ),
    );
    final newName = ctrl.text.trim();
    ctrl.dispose();
    if (saved == true && newName.isNotEmpty && mounted) {
      await context
          .read<LocalLibraryService>()
          .renameFolder(folder.id, newName);
    }
  }

  Future<void> _showMoveToFolderDialog(MusicLibrary lib) async {
    final localService = context.read<LocalLibraryService>();
    final folders = localService.getFolders();
    final others = localService
        .getLibraries()
        .where((l) => l.id != lib.id)
        .toList();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Move "${lib.name}" to Folder'),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (folders.isNotEmpty) ...[
                  const Text('Existing Folders',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  for (final f in folders)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.folder_rounded),
                      title: Text(f.name),
                      subtitle: Text('${f.playlistIds.length} playlists'),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await localService.movePlaylistToFolder(lib.id, f.id);
                        if (mounted) {
                          AppToast.show(context, 'Added to "${f.name}"');
                        }
                      },
                    ),
                  const Divider(),
                ],
                if (others.isNotEmpty) ...[
                  const Text('Pair with Playlist (New Folder)',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  for (final other in others)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(other.name),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await localService.createFolderFromPlaylists(
                            lib.id, other.id);
                        if (mounted) {
                          AppToast.show(context, 'Created playlist folder');
                        }
                      },
                    ),
                ],
                if (folders.isEmpty && others.isEmpty)
                  const Text('Create another playlist first to form a folder.'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppStrings.of(ctx).cancel),
          ),
        ],
      ),
    );
  }

  // ========== LIBRARY DETAILS ==========
  Widget _buildLibraryDetail(bool isDark, SettingsService settings) {
    final player = context.read<AudioPlayerService>();
    final allTracks = _libraryTracks;
    final dq = _detailSearchQuery.trim().toLowerCase();
    final tracks = allTracks == null || dq.isEmpty
        ? allTracks
        : allTracks
            .where((t) =>
                t.title.toLowerCase().contains(dq) ||
                t.artist.toLowerCase().contains(dq) ||
                (t.albumTitle?.toLowerCase().contains(dq) ?? false))
            .toList();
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
    final durLabel =
        hrs > 0 ? '${hrs}h ${mins % 60}m' : (mins > 0 ? '$mins min' : '');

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
              ExpandableSearchButton(
                hintText: 'Search playlist...',
                onChanged: (v) => setState(() => _detailSearchQuery = v),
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
                    child:
                        CircularProgressIndicator(color: AppTheme.primaryGreen))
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
      success = await localService.removeTrackFromLibrary(
          _selectedLibrary!.id, track.id);
    } else {
      final addonService = context.read<AddonService>();
      success = await addonService.removeTrackFromLibrary(
          _selectedLibrary!.id, track.id);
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

  Future<void> _performSync(
      BuildContext context, String libraryId, List<Track> tracks) async {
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

class _LibrarySectionItem {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color? accent;

  const _LibrarySectionItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.accent,
  });
}
