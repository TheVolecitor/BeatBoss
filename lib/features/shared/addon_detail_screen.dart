import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/aurora_icons.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/share_service.dart';
import '../../core/models/models.dart';
import '../../core/models/addon_models.dart';
import '../../core/recommendations/rec_models.dart';
import '../../core/recommendations/recommendation_service.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/device_spec.dart';
import 'package:silky_scroll/silky_scroll.dart';
import '../queue/queue_widgets.dart';
import '../tv/tv_mini_player_sidebar.dart';
import 'artist_navigation.dart';
import 'media_card.dart';
import 'shelf_section.dart';
import 'track_list_tile.dart';
import 'track_menu.dart';
import 'tv_focus_style.dart';
import 'batch_download_dialog.dart';
import '../player/player_bar.dart';


enum AddonDetailType { artist, album, playlist }

class AddonDetailScreen extends StatefulWidget {
  final String id;
  final AddonDetailType type;
  final String addonId;
  final String? initialTitle;
  final String? initialArtwork;
  final String? initialSubtitle;
  final Future<List<Track>> Function()? customTrackLoader;

  const AddonDetailScreen({
    super.key,
    required this.id,
    required this.type,
    required this.addonId,
    this.initialTitle,
    this.initialArtwork,
    this.initialSubtitle,
    this.customTrackLoader,
  });

  @override
  State<AddonDetailScreen> createState() => _AddonDetailScreenState();
}

class _AddonDetailScreenState extends State<AddonDetailScreen> {
  bool _isLoading = true;
  String? _title;
  String? _subtitle;
  String? _bio;
  String? _artwork;
  List<Track> _tracks = [];
  List<AddonAlbum> _albums = [];
  List<AddonPlaylist> _playlists = [];
  String? _error;

  /// "Fans also like <artist>" (artist pages only).
  RecShelf? _fans;

  bool _selectionMode = false;
  final Set<String> _selectedTrackIds = {};

  @override
  void initState() {
    super.initState();
    _title = widget.initialTitle;
    _artwork = widget.initialArtwork;
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final addonService = context.read<AddonService>();
    
    try {
      if (widget.customTrackLoader != null) {
        final loaded = await widget.customTrackLoader!();
        if (mounted) {
          setState(() {
            _title = widget.initialTitle ?? '';
            _subtitle = widget.initialSubtitle ?? '';
            _artwork = widget.initialArtwork;
            _tracks = loaded;
            _isLoading = false;
          });
        }
        return;
      }

      if (widget.type == AddonDetailType.album) {
        final album = await addonService.getAlbumDetail(widget.id, addonId: widget.addonId);
        if (album != null) {
          setState(() {
            _title = album.title;
            _subtitle = album.artist;
            _artwork = album.artworkURL;
            _tracks = album.tracks?.map((at) => _mapToTrack(at)).toList() ?? [];
            _isLoading = false;
          });
        }
      } else if (widget.type == AddonDetailType.artist) {
        final artist = await addonService.getArtistDetail(widget.id, addonId: widget.addonId);
        if (artist != null) {
          setState(() {
            _title = artist.name;
            _subtitle = 'Artist';
            _bio = artist.bio?.trim();
            _artwork = artist.artworkURL;

            _tracks = artist.topTracks?.map((at) => _mapToTrack(at)).toList() ?? [];
            _albums = artist.albums ?? [];
            _playlists = artist.playlists ?? [];
            _isLoading = false;
          });
          _loadFans(artist.name);
        }
      } else if (widget.type == AddonDetailType.playlist) {
        final playlist = await addonService.getPlaylistDetail(widget.id, addonId: widget.addonId);
        if (playlist != null) {
          setState(() {
            _title = playlist.title;
            _subtitle = playlist.creator ?? 'Playlist';
            _artwork = playlist.artworkURL;
            _tracks = playlist.tracks?.map((at) => _mapToTrack(at)).toList() ?? [];
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load details: $e';
          _isLoading = false;
        });
      }
    }
  }

  /// Shows the cached "Fans also like" row at once, then refreshes it.
  Future<void> _loadFans(String artist) async {
    final recs = context.read<RecommendationService>();
    final cached = recs.cachedSimilarArtists(artist);
    if (cached != null && cached.artists.isNotEmpty && mounted) {
      setState(() => _fans = cached);
    }
    final fresh = await recs.similarArtistsShelf(artist);
    if (!mounted || fresh == null || fresh.artists.isEmpty) return;
    setState(() => _fans = fresh);
  }

  bool get _isArtist => widget.type == AddonDetailType.artist;

  /// Starts a radio from the artist's first top track.
  Future<void> _artistRadio() async {
    if (_tracks.isEmpty) return;
    await startRadioWithFeedback(
        context, context.read<AudioPlayerService>(), _tracks.first);
  }

  /// Opens a similar artist's page, or starts their radio when the addon
  /// doesn't know them.
  Future<void> _openSimilarArtist(String name) async {
    if (await openArtistByName(context, name) || !mounted) return;
    final recs = context.read<RecommendationService>();
    final player = context.read<AudioPlayerService>();
    final track = await recs.firstPlayableTopTrack(name);
    if (!mounted) return;
    if (track == null) {
      AppToast.show(context, 'Could not find $name', isError: true);
      return;
    }
    await startRadioWithFeedback(context, player, track);
  }

  Future<void> _showAlbumContextMenu(
      AddonAlbum album, Offset globalPosition) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    );
    final s = AppStrings.of(context);
    final action = await showMenu<String>(
      context: context,
      position: position,
      items: [
        PopupMenuItem(
          value: 'add_library',
          child: Row(
            children: [
              const Icon(Icons.library_add, size: 18),
              const SizedBox(width: 10),
              Text(s.addAlbumToLibrary),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'download',
          child: Row(
            children: [
              const Icon(Icons.download_rounded, size: 18),
              const SizedBox(width: 10),
              Text(s.downloadAlbum),
            ],
          ),
        ),
      ],
    );
    if (action == null || !mounted) return;
    final addons = context.read<AddonService>();
    final details =
        await addons.getAlbumDetail(album.id, addonId: album.addonId);
    if (!mounted) return;
    final albumTracks =
        details?.tracks?.map(_mapToTrack).toList() ?? <Track>[];
    if (albumTracks.isEmpty) {
      AppToast.show(context, 'No tracks found in "${album.title}"',
          isError: true);
      return;
    }
    if (action == 'add_library') {
      await showAddTracksToLibrarySheet(context, albumTracks);
    } else if (action == 'download') {
      showDialog(
        context: context,
        builder: (_) => BatchDownloadDialog(tracks: albumTracks),
      );
    }
  }

  Widget _buildAlbums() {
    if (!_isArtist || _albums.isEmpty) return const SizedBox.shrink();
    return ShelfSection(
      title: AppStrings.of(context).albums,
      height: 215,
      children: [
        for (final album in _albums)
          MediaCard(
            key: ValueKey('album:${album.id}'),
            imageUrl: album.artworkURL,
            title: album.title,
            subtitle: album.year ?? album.artist,
            onSecondaryTapUp: (details) =>
                _showAlbumContextMenu(album, details.globalPosition),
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
    );
  }

  Widget _buildPlaylists() {
    if (!_isArtist || _playlists.isEmpty) return const SizedBox.shrink();
    final s = AppStrings.of(context);
    return ShelfSection(
      title: s.playlists,
      height: 215,
      children: [
        for (final playlist in _playlists)
          MediaCard(
            key: ValueKey('playlist:${playlist.id}'),
            imageUrl: playlist.artworkURL,
            title: playlist.title,
            subtitle: playlist.creator ?? s.playlistLabel,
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
    );
  }

  Widget _buildFans() {
    final fans = _fans;
    if (!_isArtist || fans == null || fans.artists.isEmpty) {
      return const SizedBox.shrink();
    }
    final artistName = (_title ?? widget.initialTitle ?? '').trim();
    final s = AppStrings.of(context);
    final rawTitle = artistName.isNotEmpty
        ? RecommendationService.similarArtistsTitle(artistName)
        : fans.title;
    return ShelfSection(
      title: s.localizeShelfTitle(rawTitle),
      height: 205,
      children: [
        for (final a in fans.artists)
          MediaCard(
            key: ValueKey(a.name),
            imageUrl: a.imageUrl,
            title: a.name,
            subtitle: s.artistLabel,
            circle: true,
            onTap: () => _openSimilarArtist(a.name),
          ),
      ],
    );
  }

  Track _mapToTrack(AddonTrack at) {
    return Track(
      id: at.id,
      title: at.title,
      artist: at.artist,
      albumTitle: at.album,
      duration: at.duration,
      albumCover: at.artworkURL,
      addonId: widget.addonId,
      infoText: at.infoText,
      isPodcast: at.isPodcast || widget.id.startsWith('MPSP'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final player = context.read<AudioPlayerService>();
    final isDesktop =
        DeviceSpec.isTv || MediaQuery.of(context).size.width >= 768;

    final scaffold = Scaffold(
      backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
      body: DeviceSpec.isTv
          ? Row(
              children: [
                Expanded(
                  child: ClipRect(
                    child: _buildDesktopSplitPane(context, isDark, player),
                  ),
                ),
                const TvMiniPlayerSidebar(),
              ],
            )
          : (isDesktop
              ? _buildDesktopSplitPane(context, isDark, player)
              : _buildMobileView(context, isDark, player)),
      bottomNavigationBar:
          DeviceSpec.isTv ? null : const PlayerBar(avoidBottomInset: true),
    );

    if (!DeviceSpec.isTv) return scaffold;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: scaffold,
    );
  }

  Widget _buildDesktopSplitPane(BuildContext context, bool isDark, AudioPlayerService player) {
    final uiStyle = context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final scheme = Theme.of(context).colorScheme;
    final coverRadius = widget.type == AddonDetailType.artist
        ? 120.0
        : switch (uiStyle) {
            AppUiStyle.aurora => 24.0,
            AppUiStyle.mornye => 10.0,
            AppUiStyle.monolith => 0.0,
            AppUiStyle.liquid || AppUiStyle.beatboss => 16.0,
          };
    return Stack(
      fit: StackFit.expand,
      children: [
        // Full-screen blurred backdrop (cached via RepaintBoundary + ImageFiltered
        // so scrolling/hovering on desktop never re-blurs the whole window).
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: _artwork != null
                ? CachedNetworkImage(
                    imageUrl: _artwork!,
                    fit: BoxFit.cover,
                    memCacheWidth: 160,
                    errorWidget: (_, __, ___) =>
                        Container(color: Colors.grey[900]),
                  )
                : Container(color: Colors.grey[900]),
          ),
        ),
        Container(
          color: (isDark ? Colors.black : Colors.white).withValues(alpha: 0.72),
        ),

        // Foreground Content
        Row(
          children: [
            // Left Sidebar
            SizedBox(
              width: 350,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Row: Back button, Add to Library & Download
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TvFocusable(
                            showBorder: false,
                            radius: 22,
                            onActivate: () => Navigator.maybePop(context),
                            child: IconButton(
                              onPressed: () => Navigator.maybePop(context),
                              icon: Icon(
                                switch (uiStyle) {
                                  AppUiStyle.aurora => Broken.arrow_left_2,
                                  AppUiStyle.mornye ||
                                  AppUiStyle.liquid =>
                                    CupertinoIcons.back,
                                  AppUiStyle.beatboss ||
                                  AppUiStyle.monolith =>
                                    Icons.arrow_back,
                                },
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (_tracks.isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.type == AddonDetailType.album)
                                  Consumer<LocalLibraryService>(
                                    builder: (context, local, _) {
                                      final saved =
                                          local.isAlbumSaved(widget.id);
                                      return IconButton(
                                        onPressed: () async {
                                          if (saved) {
                                            await local
                                                .removeSavedAlbum(widget.id);
                                            if (context.mounted) {
                                              AppToast.show(context,
                                                  'Removed album from library');
                                            }
                                          } else {
                                            await local.saveAlbum(
                                              id: widget.id,
                                              addonId: widget.addonId,
                                              title: _title ??
                                                  widget.initialTitle ??
                                                  'Album',
                                              artist: _subtitle,
                                              artworkUrl: _artwork,
                                              tracks: _tracks,
                                            );
                                            if (context.mounted) {
                                              AppToast.show(context,
                                                  'Saved album to library');
                                            }
                                          }
                                        },
                                        icon: Icon(
                                          uiStyle == AppUiStyle.mornye
                                              ? (saved
                                                  ? CupertinoIcons.bookmark_fill
                                                  : CupertinoIcons.bookmark)
                                              : (saved
                                                  ? Icons.bookmark_added_rounded
                                                  : Icons.bookmark_add_outlined),
                                          color: saved
                                              ? scheme.primary
                                              : Colors.white,
                                        ),
                                        tooltip: saved
                                            ? 'Remove saved album'
                                            : 'Save album to library',
                                      );
                                    },
                                  ),
                                IconButton(
                                  onPressed: () => showAddTracksToLibrarySheet(
                                      context, _tracks),
                                  icon: Icon(
                                    switch (uiStyle) {
                                      AppUiStyle.aurora => Broken.music_playlist,
                                      AppUiStyle.mornye ||
                                      AppUiStyle.liquid =>
                                        CupertinoIcons.plus_square,
                                      AppUiStyle.beatboss ||
                                      AppUiStyle.monolith =>
                                        Icons.library_add_rounded,
                                    },
                                    color: Colors.white,
                                  ),
                                  tooltip: 'Add All to Library',
                                ),
                                IconButton(
                                  onPressed: () {
                                    showDialog(
                                      context: context,
                                      builder: (context) =>
                                          BatchDownloadDialog(tracks: _tracks),
                                    );
                                  },
                                  icon: Icon(
                                    switch (uiStyle) {
                                      AppUiStyle.aurora =>
                                        Broken.document_download,
                                      AppUiStyle.mornye ||
                                      AppUiStyle.liquid =>
                                        CupertinoIcons.arrow_down_circle,
                                      AppUiStyle.beatboss ||
                                      AppUiStyle.monolith =>
                                        Icons.download_rounded,
                                    },
                                    color: Colors.white,
                                  ),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                  ),
                                  tooltip: 'Download All',
                                ),
                                IconButton(
                                  onPressed: () {
                                    final shareType = switch (widget.type) {
                                      AddonDetailType.album =>
                                        ShareEntityType.album,
                                      AddonDetailType.artist =>
                                        ShareEntityType.artist,
                                      AddonDetailType.playlist =>
                                        ShareEntityType.playlist,
                                    };
                                    ShareService.shareEntity(
                                      context,
                                      type: shareType,
                                      id: widget.id.toString(),
                                      title: _title ?? '',
                                      artist: _subtitle ?? '',
                                      artworkUrl: _artwork,
                                      sourceAddonId: widget.addonId,
                                      fromDiscovery: widget.addonId
                                          .startsWith('discovery:'),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.share_rounded,
                                    color: Colors.white,
                                  ),
                                  tooltip: 'Share',
                                ),
                              ],
                            ),
                        ],
                      ),
                      const Spacer(),
                      // Center Artwork
                      Center(
                        child: _artwork != null
                          ? Hero(
                              tag: widget.id,
                              child: Container(
                                height: 240,
                                width: 240,
                                decoration: BoxDecoration(
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.4),
                                      blurRadius: 30,
                                      offset: const Offset(0, 15),
                                    )
                                  ],
                                  borderRadius:
                                      BorderRadius.circular(coverRadius),
                                  border: uiStyle == AppUiStyle.mornye
                                      ? Border.all(
                                          color: MornyeTheme.hairlineBorder(
                                              isDark),
                                          width: 0.6,
                                        )
                                      : null,
                                  image: DecorationImage(
                                    image: CachedNetworkImageProvider(_artwork!, maxWidth: 400),
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              height: 240,
                              width: 240,
                              decoration: BoxDecoration(
                                color: Colors.white10,
                                borderRadius: BorderRadius.circular(widget.type == AddonDetailType.artist ? 120 : 16),
                              ),
                              child: const Icon(Icons.music_note, size: 80, color: Colors.white24),
                            ),
                      ),
                      const SizedBox(height: 32),
                      // Title & Subtitle (Centered)
                      Center(
                        child: Column(
                          children: [
                            if (_subtitle != null)
                              Text(
                                _subtitle!.toUpperCase(),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.7),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 2,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            const SizedBox(height: 8),
                            Text(
                              _title ?? 'Loading...',
                              style: TextStyle(
                                fontFamily: uiStyle == AppUiStyle.mornye
                                    ? 'Google Sans Flex'
                                    : null,
                                color: Colors.white,
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                height: 1.1,
                                letterSpacing:
                                    uiStyle == AppUiStyle.mornye ? -0.5 : 0,
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 32),
                      // Actions (Play All)
                      if (_tracks.isNotEmpty)
                        SizedBox(
                          width: double.infinity,
                          child: uiStyle == AppUiStyle.liquid
                              ? GlassButton.custom(
                                  onTap: () => player.playAll(_tracks),
                                  style: GlassButtonStyle.prominent,
                                  shape: const LiquidRoundedSuperellipse(
                                      borderRadius: 24),
                                  height: 50,
                                  child: Center(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(CupertinoIcons.play_fill,
                                            size: 18),
                                        const SizedBox(width: 8),
                                        Text(
                                          AppStrings.of(context)
                                              .playAll
                                              .toUpperCase(),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : ElevatedButton.icon(
                                  onPressed: () => player.playAll(_tracks),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: uiStyle == AppUiStyle.mornye
                                        ? Colors.white
                                        : scheme.primary,
                                    foregroundColor: uiStyle == AppUiStyle.mornye
                                        ? Colors.black
                                        : scheme.onPrimary,
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 16),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        switch (uiStyle) {
                                          AppUiStyle.aurora => 20,
                                          AppUiStyle.mornye ||
                                          AppUiStyle.liquid =>
                                            14,
                                          AppUiStyle.monolith => 0,
                                          AppUiStyle.beatboss => 30,
                                        },
                                      ),
                                    ),
                                    elevation: 0,
                                  ),
                                  icon: Icon(switch (uiStyle) {
                                    AppUiStyle.aurora => Broken.play,
                                    AppUiStyle.mornye ||
                                    AppUiStyle.liquid =>
                                      CupertinoIcons.play_fill,
                                    AppUiStyle.beatboss ||
                                    AppUiStyle.monolith =>
                                      Icons.play_arrow,
                                  }),
                                  label: Text(
                                    AppStrings.of(context).playAll.toUpperCase(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                ),
                        ),
                      if (_isArtist && _tracks.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: uiStyle == AppUiStyle.liquid
                              ? GlassButton.custom(
                                  onTap: _artistRadio,
                                  shape: const LiquidRoundedSuperellipse(
                                      borderRadius: 24),
                                  height: 50,
                                  child: Center(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.radio,
                                            size: 18, color: Colors.white),
                                        const SizedBox(width: 8),
                                        Text(
                                          AppStrings.of(context)
                                              .artistRadio
                                              .toUpperCase(),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: Colors.white),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : OutlinedButton.icon(
                                  onPressed: _artistRadio,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white54),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 16),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(30)),
                                  ),
                                  icon: const Icon(Icons.radio),
                                  label: Text(
                                      AppStrings.of(context)
                                          .artistRadio
                                          .toUpperCase(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14)),
                                ),
                        ),
                      ],
                      const Spacer(),
                    ],
                  ),
                ),
              ),
            ),
            
            // Right Pane (Track List)
            Expanded(
              child: SafeArea(
                child: _buildTracksList(isDark),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMobileView(BuildContext context, bool isDark, AudioPlayerService player) {
    final uiStyle =
        context.select<SettingsService, AppUiStyle>((s) => s.uiStyle);
    final isLiquid = uiStyle == AppUiStyle.liquid;
    final isMonolith = uiStyle == AppUiStyle.monolith;
    final scheme = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          expandedHeight: isMonolith ? null : 350,
          pinned: true,
          elevation: (isLiquid || isMonolith) ? 0 : null,
          scrolledUnderElevation: (isLiquid || isMonolith) ? 0 : null,
          surfaceTintColor:
              (isLiquid || isMonolith) ? Colors.transparent : null,
          backgroundColor: isLiquid
              ? Colors.transparent
              : isMonolith
                  ? MonolithTheme.scaffoldBackground(isDark)
                  : (isDark ? AppTheme.darkBackground : AppTheme.lightBackground),
          leading: isLiquid
              ? Padding(
                  padding: const EdgeInsets.all(6),
                  child: GlassIconButton(
                    icon: const Icon(CupertinoIcons.back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                )
              : null,
          flexibleSpace: isMonolith
              ? null
              : FlexibleSpaceBar(
            background: Stack(
              fit: StackFit.expand,
              children: [
                if (_artwork != null)
                  RepaintBoundary(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                      child: CachedNetworkImage(
                        imageUrl: _artwork!,
                        fit: BoxFit.cover,
                        memCacheWidth: 160,
                      ),
                    ),
                  ),
                Container(
                  color: (isDark ? Colors.black : Colors.white)
                      .withValues(alpha: 0.62),
                ),
                SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_artwork != null)
                        Container(
                          height: 180,
                          width: 180,
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.3),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              )
                            ],
                            borderRadius: BorderRadius.circular(widget.type == AddonDetailType.artist ? 90 : 16),
                            image: DecorationImage(
                              image: CachedNetworkImageProvider(_artwork!, maxWidth: 400),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          _title ?? 'Loading...', 
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (_tracks.isNotEmpty) ...[
              if (widget.type == AddonDetailType.album)
                Consumer<LocalLibraryService>(
                  builder: (context, local, _) {
                    final saved = local.isAlbumSaved(widget.id);
                    final iconWidget = Icon(
                      saved
                          ? Icons.bookmark_added_rounded
                          : Icons.bookmark_add_outlined,
                      color: saved ? AppTheme.primaryGreen : null,
                    );
                    Future<void> onSaveTap() async {
                      if (saved) {
                        await local.removeSavedAlbum(widget.id);
                        if (context.mounted) {
                          AppToast.show(
                              context, 'Removed album from library');
                        }
                      } else {
                        await local.saveAlbum(
                          id: widget.id,
                          addonId: widget.addonId,
                          title: _title ?? widget.initialTitle ?? 'Album',
                          artist: _subtitle,
                          artworkUrl: _artwork,
                          tracks: _tracks,
                        );
                        if (context.mounted) {
                          AppToast.show(context, 'Saved album to library');
                        }
                      }
                    }

                    if (isLiquid) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: GlassIconButton(
                          icon: iconWidget,
                          onPressed: onSaveTap,
                        ),
                      );
                    }
                    return IconButton(
                      icon: iconWidget,
                      tooltip: saved
                          ? 'Remove saved album'
                          : 'Save album to library',
                      onPressed: onSaveTap,
                    );
                  },
                ),
              if (isLiquid)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: GlassIconButton(
                    icon: const Icon(Icons.library_add_rounded),
                    onPressed: () =>
                        showAddTracksToLibrarySheet(context, _tracks),
                  ),
                )
              else
                IconButton(
                  icon: const Icon(Icons.library_add_rounded),
                  tooltip: AppStrings.of(context).addAllToLibrary,
                  onPressed: () =>
                      showAddTracksToLibrarySheet(context, _tracks),
                ),
              if (isLiquid)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GlassIconButton(
                    icon: const Icon(Icons.download),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (context) =>
                            BatchDownloadDialog(tracks: _tracks),
                      );
                    },
                  ),
                )
              else
                IconButton(
                  icon: const Icon(Icons.download),
                  tooltip: AppStrings.of(context).downloadAll,
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (context) =>
                          BatchDownloadDialog(tracks: _tracks),
                    );
                  },
                ),
              if (isLiquid)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GlassIconButton(
                    icon: const Icon(Icons.share_rounded),
                    onPressed: () {
                      final shareType = switch (widget.type) {
                        AddonDetailType.album => ShareEntityType.album,
                        AddonDetailType.artist => ShareEntityType.artist,
                        AddonDetailType.playlist => ShareEntityType.playlist,
                      };
                      ShareService.shareEntity(
                        context,
                        type: shareType,
                        id: widget.id.toString(),
                        title: _title ?? '',
                        artist: _subtitle ?? '',
                        artworkUrl: _artwork,
                        sourceAddonId: widget.addonId,
                        fromDiscovery: widget.addonId.startsWith('discovery:'),
                      );
                    },
                  ),
                )
              else
                IconButton(
                  icon: const Icon(Icons.share_rounded),
                  tooltip: 'Share',
                  onPressed: () {
                    final shareType = switch (widget.type) {
                      AddonDetailType.album => ShareEntityType.album,
                      AddonDetailType.artist => ShareEntityType.artist,
                      AddonDetailType.playlist => ShareEntityType.playlist,
                    };
                    ShareService.shareEntity(
                      context,
                      type: shareType,
                      id: widget.id.toString(),
                      title: _title ?? '',
                      artist: _subtitle ?? '',
                      artworkUrl: _artwork,
                      sourceAddonId: widget.addonId,
                      fromDiscovery: widget.addonId.startsWith('discovery:'),
                    );
                  },
                ),
            ],
          ],
        ),
        if (isMonolith)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 108,
                    height: 108,
                    decoration: BoxDecoration(
                      color: MonolithTheme.cardBackground(isDark),
                      border: Border.all(
                        color: MonolithTheme.border(isDark),
                        width: 1,
                      ),
                    ),
                    child: _artwork != null
                        ? CachedNetworkImage(
                            imageUrl: _artwork!,
                            fit: BoxFit.cover,
                            memCacheWidth: 300,
                          )
                        : Icon(
                            _isArtist ? Icons.person : Icons.album,
                            size: 44,
                            color: MonolithTheme.mutedText(isDark),
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (_title ?? 'Loading...').toUpperCase(),
                          style: MonolithTheme.displayStyle(
                            isDark: isDark,
                            fontSize: 24,
                            letterSpacing: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        if ((_bio != null && _bio!.isNotEmpty) ||
                            (_subtitle != null && _subtitle!.isNotEmpty))
                          Text(
                            (_bio != null && _bio!.isNotEmpty)
                                ? _bio!
                                : _subtitle!,
                            style: MonolithTheme.monoStyle(
                              isDark: isDark,
                              fontSize: 12,
                              color: MonolithTheme.mutedText(isDark),
                            ),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (isMonolith && _tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => player.playAll(_tracks),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.play_arrow, size: 20),
                      label: Text(
                        AppStrings.of(context).playAll.toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ),
                  if (_isArtist) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => player.startRadio(_tracks.first),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: MonolithTheme.cardBackground(isDark),
                          foregroundColor: isDark ? Colors.white : Colors.black,
                          side: BorderSide(
                            color: MonolithTheme.border(isDark),
                            width: 1,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                        ),
                        icon: const Icon(Icons.radio, size: 18),
                        label: Text(
                          AppStrings.of(context).artistRadio.toUpperCase(),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (!isMonolith && _tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: context.select<SettingsService, AppUiStyle>(
                          (s) => s.uiStyle) ==
                      AppUiStyle.liquid
                  ? GlassButton.custom(
                      onTap: () => player.playAll(_tracks),
                      style: GlassButtonStyle.prominent,
                      shape:
                          const LiquidRoundedSuperellipse(borderRadius: 24),
                      height: 50,
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(CupertinoIcons.play_fill, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              AppStrings.of(context).playAll.toUpperCase(),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed: () => player.playAll(_tracks),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30)),
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(AppStrings.of(context).playAll.toUpperCase(),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
            ),
          ),
        if (!isMonolith && _isArtist && _tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: OutlinedButton.icon(
                onPressed: _artistRadio,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                ),
                icon: const Icon(Icons.radio),
                label: Text(AppStrings.of(context).artistRadio.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        if (_tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              child: _buildTracksHeader(isDark),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final t = _tracks[index];
                return TrackListTile(
                  track: t,
                  tracks: _tracks,
                  index: index,
                  showInfoText: true,
                  isSelectionMode: _selectionMode,
                  isSelected: _selectedTrackIds.contains(t.id),
                  onToggleSelect: () => _toggleSelectTrack(t.id),
                  onPlay: () => player.playAll(_tracks.sublist(index)),
                );
              },
              childCount: _tracks.length,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAlbums(),
                _buildPlaylists(),
                _buildFans(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTracksList(bool isDark) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: AppTheme.primaryGreen));
    } else if (_error != null) {
      return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));
    } else if (_tracks.isEmpty) {
      final hasCollections = _albums.isNotEmpty || _playlists.isNotEmpty;
      return SilkyScroll(
        builder: (context, controller, physics, _) => ListView(
          controller: controller,
          physics: physics,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          children: [
            if (!hasCollections)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text('No tracks found',
                      style: TextStyle(color: Colors.white54)),
                ),
              ),
            _buildAlbums(),
            _buildPlaylists(),
            _buildFans(),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: SilkyScroll(
        builder: (context, controller, physics, _) => ListView.builder(
          controller: controller,
          physics: physics,
          itemCount: _tracks.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildTracksHeader(isDark);
          }
          final trackIndex = index - 1;
          if (trackIndex == _tracks.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildAlbums(),
                  _buildPlaylists(),
                  _buildFans(),
                ],
              ),
            );
          }
          final t = _tracks[trackIndex];
          return TrackListTile(
            track: t,
            tracks: _tracks,
            index: trackIndex,
            showInfoText: true,
            isSelectionMode: _selectionMode,
            isSelected: _selectedTrackIds.contains(t.id),
            onToggleSelect: () => _toggleSelectTrack(t.id),
            onPlay: () => context
                .read<AudioPlayerService>()
                .playAll(_tracks.sublist(trackIndex)),
          );
        },
      ),
      ),
    );
  }

  void _toggleSelectTrack(String id) {
    setState(() {
      if (_selectedTrackIds.contains(id)) {
        _selectedTrackIds.remove(id);
      } else {
        _selectedTrackIds.add(id);
      }
    });
  }

  List<Track> get _selectedTracks =>
      _tracks.where((t) => _selectedTrackIds.contains(t.id)).toList();

  Widget _buildTracksHeader(bool isDark) {
    final uiStyle = context.read<SettingsService>().uiStyle;
    final isMonolith = uiStyle == AppUiStyle.monolith;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isMonolith
        ? MonolithTheme.mutedText(isDark)
        : (isDark ? Colors.white60 : Colors.black54);
    final selected = _selectedTracks;
    final s = AppStrings.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _isArtist ? s.topSongs : s.tracksLabel,
                style: TextStyle(
                  color: textColor,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '(${_tracks.length})',
                style: isMonolith
                    ? MonolithTheme.monoStyle(
                        isDark: isDark,
                        fontSize: 13,
                        color: subColor,
                      )
                    : TextStyle(color: subColor, fontSize: 13),
              ),
              const Spacer(),
              if (isMonolith)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectionMode = !_selectionMode;
                      if (!_selectionMode) _selectedTrackIds.clear();
                    });
                  },
                  child: Text(
                    _selectionMode ? s.doneLabel : s.selectLabel,
                    style: MonolithTheme.monoStyle(
                      isDark: isDark,
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                )
              else
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _selectionMode = !_selectionMode;
                      if (!_selectionMode) _selectedTrackIds.clear();
                    });
                  },
                  icon: Icon(
                    _selectionMode
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    size: 18,
                  ),
                  label: Text(_selectionMode ? s.doneLabel : s.selectLabel),
                ),
            ],
          ),
          if (_selectionMode)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        if (_selectedTrackIds.length == _tracks.length) {
                          _selectedTrackIds.clear();
                        } else {
                          _selectedTrackIds
                            ..clear()
                            ..addAll(_tracks.map((t) => t.id));
                        }
                      });
                    },
                    child: Text(_selectedTrackIds.length == _tracks.length
                        ? s.clearAllLabel
                        : s.selectAllLabel),
                  ),
                  if (selected.isNotEmpty) ...[
                    ElevatedButton.icon(
                      onPressed: () =>
                          showAddTracksToLibrarySheet(context, selected),
                      icon: const Icon(Icons.library_add_rounded, size: 16),
                      label: Text(s.addCountLabel(selected.length)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.black,
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) =>
                              BatchDownloadDialog(tracks: selected),
                        );
                      },
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: Text(s.downloadCountLabel(selected.length)),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
