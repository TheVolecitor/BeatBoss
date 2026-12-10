import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'universal_image.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liquid_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/services/local_library_service.dart';

import '../../core/services/audio_player_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/models/models.dart';
import '../../core/utils/app_toast.dart';
import 'marquee_text.dart';
import 'track_menu.dart';

/// Reusable Track List Tile - used across search, library, favourites
class TrackListTile extends StatelessWidget {
  final Track track;
  final List<Track> tracks;
  final int index;
  final String? libraryId;
  final VoidCallback? onRemove;

  /// Replaces what tapping the row (or its play button) does when this track
  /// isn't the current one. By default it plays just this track.
  final VoidCallback? onPlay;

  const TrackListTile({
    super.key,
    required this.track,
    required this.tracks,
    required this.index,
    this.libraryId,
    this.onRemove,
    this.onPlay,
    this.removeLabel,
    this.showInfoText = false,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onToggleSelect,
  });

  final String? removeLabel;
  final bool showInfoText;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onToggleSelect;

  @override
  Widget build(BuildContext context) {
    final player = context.read<AudioPlayerService>();
    final playerState =
        context.select<AudioPlayerService, ({bool isCurrent, bool isPlaying})>(
      (p) {
        final isCur = p.currentTrack?.id == track.id;
        return (isCurrent: isCur, isPlaying: isCur && p.isPlaying);
      },
    );
    final uiSettings = context.select<
        SettingsService,
        ({
          bool isDark,
          bool compact,
          double cardRadius,
          bool showArt,
          bool showBadges,
          AppUiStyle uiStyle,
        })>(
      (s) => (
        isDark: s.isDarkMode,
        compact: s.compactTrackList,
        cardRadius: s.cardRadius,
        showArt: s.showTrackArtInLists,
        showBadges: s.showQualityBadges,
        uiStyle: s.uiStyle,
      ),
    );
    final localLibrary = context.read<LocalLibraryService>();
    final isDark = uiSettings.isDark;
    final uiStyle = uiSettings.uiStyle;
    final s = AppStrings.of(context);

    final isCurrentTrack = playerState.isCurrent;
    final isPlaying = playerState.isPlaying;
    final isCompact = uiSettings.compact;
    final isFirst = index == 0;
    final isLast = tracks.isEmpty || index >= tracks.length - 1;
    final effectiveRadius = switch (uiStyle) {
      AppUiStyle.aurora || AppUiStyle.liquid => 16.0,
      AppUiStyle.mornye => 12.0,
      AppUiStyle.monolith => 0.0,
      AppUiStyle.beatboss => uiSettings.cardRadius,
    };
    final r = Radius.circular(effectiveRadius);
    final tileRadius = isCompact
        ? BorderRadius.vertical(
            top: isFirst ? r : Radius.zero,
            bottom: isLast ? r : Radius.zero,
          )
        : BorderRadius.circular(effectiveRadius);

    void handleTap() {
      if (isSelectionMode) {
        onToggleSelect?.call();
        return;
      }
      if (isCurrentTrack) {
        player.togglePlayPause();
      } else {
        (onPlay ?? () => player.playSingleTrack(track))();
      }
    }

    final leadingWidget = isSelectionMode
        ? Checkbox(
            value: isSelected,
            activeColor: AppTheme.primaryGreen,
            checkColor: Colors.black,
            onChanged: (_) => onToggleSelect?.call(),
          )
        : (uiSettings.showArt
            ? Stack(
                children: [
                  _buildLeading(
                    track,
                    size: isCompact
                        ? 38
                        : (uiStyle == AppUiStyle.monolith ? 44 : 50),
                    radius: uiStyle == AppUiStyle.monolith
                        ? 0
                        : (uiStyle == AppUiStyle.liquid ? 10 : 6),
                  ),
                  if (isPlaying)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black38,
                          borderRadius: BorderRadius.circular(
                            uiStyle == AppUiStyle.monolith
                                ? 0
                                : (uiStyle == AppUiStyle.liquid ? 10 : 6),
                          ),
                        ),
                        child: Center(
                          child: _MusicVisualizer(
                            color: Colors.white,
                            size: isCompact ? 16 : 20,
                          ),
                        ),
                      ),
                    ),
                ],
              )
            : (isPlaying
                ? const SizedBox(
                    width: 28,
                    child: Center(
                      child:
                          _MusicVisualizer(color: Colors.white, size: 20),
                    ),
                  )
                : null));

    final tileContent = Material(
      type: MaterialType.transparency,
      child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (uiStyle == AppUiStyle.liquid)
                RepaintBoundary(
                  child: GlassListTile(
                    contentPadding: EdgeInsets.symmetric(
                        horizontal: 12, vertical: isCompact ? 2 : 6),
                  leading: leadingWidget,
                  onTap: handleTap,
        title: Row(
          children: [
            Expanded(
              child: MarqueeText(
                uiStyle == AppUiStyle.monolith
                    ? track.title.toUpperCase()
                    : track.title,
                style: uiStyle == AppUiStyle.monolith
                    ? MonolithTheme.displayStyle(
                        isDark: isDark,
                        fontSize: 14,
                        letterSpacing: 0.5,
                        color: isCurrentTrack
                            ? Theme.of(context).colorScheme.primary
                            : (isDark ? Colors.white : Colors.black87),
                      )
                    : TextStyle(
                        fontWeight:
                            isCurrentTrack ? FontWeight.bold : FontWeight.w600,
                        color: isCurrentTrack
                            ? AppTheme.primaryGreen
                            : (isDark ? Colors.white : Colors.black87),
                      ),
              ),
            ),
            if (uiSettings.showBadges && track.isHiRes) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('Hi-Res',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    )),
              ),
            ],
          ],
        ),
        subtitle: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: MarqueeText(
                uiStyle == AppUiStyle.monolith
                    ? track.artist.toUpperCase()
                    : track.artist,
                style: uiStyle == AppUiStyle.monolith
                    ? MonolithTheme.monoStyle(
                        isDark: isDark,
                        fontSize: 11,
                        color: isCurrentTrack
                            ? Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.75)
                            : MonolithTheme.mutedText(isDark),
                      )
                    : TextStyle(
                        color: isCurrentTrack
                            ? AppTheme.primaryGreen.withOpacity(0.7)
                            : (isDark ? Colors.white54 : Colors.black54),
                      ),
              ),
            ),
            if (showInfoText && track.infoText != null && track.infoText!.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : Colors.black12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    track.infoText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Play/Pause toggle or just play
            if (uiStyle == AppUiStyle.monolith)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Material(
                  color: Theme.of(context).colorScheme.primary,
                  child: InkWell(
                    onTap: () {
                      if (isCurrentTrack) {
                        player.togglePlayPause();
                      } else {
                        (onPlay ?? () => player.playSingleTrack(track))();
                      }
                    },
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              )
            else if (uiStyle == AppUiStyle.liquid)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Material(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.14),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      if (isCurrentTrack) {
                        player.togglePlayPause();
                      } else {
                        (onPlay ?? () => player.playSingleTrack(track))();
                      }
                    },
                    child: SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(
                        isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        color: AppTheme.primaryGreen,
                        size: 14,
                      ),
                    ),
                  ),
                ),
              )
            else
              IconButton(
                icon: Icon(
                  isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
                  color: AppTheme.primaryGreen,
                ),
                iconSize: 24,
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: () {
                  if (isCurrentTrack) {
                    player.togglePlayPause();
                  } else {
                    (onPlay ?? () => player.playSingleTrack(track))();
                  }
                },
                tooltip: isPlaying ? s.pauseLabel : s.playLabel,
              ),
            _buildDownloadButton(context, track),
            // More menu
            SizedBox(
              width: 32,
              height: 32,
              child: uiStyle == AppUiStyle.liquid
                  ? GlassPullDownButton(
                      quality: GlassQuality.minimal,
                      icon: Icon(
                        CupertinoIcons.ellipsis,
                        size: 17,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                      buttonWidth: 32,
                      buttonHeight: 32,
                      useRootOverlay: true,
                      items: [
                        GlassMenuItem(
                          title: s.addToQueue,
                          icon: const Icon(Icons.queue_music),
                          onTap: () => _handleMenuAction(
                              context, TrackMenuAction.addQueue),
                        ),
                        GlassMenuItem(
                          title: s.playNext,
                          icon: const Icon(Icons.playlist_play),
                          onTap: () => _handleMenuAction(
                              context, TrackMenuAction.playNext),
                        ),
                        GlassMenuItem(
                          title: s.startRadio,
                          icon: const Icon(Icons.radio),
                          onTap: () => _handleMenuAction(
                              context, TrackMenuAction.startRadio),
                        ),
                        GlassMenuItem(
                          title: s.addToLibrary,
                          icon: const Icon(Icons.library_add),
                          onTap: () => _handleMenuAction(
                              context, TrackMenuAction.addLibrary),
                        ),
                        GlassMenuItem(
                          title: s.castLabel,
                          icon: const Icon(Icons.cast_rounded),
                          onTap: () =>
                              _handleMenuAction(context, TrackMenuAction.cast),
                        ),
                        GlassMenuItem(
                          title: localLibrary.isFavourite(track.id)
                              ? s.unlikeRemove
                              : s.likeTrack,
                          icon: Icon(localLibrary.isFavourite(track.id)
                              ? CupertinoIcons.heart_slash
                              : CupertinoIcons.heart),
                          onTap: () => _handleMenuAction(
                              context,
                              localLibrary.isFavourite(track.id)
                                  ? 'unlike'
                                  : 'like'),
                        ),
                        if (onRemove != null)
                          GlassMenuItem(
                            title: removeLabel ?? s.removeFromLibrary,
                            icon: const Icon(CupertinoIcons.trash),
                            isDestructive: true,
                            onTap: () => _handleMenuAction(context, 'remove'),
                          ),
                      ],
                    )
                  : PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      icon: Icon(Icons.more_vert,
                          color: isDark ? Colors.white54 : Colors.black45),
                      onSelected: (value) => _handleMenuAction(context, value),
                      itemBuilder: (ctx) {
                        final menuStrings = AppStrings.of(ctx);
                        return [
                          ...trackMenuItems(
                              includeDownload: false, strings: menuStrings),
                          PopupMenuItem(
                              value: localLibrary.isFavourite(track.id)
                                  ? 'unlike'
                                  : 'like',
                              child: Text(localLibrary.isFavourite(track.id)
                                  ? menuStrings.unlikeRemove
                                  : menuStrings.likeTrack)),
                          if (onRemove != null)
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(
                                  removeLabel ?? menuStrings.removeFromLibrary,
                                  style: const TextStyle(color: Colors.red)),
                            ),
                        ];
                      },
                    ),
            ),
          ],
        ),
                ),
                )
              else
                ListTile(
                  dense: isCompact,
                  visualDensity:
                      isCompact ? const VisualDensity(vertical: -2) : null,
                  contentPadding: EdgeInsets.symmetric(
                      horizontal: 12, vertical: isCompact ? 0 : 4),
                  leading: leadingWidget,
                  title: Row(
                    children: [
                      Expanded(
                        child: MarqueeText(
                          uiStyle == AppUiStyle.monolith
                              ? track.title.toUpperCase()
                              : track.title,
                          style: uiStyle == AppUiStyle.monolith
                              ? MonolithTheme.displayStyle(
                                  isDark: isDark,
                                  fontSize: 14,
                                  letterSpacing: 0.5,
                                  color: isCurrentTrack
                                      ? Theme.of(context).colorScheme.primary
                                      : (isDark
                                          ? Colors.white
                                          : Colors.black87),
                                )
                              : TextStyle(
                                  fontWeight: isCurrentTrack
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: isCurrentTrack
                                      ? AppTheme.primaryGreen
                                      : (isDark
                                          ? Colors.white
                                          : Colors.black87),
                                ),
                        ),
                      ),
                      if (uiSettings.showBadges && track.isHiRes) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryGreen,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text('Hi-Res',
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              )),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: MarqueeText(
                          uiStyle == AppUiStyle.monolith
                              ? track.artist.toUpperCase()
                              : track.artist,
                          style: uiStyle == AppUiStyle.monolith
                              ? MonolithTheme.monoStyle(
                                  isDark: isDark,
                                  fontSize: 11,
                                  color: isCurrentTrack
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.75)
                                      : MonolithTheme.mutedText(isDark),
                                )
                              : TextStyle(
                                  color: isCurrentTrack
                                      ? AppTheme.primaryGreen
                                          .withValues(alpha: 0.7)
                                      : (isDark
                                          ? Colors.white54
                                          : Colors.black54),
                                ),
                        ),
                      ),
                      if (showInfoText &&
                          track.infoText != null &&
                          track.infoText!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white10 : Colors.black12,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              track.infoText!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white54 : Colors.black54,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (uiStyle == AppUiStyle.monolith)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Material(
                            color: Theme.of(context).colorScheme.primary,
                            child: InkWell(
                              onTap: () {
                                if (isCurrentTrack) {
                                  player.togglePlayPause();
                                } else {
                                  (onPlay ??
                                      () => player.playSingleTrack(track))();
                                }
                              },
                              child: SizedBox(
                                width: 36,
                                height: 36,
                                child: Icon(
                                  isPlaying ? Icons.pause : Icons.play_arrow,
                                  color: Colors.black,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        IconButton(
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_fill,
                            color: AppTheme.primaryGreen,
                          ),
                          iconSize: 24,
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          constraints:
                              const BoxConstraints(minWidth: 32, minHeight: 32),
                          onPressed: () {
                            if (isCurrentTrack) {
                              player.togglePlayPause();
                            } else {
                              (onPlay ?? () => player.playSingleTrack(track))();
                            }
                          },
                          tooltip: isPlaying ? s.pauseLabel : s.playLabel,
                        ),
                      _buildDownloadButton(context, track),
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          iconSize: 20,
                          icon: Icon(Icons.more_vert,
                              color: isDark ? Colors.white54 : Colors.black45),
                          onSelected: (value) =>
                              _handleMenuAction(context, value),
                          itemBuilder: (ctx) {
                            final menuStrings = AppStrings.of(ctx);
                            return [
                              ...trackMenuItems(
                                  includeDownload: false, strings: menuStrings),
                              PopupMenuItem(
                                  value: localLibrary.isFavourite(track.id)
                                      ? 'unlike'
                                      : 'like',
                                  child: Text(localLibrary.isFavourite(track.id)
                                      ? menuStrings.unlikeRemove
                                      : menuStrings.likeTrack)),
                              if (onRemove != null)
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text(
                                      removeLabel ??
                                          menuStrings.removeFromLibrary,
                                      style:
                                          const TextStyle(color: Colors.red)),
                                ),
                            ];
                          },
                        ),
                      ),
                    ],
                  ),
                  onTap: handleTap,
                ),
              if (isCompact && !isLast)
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: 12,
                  endIndent: 12,
                  color: (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.06),
                ),
            ],
          ),
      );

    return RepaintBoundary(
      child: GestureDetector(
        onSecondaryTapUp: (details) =>
            _showContextMenu(context, details.globalPosition, localLibrary),
        child: uiStyle == AppUiStyle.liquid
            ? Padding(
                padding: EdgeInsets.symmetric(vertical: isCompact ? 0 : 4),
                child: LiquidGlassTheme.glassSurface(
                  radius: isCompact ? 0.0 : effectiveRadius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppTheme.primaryGreen.withValues(alpha: 0.14)
                          : isCurrentTrack
                              ? (isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.05))
                              : Colors.transparent,
                      borderRadius: tileRadius,
                      border: isSelected
                          ? Border.all(color: AppTheme.primaryGreen, width: 1.2)
                          : isCurrentTrack
                              ? Border.all(
                                  color: AppTheme.primaryGreen
                                      .withValues(alpha: 0.35),
                                  width: 1)
                              : null,
                    ),
                    child: tileContent,
                  ),
                ),
              )
            : Container(
                margin: EdgeInsets.symmetric(
                    vertical:
                        (isCompact || uiStyle == AppUiStyle.mornye) ? 0 : 4),
                decoration: uiStyle == AppUiStyle.mornye
                    ? BoxDecoration(
                        color: isSelected
                            ? Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.12)
                            : isCurrentTrack
                                ? (isDark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : Colors.black.withValues(alpha: 0.04))
                                : Colors.transparent,
                        border: Border(
                          bottom: BorderSide(
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: isDark ? 0.08 : 0.07),
                            width: 0.5,
                          ),
                        ),
                      )
                    : BoxDecoration(
                        color: isSelected
                            ? AppTheme.primaryGreen.withValues(alpha: 0.14)
                            : isCurrentTrack
                                ? (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05))
                                : (uiStyle == AppUiStyle.aurora
                                    ? Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHigh
                                    : AppTheme.cardBackground(isDark, uiStyle)),
                        borderRadius: tileRadius,
                        border: isSelected
                            ? Border.all(
                                color: AppTheme.primaryGreen, width: 1.2)
                            : isCurrentTrack
                                ? Border.all(
                                    color: AppTheme.primaryGreen
                                        .withValues(alpha: 0.3),
                                    width: 1)
                                : uiStyle == AppUiStyle.monolith
                                    ? Border.all(
                                        color: MonolithTheme.border(isDark),
                                        width: 1)
                                    : null,
                      ),
                child: tileContent,
              ),
      ),
    );
  }

  Future<void> _showLiquidTrackMenuSheet(
    BuildContext context,
    LocalLibraryService localLibrary,
    bool isDark,
  ) {
    final s = AppStrings.of(context);
    final isFav = localLibrary.isFavourite(track.id);
    return GlassModalSheet.show<void>(
      context: context,
      detents: const {GlassSheetDetent.fitted},
      surfaceStyle: GlassSurfaceStyle.solid,
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              GlassGroupedSection(
                surfaceStyle: GlassSurfaceStyle.solid,
                margin: EdgeInsets.zero,
                children: [
                  GlassListTile(
                    leading: const Icon(Icons.queue_music),
                    title: Text(s.addToQueue),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, TrackMenuAction.addQueue);
                    },
                  ),
                  GlassListTile(
                    leading: const Icon(Icons.playlist_play),
                    title: Text(s.playNext),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, TrackMenuAction.playNext);
                    },
                  ),
                  GlassListTile(
                    leading: const Icon(Icons.radio),
                    title: Text(s.startRadio),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, TrackMenuAction.startRadio);
                    },
                  ),
                  GlassListTile(
                    leading: const Icon(Icons.library_add),
                    title: Text(s.addToLibrary),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, TrackMenuAction.addLibrary);
                    },
                  ),
                  GlassListTile(
                    leading: const Icon(Icons.cast_rounded),
                    title: Text(s.castLabel),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, TrackMenuAction.cast);
                    },
                  ),
                  GlassListTile(
                    leading: Icon(
                        isFav ? CupertinoIcons.heart_slash : CupertinoIcons.heart),
                    title: Text(isFav ? s.unlikeRemove : s.likeTrack),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _handleMenuAction(context, isFav ? 'unlike' : 'like');
                    },
                  ),
                  if (onRemove != null)
                    GlassListTile(
                      leading:
                          const Icon(CupertinoIcons.trash, color: Colors.red),
                      title: Text(
                        removeLabel ?? s.removeFromLibrary,
                        style: const TextStyle(color: Colors.red),
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _handleMenuAction(context, 'remove');
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showContextMenu(BuildContext context, Offset globalPosition,
      LocalLibraryService localLibrary) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final s = AppStrings.of(context);
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
      Offset.zero & overlay.size,
    );
    final selected = await showMenu<String>(
      context: context,
      position: position,
      items: [
        ...trackMenuItems(includeDownload: true, strings: s),
        PopupMenuItem(
          value: localLibrary.isFavourite(track.id) ? 'unlike' : 'like',
          child: Text(localLibrary.isFavourite(track.id)
              ? s.unlikeRemove
              : s.likeTrack),
        ),
        if (onRemove != null)
          PopupMenuItem(
            value: 'remove',
            child: Text(removeLabel ?? s.removeFromLibrary,
                style: const TextStyle(color: Colors.red)),
          ),
      ],
    );
    if (selected != null && context.mounted) {
      _handleMenuAction(context, selected);
    }
  }

  // ... (existing helper methods remain the same)
  Widget _buildLeading(Track track, {double size = 50, double radius = 6}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: Colors.grey[800],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: track.albumCover != null && track.albumCover!.isNotEmpty
            ? Builder(
                builder: (ctx) => AppArtworkImage(
                  imageUrl: track.albumCover!,
                  fit: BoxFit.cover,
                  memCacheWidth:
                      (size * MediaQuery.devicePixelRatioOf(ctx)).round(),
                  errorWidget: (_, __, ___) => const Icon(Icons.music_note),
                ),
              )
            : Icon(
                Icons.music_note,
                color: Colors.white54,
                size: size <= 40 ? 18 : 24,
              ),
      ),
    );
  }

  Widget _buildDownloadButton(BuildContext context, Track track) {
    final trackId = track.id.toString();
    final dlState = context.select<
        DownloadManagerService,
        ({bool isDownloaded, bool isDownloading, double? progress})>(
      (dm) {
        final downloading = dm.isDownloading(trackId);
        return (
          isDownloaded: dm.isDownloaded(trackId),
          isDownloading: downloading,
          progress: downloading ? dm.getProgress(trackId) : null,
        );
      },
    );
    final isDownloaded = dlState.isDownloaded;
    final isDownloading = dlState.isDownloading;
    final isDark = context.select<SettingsService, bool>((s) => s.isDarkMode);

    if (isDownloaded) {
      return IconButton(
        icon: Icon(Icons.check_circle, color: AppTheme.primaryGreen),
        iconSize: 20,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
        onPressed: () {}, // Already downloaded
        tooltip: AppStrings.of(context).downloadedLabel,
      );
    } else if (isDownloading) {
      final progress = dlState.progress;
      return Container(
        width: 22,
        height: 22,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Stack(
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: progress != null ? progress / 100 : null,
              strokeWidth: 3,
              backgroundColor: isDark ? Colors.white10 : Colors.black12,
              valueColor:
                  AlwaysStoppedAnimation<Color>(AppTheme.primaryGreen),
            ),
            if (progress != null)
              Text(
                '${progress.toInt()}',
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
          ],
        ),
      );
    } else {
      return IconButton(
        icon: Icon(Icons.download_rounded,
            color: isDark ? Colors.white54 : Colors.black45),
        iconSize: 20,
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 30, minHeight: 32),
        onPressed: () => downloadTrackWithFeedback(context, track),
        tooltip: AppStrings.of(context).downloadLabel,
      );
    }
  }

  void _handleMenuAction(BuildContext context, String action) {
    if (handleTrackMenuAction(context, track, action)) return;
    final localLibrary = context.read<LocalLibraryService>();
    final s = AppStrings.of(context);

    switch (action) {
      case 'like':
      case 'unlike':
        localLibrary.toggleFavourite(track).then((_) {
          if (context.mounted) {
            final isFav = localLibrary.isFavourite(track.id);
            AppToast.show(
              context,
              isFav ? s.addedToLikedSongs : s.removedFromLikedSongs,
            );
          }
        });
        break;
      case 'remove':
        onRemove?.call();
        break;
    }
  }
}

class _MusicVisualizer extends StatefulWidget {
  final Color color;
  final double size;

  const _MusicVisualizer({required this.color, required this.size});

  @override
  State<_MusicVisualizer> createState() => _MusicVisualizerState();
}

class _MusicVisualizerState extends State<_MusicVisualizer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  
  // Pre-calculated sine-like wave values for one period (0.0 to 1.0)
  // This avoids real-time math.sin calls for every bar on every frame.
  static const List<double> _waveData = [
    0.5, 0.7, 0.9, 1.0, 0.9, 0.7, 0.5, 0.3, 0.1, 0.0, 0.1, 0.3
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200), // Slightly slower for smoother look
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.size,
        width: widget.size * 1.2,
        child: CustomPaint(
          painter: _MusicVisualizerPainter(
            animation: _controller,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _MusicVisualizerPainter extends CustomPainter {
  final Animation<double> animation;
  final Color color;

  _MusicVisualizerPainter({
    required this.animation,
    required this.color,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final barWidth = size.width / 6;
    final gap = (size.width - barWidth * 4) / 5;
    final radius = const Radius.circular(2);
    final paint = Paint();
    final waveLen = _MusicVisualizerState._waveData.length;
    final phase = (animation.value * waveLen).floor();

    for (var i = 0; i < 4; i++) {
      final tableIndex = (phase + i * 3) % waveLen;
      final waveVal = _MusicVisualizerState._waveData[tableIndex];
      final baseFactor = 0.2 + (i % 3) * 0.1;
      final heightFactor = (baseFactor + waveVal * 0.7).clamp(0.2, 1.0);
      final barHeight = size.height * heightFactor;
      final left = gap + i * (barWidth + gap);
      final top = size.height - barHeight;

      paint.color = color.withOpacity(0.7 + (waveVal * 0.3));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barWidth, barHeight),
          radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MusicVisualizerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.animation != animation;
}
