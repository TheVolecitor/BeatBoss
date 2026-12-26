import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/share_service.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/platform_helper.dart';
import '../queue/queue_widgets.dart';
import '../shared/artist_navigation.dart';

const MethodChannel _castChannel = MethodChannel('com.beatboss.app/cast');

/// Opens the system Cast / Media Output switcher (including Android Auto on
/// Android) or shows a hint on desktop/web.
Future<void> openCastOutputSwitcher(BuildContext context) async {
  if (!kIsWeb && PlatformHelper.isAndroid) {
    try {
      final opened =
          await _castChannel.invokeMethod<bool>('openOutputSwitcher') ?? false;
      if (!opened && context.mounted) {
        AppToast.show(
          context,
          'Use your device Cast / Media Output panel to select a speaker or Android Auto',
        );
      }
      return;
    } catch (_) {}
  }
  if (context.mounted) {
    AppToast.show(
      context,
      'Use your system audio output / Cast menu to switch playback device',
    );
  }
}

/// Opens the artist page for [track], falling back to a name search.
/// If [track.artist] has multiple comma-separated artists, opens a picker.
Future<void> openArtistForTrack(BuildContext context, Track track) async {
  final artists = splitArtists(track.artist);
  if (artists.length > 1) {
    await openArtistByName(context, track.artist);
    return;
  }
  final artistId = track.artistId;
  final addonId = track.addonId;
  if (artistId != null && addonId != null) {
    openArtistPage(context,
        id: artistId, addonId: addonId, name: track.artist);
    return;
  }
  // The track doesn't carry an artist id, so look the artist up by name.
  if (!await openArtistByName(context, track.artist) && context.mounted) {
    AppToast.show(context, AppStrings.of(context).noArtistPageFound(track.artist),
        isError: true);
  }
}

/// Whether [track] carries a non-empty album title.
bool trackHasAlbum(Track track) =>
    (track.albumTitle?.trim().isNotEmpty ?? false);

/// Whether [track] is not already downloaded or downloading.
bool canDownloadTrack(BuildContext context, Track track) {
  final dm = context.read<DownloadManagerService>();
  return !dm.isDownloaded(track.id) && !dm.isDownloading(track.id);
}

/// Opens the album page for [track] when [track.albumTitle] is supplied.
Future<void> openAlbumForTrack(BuildContext context, Track track) async {
  final albumTitle = track.albumTitle?.trim() ?? '';
  if (albumTitle.isEmpty) return;
  final albumId = track.albumId;
  final addonId = track.addonId;
  if (albumId != null &&
      albumId.isNotEmpty &&
      addonId != null &&
      addonId.isNotEmpty) {
    openAlbumPage(
      context,
      id: albumId,
      addonId: addonId,
      title: albumTitle,
      artwork: track.albumCover,
    );
    return;
  }
  if (!await openAlbumByName(context, albumTitle, artistName: track.artist) &&
      context.mounted) {
    AppToast.show(context, 'No album page found for "$albumTitle"',
        isError: true);
  }
}

/// Opens the page of the artist of [track]. The tooltip shows on long-press.
class GoToArtistButton extends StatelessWidget {
  final Track track;
  final Color? color;
  final double iconSize;

  const GoToArtistButton({
    super.key,
    required this.track,
    this.color,
    this.iconSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.person_outline),
      iconSize: iconSize,
      color: color,
      tooltip: AppStrings.of(context).goToArtist,
      onPressed: () => openArtistForTrack(context, track),
    );
  }
}

/// Starts a radio from [track], or stops the running one. Green while a radio
/// is playing. The tooltip shows on long-press.
class RadioButton extends StatelessWidget {
  final Track track;
  final Color? color;
  final Color activeColor;
  final double iconSize;

  const RadioButton({
    super.key,
    required this.track,
    required this.activeColor,
    this.color,
    this.iconSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    final on = context.select<AudioPlayerService, bool>(
      (p) => p.radioSeed != null,
    );
    final s = AppStrings.of(context);
    return IconButton(
      icon: const Icon(Icons.radio),
      iconSize: iconSize,
      color: on ? activeColor : color,
      tooltip: on ? s.stopRadio : s.startRadio,
      onPressed: () =>
          toggleRadio(context, context.read<AudioPlayerService>(), track),
    );
  }
}

/// Opens the Share dialog for [track] from any player screen.
Future<void> shareCurrentTrack(BuildContext context, Track track) {
  return ShareService.shareEntity(
    context,
    type: ShareEntityType.track,
    id: track.id.toString(),
    title: track.title,
    artist: track.artist,
    album: track.albumTitle,
    artworkUrl: track.albumCover,
    durationSeconds: track.duration,
    sourceAddonId: track.addonId,
  );
}
