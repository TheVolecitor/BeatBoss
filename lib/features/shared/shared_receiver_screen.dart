import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/discovery/discovery_models.dart';
import '../../core/discovery/discovery_service.dart';
import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/share_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/monolith_theme.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/device_spec.dart';
import '../../core/utils/platform_helper.dart';
import 'addon_detail_screen.dart';
import 'track_menu.dart';
import 'universal_image.dart';

/// Opens a decoded [SharePayload] in the appropriate receiver UI.
Future<void> openSharedPayload(
  BuildContext context,
  SharePayload payload, {
  void Function(String query, {String? addonId})? onSearchQuery,
}) async {
  final addonService = context.read<AddonService>();
  final isInstalled = payload.isDiscoveryAddon ||
      addonService.installedAddons.any((a) => a.id == payload.addonId);

  if (payload.type == ShareEntityType.track) {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SharedTrackScreen(
          payload: payload,
          addonInstalled: isInstalled,
          onSearchQuery: onSearchQuery,
        ),
      ),
    );
    return;
  }

  // Playlist / Album / Artist
  if (payload.isDiscoveryAddon) {
    final provider = payload.discoveryProvider ?? DiscoveryProviderId.ytmusic;
    final discovery = context.read<DiscoveryService>();
    final pl = DiscoveryPlaylist(
      id: payload.id,
      title: payload.title,
      subtitle: payload.artist,
      coverUrl: payload.artworkUrl,
      provider: provider,
      browseId: payload.browseId ??
          (payload.type == ShareEntityType.album ? 'album' : null),
    );
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => AddonDetailScreen(
          id: pl.id,
          type: payload.type == ShareEntityType.album
              ? AddonDetailType.album
              : AddonDetailType.playlist,
          addonId: payload.addonId,
          initialTitle: payload.title,
          initialArtwork: payload.artworkUrl,
          initialSubtitle: '${provider.label} · ${payload.artist}',
          customTrackLoader: () => discovery.loadPlaylistTracks(pl),
        ),
      ),
    );
    return;
  }

  if (isInstalled) {
    final detailType = switch (payload.type) {
      ShareEntityType.album => AddonDetailType.album,
      ShareEntityType.artist => AddonDetailType.artist,
      _ => AddonDetailType.playlist,
    };
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => AddonDetailScreen(
          id: payload.id,
          type: detailType,
          addonId: payload.addonId,
          initialTitle: payload.title,
          initialArtwork: payload.artworkUrl,
          initialSubtitle: payload.artist,
        ),
      ),
    );
    return;
  }

  // Marked addon not installed -> fallback receiver screen
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => SharedCollectionFallbackScreen(
        payload: payload,
        onSearchQuery: onSearchQuery,
      ),
    ),
  );
}

class SharedTrackScreen extends StatelessWidget {
  final SharePayload payload;
  final bool addonInstalled;
  final void Function(String query, {String? addonId})? onSearchQuery;

  const SharedTrackScreen({
    super.key,
    required this.payload,
    required this.addonInstalled,
    this.onSearchQuery,
  });

  Track _toTrack(AddonService addonService) {
    final resolvedAddonId = addonInstalled && !payload.isDiscoveryAddon
        ? payload.addonId
        : (addonService.activeAddonId ?? 'com.beatboss.ytmusic');
    return Track(
      id: payload.id.isNotEmpty
          ? payload.id
          : '${payload.title}_${payload.artist}',
      title: payload.title,
      artist: payload.artist,
      albumTitle: payload.album,
      albumCover: payload.artworkUrl,
      duration: payload.durationSeconds,
      addonId: resolvedAddonId,
    );
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final addonService = context.watch<AddonService>();
    final localLib = context.watch<LocalLibraryService>();
    final player = context.read<AudioPlayerService>();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final accent = Color(settings.accentColorValue);
    final shellBg = AppTheme.shellBackground(isDark, settings.uiStyle);
    final track = _toTrack(addonService);
    final isFav = localLib.isFavourite(track.id.toString());
    final durText = _formatDuration(payload.durationSeconds);

    final useBlur = !DeviceSpec.isTv &&
        (kIsWeb || (!PlatformHelper.isWindows && !PlatformHelper.isLinux));

    return Scaffold(
      backgroundColor: shellBg,
      body: Stack(
        children: [
          if (payload.artworkUrl != null && payload.artworkUrl!.isNotEmpty)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 360,
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: isDark ? 0.35 : 0.22,
                      child: AppArtworkImage(
                        imageUrl: payload.artworkUrl!,
                        fit: BoxFit.cover,
                        memCacheWidth: 256,
                      ),
                    ),
                    if (useBlur)
                      BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                        child: const SizedBox.shrink(),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            shellBg.withValues(alpha: 0.65),
                            shellBg,
                          ],
                          stops: const [0.1, 0.72, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            tooltip: 'Back',
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                isMonolith ? 2 : 999,
                              ),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              'Shared via ${payload.addonName}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(isMonolith ? 2 : 18),
                        child: SizedBox(
                          width: 220,
                          height: 220,
                          child: payload.artworkUrl != null &&
                                  payload.artworkUrl!.isNotEmpty
                              ? AppArtworkImage(
                                  imageUrl: payload.artworkUrl!,
                                  width: 220,
                                  height: 220,
                                  memCacheWidth: 440,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  color: isDark
                                      ? Colors.white10
                                      : Colors.black12,
                                  child: const Icon(
                                    Icons.music_note_rounded,
                                    size: 72,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        payload.title,
                        textAlign: TextAlign.center,
                        style: isMonolith
                            ? MonolithTheme.displayStyle(
                                isDark: isDark,
                                fontSize: 24,
                                letterSpacing: 0.8,
                              )
                            : const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (payload.artist.isNotEmpty) payload.artist,
                          if (payload.album != null &&
                              payload.album!.isNotEmpty)
                            payload.album!,
                          if (durText.isNotEmpty) durText,
                        ].join(' · '),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      if (!addonInstalled) ...[
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.12),
                            borderRadius:
                                BorderRadius.circular(isMonolith ? 2 : 14),
                            border: Border.all(
                              color: Colors.amber.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.extension_off_rounded,
                                    color: Colors.amber,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${payload.addonName} is not installed',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Search in your other installed addons using the shared track metadata instead.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color:
                                      isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                              if (onSearchQuery != null) ...[
                                const SizedBox(height: 10),
                                FilledButton.tonalIcon(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    onSearchQuery!(
                                      '${payload.title} ${payload.artist}'
                                          .trim(),
                                    );
                                  },
                                  icon: const Icon(Icons.search_rounded,
                                      size: 17),
                                  label: const Text('Search in Other Addons'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      // Primary Play + Secondary actions
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.black,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                      isMonolith ? 2 : 14),
                                ),
                              ),
                              onPressed: () {
                                player.playTrack(track);
                                AppToast.show(
                                    context, 'Playing ${track.title}');
                              },
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text(
                                'Play',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton.filledTonal(
                            onPressed: () async {
                              await localLib.toggleFavourite(track);
                              if (context.mounted) {
                                AppToast.show(
                                  context,
                                  isFav
                                      ? 'Removed from Library'
                                      : 'Added to Library',
                                );
                              }
                            },
                            icon: Icon(
                              isFav
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: isFav ? accent : null,
                            ),
                            tooltip: isFav
                                ? 'Remove from Library'
                                : 'Add to Library',
                          ),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            onPressed: () =>
                                downloadTrackWithFeedback(context, track),
                            icon: const Icon(Icons.download_rounded),
                            tooltip: 'Download',
                          ),
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            onPressed: () => ShareService.shareEntity(
                              context,
                              type: ShareEntityType.track,
                              id: track.id.toString(),
                              title: track.title,
                              artist: track.artist,
                              album: track.albumTitle,
                              artworkUrl: track.albumCover,
                              durationSeconds: track.duration,
                              sourceAddonId: payload.addonId,
                              fromDiscovery: payload.isDiscoveryAddon,
                            ),
                            icon: const Icon(Icons.share_rounded),
                            tooltip: 'Share',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              player.playNext(track);
                              AppToast.show(
                                  context, 'Playing next: ${track.title}');
                            },
                            icon: const Icon(Icons.playlist_play_rounded,
                                size: 18),
                            label: const Text('Play Next'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              player.addToQueue(track);
                              AppToast.show(
                                  context, 'Added to queue: ${track.title}');
                            },
                            icon: const Icon(Icons.queue_music_rounded,
                                size: 18),
                            label: const Text('Add to Queue'),
                          ),
                          if (onSearchQuery != null)
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.of(context).pop();
                                onSearchQuery!(
                                  '${payload.title} ${payload.artist}'.trim(),
                                );
                              },
                              icon: const Icon(Icons.search_rounded, size: 18),
                              label: const Text('Search'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SharedCollectionFallbackScreen extends StatelessWidget {
  final SharePayload payload;
  final void Function(String query, {String? addonId})? onSearchQuery;

  const SharedCollectionFallbackScreen({
    super.key,
    required this.payload,
    this.onSearchQuery,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final addonService = context.watch<AddonService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isMonolith = settings.uiStyle == AppUiStyle.monolith;
    final accent = Color(settings.accentColorValue);
    final addons = addonService.installedAddons;
    final searchTerm =
        '${payload.title} ${payload.artist}'.trim();

    return Scaffold(
      backgroundColor: AppTheme.shellBackground(isDark, settings.uiStyle),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('Shared ${payload.type.label}'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(isMonolith ? 2 : 16),
                  child: SizedBox(
                    width: 180,
                    height: 180,
                    child: payload.artworkUrl != null &&
                            payload.artworkUrl!.isNotEmpty
                        ? AppArtworkImage(
                            imageUrl: payload.artworkUrl!,
                            width: 180,
                            height: 180,
                            memCacheWidth: 360,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            color: isDark ? Colors.white10 : Colors.black12,
                            child: const Icon(Icons.album_rounded, size: 64),
                          ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  payload.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (payload.artist.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    payload.artist,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: isDark ? Colors.white70 : Colors.black54,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(isMonolith ? 2 : 14),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.extension_off_rounded,
                              color: Colors.amber, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${payload.addonName} is not installed',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Search in another installed addon using the shared metadata instead.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (onSearchQuery != null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onSearchQuery!(searchTerm);
                      },
                      icon: const Icon(Icons.search_rounded),
                      label: const Text(
                        'Search in Other Addons',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (addons.isNotEmpty && onSearchQuery != null) ...[
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Or search directly with:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white60 : Colors.black54,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...addons.map(
                    (addon) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.extension_rounded),
                        title: Text(addon.name),
                        trailing: const Icon(Icons.arrow_forward_ios_rounded,
                            size: 16),
                        onTap: () {
                          Navigator.of(context).pop();
                          onSearchQuery!(searchTerm, addonId: addon.id);
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

