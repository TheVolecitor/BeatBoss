import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/local_library_service.dart';
import '../../core/services/share_service.dart';
import '../../core/utils/app_toast.dart';
import '../player/now_playing_actions.dart';
import '../queue/queue_widgets.dart';

/// Menu action ids shared by every track menu.
class TrackMenuAction {
  static const addQueue = 'add_queue';
  static const playNext = 'play_next';
  static const startRadio = 'start_radio';
  static const addLibrary = 'add_library';
  static const download = 'download';
  static const cast = 'cast';
  static const share = 'share';
}

PopupMenuItem<String> _item(String value, IconData icon, String label) {
  return PopupMenuItem(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Text(label),
      ],
    ),
  );
}

/// The entries every track menu has: queue, play next, radio, library and
/// (optionally) download.
List<PopupMenuEntry<String>> trackMenuItems({
  bool includeDownload = true,
  AppStrings? strings,
}) {
  final s = strings ?? AppStrings.forCode('en');
  return [
    _item(TrackMenuAction.addQueue, Icons.queue_music, s.addToQueue),
    _item(TrackMenuAction.playNext, Icons.playlist_play, s.playNext),
    _item(TrackMenuAction.startRadio, Icons.radio, s.startRadio),
    _item(TrackMenuAction.addLibrary, Icons.library_add, s.addToLibrary),
    if (includeDownload)
      _item(TrackMenuAction.download, Icons.download, s.downloadLabel),
    _item(TrackMenuAction.cast, Icons.cast_rounded, s.castLabel),
    _item(TrackMenuAction.share, Icons.share_rounded, 'Share'),
  ];
}

/// Runs one of the [TrackMenuAction]s. Returns false for any other action so
/// the caller can handle its own entries.
bool handleTrackMenuAction(
  BuildContext context,
  Track track,
  String action, {
  bool fromSearch = false,
  bool fromDiscovery = false,
}) {
  final player = context.read<AudioPlayerService>();
  final s = AppStrings.of(context);
  switch (action) {
    case TrackMenuAction.addQueue:
      player.addToQueue(track);
      AppToast.show(context, s.addedToQueue(track.title));
      return true;
    case TrackMenuAction.playNext:
      player.playNext(track);
      AppToast.show(context, s.playingNext(track.title));
      return true;
    case TrackMenuAction.startRadio:
      startRadioWithFeedback(context, player, track);
      return true;
    case TrackMenuAction.addLibrary:
      showAddToLibrarySheet(context, track);
      return true;
    case TrackMenuAction.download:
      downloadTrackWithFeedback(context, track);
      return true;
    case TrackMenuAction.cast:
      if (player.currentTrack?.id != track.id) {
        player.playSingleTrack(track);
      }
      openCastOutputSwitcher(context);
      return true;
    case TrackMenuAction.share:
      ShareService.shareEntity(
        context,
        type: ShareEntityType.track,
        id: track.id.toString(),
        title: track.title,
        artist: track.artist,
        album: track.albumTitle,
        artworkUrl: track.albumCover,
        durationSeconds: track.duration,
        sourceAddonId: track.addonId,
        fromSearch: fromSearch,
        fromDiscovery: fromDiscovery,
      );
      return true;
  }
  return false;
}

Future<void> downloadTrackWithFeedback(
    BuildContext context, Track track) async {
  final addons = context.read<AddonService>();
  final downloads = context.read<DownloadManagerService>();
  final s = AppStrings.of(context);
  AppToast.show(context, s.preparingDownload(track.title));
  String? url = track.streamURL;
  var downloadTrack = track;
  if (url == null || url.isEmpty) {
    final res = await addons.getStreamResult(
      track.addonTrackId ?? track.id,
      addonId: track.addonId,
      isrc: track.isrc,
      title: track.title,
      artist: track.artist,
    );
    url = res?.url;
    if (res != null) {
      downloadTrack = res.enrichTrack(track);
    }
  }
  if (!context.mounted) return;
  if (url != null && url.isNotEmpty) {
    downloads.downloadTrack(track: downloadTrack, streamUrl: url);
    AppToast.show(context, s.downloadingTrack(track.title));
  } else {
    AppToast.show(context, s.failedDownloadUrl, isError: true);
  }
}

/// Bottom sheet listing the local and cloud libraries [track] can go into.
Future<void> showAddToLibrarySheet(BuildContext context, Track track) =>
    showAddTracksToLibrarySheet(context, [track]);

/// Bottom sheet listing the local and cloud libraries [tracks] can go into,
/// including an inline "+ Create New Library" option.
Future<void> showAddTracksToLibrarySheet(
    BuildContext context, List<Track> tracks) async {
  if (tracks.isEmpty) return;
  final addons = context.read<AddonService>();
  final local = context.read<LocalLibraryService>();
  final s = AppStrings.of(context);

  final cloudLibraries = await addons.getLibraries();
  final localLibraries = local.getLibraries();
  if (!context.mounted) return;

  Future<void> add(
      BuildContext sheet, String name, Future<bool> Function() action) async {
    Navigator.pop(sheet);
    final ok = await action();
    if (context.mounted) {
      final msg = ok
          ? (tracks.length == 1
              ? s.addedOneToTarget(name)
              : s.addedCountToTarget(tracks.length, name))
          : s.failedToAdd;
      AppToast.show(
        context,
        msg,
        isError: !ok,
      );
    }
  }

  Future<void> createAndAdd(BuildContext sheet) async {
    Navigator.pop(sheet);
    final controller = TextEditingController();
    final createdName = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        void submit() {
          final name = controller.text.trim();
          if (name.isEmpty) return;
          Navigator.pop(dialogContext, name);
        }

        return AlertDialog(
          title: Text(s.newPlaylist),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(labelText: s.playlistNameLabel),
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
              child: Text(s.createAndAdd),
            ),
          ],
        );
      },
    );
    if (createdName == null || createdName.isEmpty || !context.mounted) return;
    final lib = await local.createLibrary(createdName);
    var ok = true;
    for (final t in tracks) {
      final added = await local.addTrackToLibrary(lib.id, t);
      if (!added) ok = false;
    }
    if (context.mounted) {
      final itemLabel = tracks.length == 1
          ? tracks.first.title
          : s.nTracksLabel(tracks.length);
      AppToast.show(
        context,
        ok
            ? s.createdAndAdded(createdName, itemLabel)
            : s.createdSomeFailed(createdName),
        isError: !ok,
      );
    }
  }

  showModalBottomSheet(
    context: context,
    builder: (sheet) {
      final scheme = Theme.of(sheet).colorScheme;
      final sheetStrings = AppStrings.of(sheet);
      Widget header(String text) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(text,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurfaceVariant)),
          );

      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
            0, 16, 0, 20 + MediaQuery.of(sheet).viewPadding.bottom),
        children: [
          ListTile(
            leading: Icon(Icons.add_circle_outline, color: scheme.primary),
            title: Text(sheetStrings.createNewPlaylist),
            subtitle: Text(
              tracks.length == 1
                  ? sheetStrings.createPlaylistAddOne
                  : sheetStrings.createPlaylistAddMany(tracks.length),
            ),
            onTap: () => createAndAdd(sheet),
          ),
          if (localLibraries.isNotEmpty) ...[
            header(sheetStrings.localLibrariesHeader),
            for (final lib in localLibraries)
              ListTile(
                leading: Icon(Icons.folder, color: scheme.primary),
                title: Text(lib.name),
                onTap: () => add(sheet, lib.name, () async {
                  var ok = true;
                  for (final t in tracks) {
                    final res = await local.addTrackToLibrary(lib.id, t);
                    if (!res) ok = false;
                  }
                  return ok;
                }),
              ),
          ],
          if (cloudLibraries.isNotEmpty) ...[
            header(sheetStrings.cloudLibrariesHeader),
            for (final lib in cloudLibraries)
              ListTile(
                leading: Icon(Icons.cloud, color: scheme.primary),
                title: Text(lib.name),
                onTap: () => add(sheet, lib.name,
                    () => addons.addTracksToLibrary(lib.id, tracks)),
              ),
          ],
        ],
      );
    },
  );
}

/// A "more" button with the shared track menu, used on media cards.
class TrackMenuButton extends StatelessWidget {
  final Track track;

  /// Overrides the default round "more" icon.
  final Widget? icon;

  const TrackMenuButton({super.key, required this.track, this.icon});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return PopupMenuButton<String>(
      icon: icon ??
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.more_vert, size: 16, color: Colors.white),
          ),
      onSelected: (value) => handleTrackMenuAction(context, track, value),
      itemBuilder: (_) => trackMenuItems(strings: s),
    );
  }
}
