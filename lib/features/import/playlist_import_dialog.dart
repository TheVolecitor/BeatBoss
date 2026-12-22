import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/youtube_service.dart';
import '../../core/services/spotify_service.dart';
import '../../core/services/settings_service.dart';
import '../../core/services/import_service.dart';
import '../../core/services/addon_service.dart';
import '../../core/models/models.dart';
import '../../core/services/local_library_service.dart';
import '../../core/utils/csv_playlist_codec.dart';
import '../../core/utils/platform_helper.dart';

class ImportItem {
  final String id;
  final String title;
  final String subtitle;
  final String? album;
  final String? artworkUrl;
  final int? durationSeconds;
  final String? isrc;
  final String? addonId;

  ImportItem({
    required this.id,
    required this.title,
    required this.subtitle,
    this.album,
    this.artworkUrl,
    this.durationSeconds,
    this.isrc,
    this.addonId,
  });
}

/// Playlist Import Dialog - import playlist tracks to library
class PlaylistImportDialog extends StatefulWidget {
  const PlaylistImportDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => const PlaylistImportDialog(),
    );
  }

  @override
  State<PlaylistImportDialog> createState() => _PlaylistImportDialogState();
}

class _PlaylistImportDialogState extends State<PlaylistImportDialog> {
  final TextEditingController _urlController = TextEditingController();

  // State mgmt
  int _step = 0; // 0: URL input, 1: Select Tracks, 2: Select Library, 3: Importing
  List<ImportItem> _playlistItems = [];
  Map<String, bool> _selectedItems = {};
  bool _isLoading = false;
  String? _error;

  Future<void> _fetchPlaylist() async {
    final url = _urlController.text;
    if (url.isEmpty) return;

    final ytService = context.read<YouTubeService>();
    final spotifyService = context.read<SpotifyService>();

    setState(() {
      _isLoading = true;
      _error = null;
    });

    List<ImportItem> items = [];
    try {
      if (ytService.isValidPlaylistUrl(url)) {
        final ytItems = await ytService.getPlaylistTracks(url);
        items = ytItems
            .map((e) => ImportItem(
                  id: e.videoId,
                  title: e.title,
                  subtitle: e.channel,
                  artworkUrl: 'https://i.ytimg.com/vi/${e.videoId}/hqdefault.jpg',
                  addonId: 'com.beatboss.ytmusic',
                ))
            .toList();
      } else if (spotifyService.isValidPlaylistUrl(url)) {
        final spItems = await spotifyService.getPlaylistTracks(url);
        items = spItems
            .asMap()
            .entries
            .map((e) => ImportItem(
                  id: '${e.key}_${e.value.title}',
                  title: e.value.title,
                  subtitle: e.value.artist,
                  album: e.value.album,
                  artworkUrl: e.value.artworkUrl,
                  durationSeconds: e.value.durationSeconds,
                  isrc: e.value.isrc,
                ))
            .toList();
      } else {
        throw Exception(
            'Invalid URL. Enter a YouTube, Spotify, Tidal, Apple Music, or Qobuz playlist URL.');
      }

      if (items.isEmpty) {
        throw Exception('No tracks found or playlist is private/empty.');
      }

      setState(() {
        _playlistItems = items;
        _selectedItems = {for (var item in items) item.id: true};
        _isLoading = false;
        _step = 1; // Move to selection step
      });
    } catch (e) {
      setState(() {
        _error = e.toString().replaceAll('Exception:', '').trim();
        _isLoading = false;
      });
    }
  }

  Future<void> _pickCsvFile() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select playlist CSV file',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        withData: kIsWeb,
      );
      if (result == null || result.files.isEmpty) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      final file = result.files.single;
      String? content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null) {
        content = await PlatformHelper.readFile(file.path!);
      }
      if (content == null || content.trim().isEmpty) {
        throw Exception('Could not read CSV file.');
      }
      final parsed = CsvPlaylistCodec.parse(content);
      if (parsed.isEmpty) {
        throw Exception('No tracks found in CSV file.');
      }
      final items = parsed
          .asMap()
          .entries
          .map((e) => ImportItem(
                id: 'csv_${e.key}_${e.value.title}',
                title: e.value.title,
                subtitle: e.value.artist,
              ))
          .toList();
      if (!mounted) return;
      setState(() {
        _playlistItems = items;
        _selectedItems = {for (var item in items) item.id: true};
        _isLoading = false;
        _step = 1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception:', '').trim();
        _isLoading = false;
      });
    }
  }

  void _goToLibrarySelection() {
    final selectedCount = _selectedItems.values.where((e) => e).length;
    if (selectedCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).noTracksSelected)));
      return;
    }
    setState(() => _step = 2);
  }

  void _startImport(String libraryId) {
    final selectedTracks =
        _playlistItems.where((i) => _selectedItems[i.id] == true).toList();

    setState(() {
      _step = 3;
    });

    final addonService = context.read<AddonService>();
    final importService = context.read<ImportService>();
    final localLibraryService = context.read<LocalLibraryService>();

    importService.startImport(
      addonService: addonService,
      localLibraryService: localLibraryService,
      libraryId: libraryId,
      tracks: selectedTracks,
    ).then((_) {
      // Auto-close if finished and not backgrounded
      if (mounted && importService.statusMessage == 'Done!' && !importService.isBackgrounded) {
        Future.delayed(const Duration(seconds: 1), () {
          if (mounted) {
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(
                      'Import complete: ${importService.importedCount} / ${importService.totalTracks} tracks added')),
            );
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final isDark = settings.isDarkMode;
    final s = AppStrings.of(context);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.playlist_play, color: AppTheme.primaryGreen),
          const SizedBox(width: 10),
          Text(s.playlistImportTitle),
        ],
      ),
      content: SizedBox(
        width: 600,
        height: 400,
        child: _buildContent(isDark, s),
      ),
      actions: _buildActions(s),
    );
  }

  Widget _buildContent(bool isDark, AppStrings s) {
    if (_isLoading) {
      return Center(
          child: CircularProgressIndicator(color: AppTheme.primaryGreen));
    }

    switch (_step) {
      case 0: // URL Input or CSV
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.playlistImportIntro),
            const SizedBox(height: 16),
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                hintText: s.playlistUrlHint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _fetchPlaylist(),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    s.orLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.white54 : Colors.black54,
                    ),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton.icon(
                onPressed: _pickCsvFile,
                style: TextButton.styleFrom(
                  foregroundColor: isDark ? Colors.white60 : Colors.black54,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.table_chart_outlined, size: 16),
                label: Text(
                  s.importFromCsvFile,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
          ],
        );

      case 1: // Track Selection
        return Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.foundNTracks(_playlistItems.length)),
                TextButton(
                  onPressed: () {
                    setState(() {
                      final allSelected = _selectedItems.values.every((e) => e);
                      _selectedItems.updateAll((key, val) => !allSelected);
                    });
                  },
                  child: Text(s.toggleAll),
                )
              ],
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _playlistItems.length,
                itemBuilder: (context, index) {
                  final item = _playlistItems[index];
                  return CheckboxListTile(
                    value: _selectedItems[item.id] ?? false,
                    onChanged: (val) =>
                        setState(() => _selectedItems[item.id] = val ?? false),
                    title: Text(item.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(item.subtitle,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    activeColor: AppTheme.primaryGreen,
                  );
                },
              ),
            ),
          ],
        );

      case 2: // Library Selection
        return FutureBuilder<List<MusicLibrary>>(
          future: context.read<AddonService>().getLibraries(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            
            final cloudLibs = snapshot.data ?? [];
            final localLibs = context.read<LocalLibraryService>().getLibraries();
            final hasAny = cloudLibs.isNotEmpty || localLibs.isNotEmpty;

            return Column(
              children: [
                Text(
                  hasAny
                      ? s.selectLibraryToImport
                      : s.noLibrariesCreateBelow,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(
                    children: [
                      if (localLibs.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16.0, vertical: 8.0),
                          child: Text(s.localLibrariesHeader,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey)),
                        ),
                        ...localLibs.map((lib) => ListTile(
                              leading: Icon(Icons.folder, color: AppTheme.primaryGreen),
                              title: Text(lib.name),
                              onTap: () => _startImport(lib.id),
                              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                            )),
                      ],
                      if (cloudLibs.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16.0, vertical: 8.0),
                          child: Text(s.cloudLibrariesHeader,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey)),
                        ),
                        ...cloudLibs.map((lib) => ListTile(
                              leading: Icon(Icons.cloud, color: AppTheme.primaryGreen),
                              title: Text(lib.name),
                              onTap: () => _startImport(lib.id),
                              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                            )),
                      ],
                      if (hasAny) const Divider(),
                      ListTile(
                        leading: Icon(Icons.add_circle_outline, color: AppTheme.primaryGreen),
                        title: Text(s.createNewLocalLibrary),
                        onTap: () async {
                          final localLibService =
                              context.read<LocalLibraryService>();
                          final nameController = TextEditingController();
                          final name = await showDialog<String>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: Text(s.newLibraryName),
                              content: TextField(controller: nameController, autofocus: true),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(s.cancel)),
                                TextButton(onPressed: () => Navigator.pop(dialogContext, nameController.text), child: Text(s.createLabel)),
                              ],
                            ),
                          );
                          final cleanName = name?.trim() ?? '';
                          if (cleanName.isNotEmpty && mounted) {
                             final newLib = await localLibService.createLibrary(cleanName);
                             if (mounted) _startImport(newLib.id);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );

      case 3: // Importing Progress
        return Consumer<ImportService>(
          builder: (context, importService, _) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(s.importingTracksTitle,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),
                LinearProgressIndicator(
                  value: importService.progress,
                  backgroundColor: Colors.grey[800],
                  color: AppTheme.primaryGreen,
                  minHeight: 10,
                ),
                const SizedBox(height: 10),
                Text(s.matchedOfTotal(
                    importService.importedCount, importService.totalTracks)),
                const SizedBox(height: 20),
                if (importService.statusMessage == 'Done!') ...[
                  Icon(Icons.check_circle, color: AppTheme.primaryGreen, size: 48),
                  const SizedBox(height: 10),
                  Text(s.importComplete,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ] else
                  Text(importService.statusMessage,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
              ],
            );
          },
        );

      default:
        return const SizedBox.shrink();
    }
  }

  List<Widget> _buildActions(AppStrings s) {
    if (_step == 3) {
      final importService = context.watch<ImportService>();
      return [
        TextButton(
          onPressed: () {
            importService.stopImport();
          },
          child: Text(s.stopLabel, style: const TextStyle(color: Colors.red)),
        ),
        ElevatedButton(
          onPressed: () {
            importService.setBackground(true);
            Navigator.pop(context); // Hide dialog
          },
          child: Text(s.runInBackground),
        ),
      ];
    }

    return [
      if (_step > 0)
        TextButton(
          onPressed: () => setState(() => _step--),
          child: Text(s.backLabel),
        )
      else
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
      if (_step == 0)
        ElevatedButton(
          onPressed: _fetchPlaylist,
          child: Text(s.nextLabel),
        ),
      if (_step == 1)
        ElevatedButton(
          onPressed: _goToLibrarySelection,
          child: Text(s.nextLabel),
        ),
    ];
  }
}
