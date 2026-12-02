import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/addon_service.dart';
import '../../core/services/audio_player_service.dart';
import '../../core/services/download_manager_service.dart';
import '../../core/services/local_library_service.dart';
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
List<PopupMenuEntry<String>> trackMenuItems({bool includeDownload = true}) => [
      _item(TrackMenuAction.addQueue, Icons.queue_music, 'Add to Queue'),
      _item(TrackMenuAction.playNext, Icons.playlist_play, 'Play Next'),
      _item(TrackMenuAction.startRadio, Icons.radio, 'Start Radio'),
      _item(TrackMenuAction.addLibrary, Icons.library_add, 'Add to Library'),
      if (includeDownload)
        _item(TrackMenuAction.download, Icons.download, 'Download'),
      _item(TrackMenuAction.cast, Icons.cast_rounded, 'Cast'),
    ];

/// Runs one of the [TrackMenuAction]s. Returns false for any other action so
/// the caller can handle its own entries.
bool handleTrackMenuAction(BuildContext context, Track track, String action) {
  final player = context.read<AudioPlayerService>();
  switch (action) {
    case TrackMenuAction.addQueue:
      player.addToQueue(track);
      AppToast.show(context, 'Added "${track.title}" to queue');
      return true;
    case TrackMenuAction.playNext:
      player.playNext(track);
      AppToast.show(context, 'Will play "${track.title}" next');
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
  }
  return false;
}

Future<void> downloadTrackWithFeedback(
    BuildContext context, Track track) async {
  final addons = context.read<AddonService>();
  final downloads = context.read<DownloadManagerService>();
  AppToast.show(context, 'Preparing download for "${track.title}"...');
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
    AppToast.show(context, 'Downloading "${track.title}"');
  } else {
    AppToast.show(context, 'Failed to get download URL', isError: true);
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

  final cloudLibraries = await addons.getLibraries();
  final localLibraries = local.getLibraries();
  if (!context.mounted) return;

  Future<void> add(
      BuildContext sheet, String name, Future<bool> Function() action) async {
    Navigator.pop(sheet);
    final ok = await action();
    if (context.mounted) {
      final countLabel =
          tracks.length == 1 ? '' : ' (${tracks.length} tracks)';
      AppToast.show(
        context,
        ok ? 'Added$countLabel to $name' : 'Failed to add',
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
          title: const Text('New Playlist'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(labelText: 'Playlist Name'),
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: submit,
              child: const Text('Create & Add'),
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
      AppToast.show(
        context,
        ok
            ? 'Created "$createdName" & added ${tracks.length == 1 ? tracks.first.title : '${tracks.length} tracks'}'
            : 'Created "$createdName", some tracks failed to add',
        isError: !ok,
      );
    }
  }

  showModalBottomSheet(
    context: context,
    builder: (sheet) {
      final scheme = Theme.of(sheet).colorScheme;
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
            title: const Text('Create New Playlist'),
            subtitle: Text(
              tracks.length == 1
                  ? 'Create a local playlist and add this track'
                  : 'Create a local playlist and add ${tracks.length} tracks',
            ),
            onTap: () => createAndAdd(sheet),
          ),
          if (localLibraries.isNotEmpty) ...[
            header('LOCAL LIBRARIES'),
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
            header('CLOUD LIBRARIES'),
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
      itemBuilder: (_) => trackMenuItems(),
    );
  }
}
