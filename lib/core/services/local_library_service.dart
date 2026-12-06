import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../utils/hive/hive_provider.dart';
import 'package:file_picker/file_picker.dart';

import '../models/models.dart';
import '../utils/csv_playlist_codec.dart';
import '../utils/platform_helper.dart';
import 'addon_service.dart';

class LocalLibraryService extends ChangeNotifier {
  static const String _metaBoxName = 'local_libraries_meta';
  static const String _tracksBoxName = 'local_library_tracks';
  static const String _favoritesBoxName = 'local_favorites';
  static const String _albumsBoxName = 'local_saved_albums';

  late Box _metaBox;
  late Box _tracksBox;
  late Box _favoritesBox;
  late Box _albumsBox;

  bool _initialized = false;
  bool get isInitialized => _initialized;

  Future<void> init() async {
    if (_initialized) return;

    _metaBox = await Hive.openBox(_metaBoxName);
    _tracksBox = await Hive.openBox(_tracksBoxName);
    _favoritesBox = await Hive.openBox(_favoritesBoxName);
    _albumsBox = await Hive.openBox(_albumsBoxName);

    _initialized = true;
    notifyListeners();
  }

  // ========== LIBRARIES ==========

  List<MusicLibrary> getLibraries() {
    if (!_initialized) return [];

    final List<MusicLibrary> libs = [];
    for (var key in _metaBox.keys) {
      final data = _metaBox.get(key);
      if (data != null && data is Map) {
        // Build Track count manually to ensure accuracy
        final tracksData = _tracksBox.get(key);
        int trackCount = 0;
        if (tracksData != null && tracksData is List) {
          trackCount = tracksData.length;
        }

        libs.add(MusicLibrary(
          id: key.toString(),
          name: data['name'] ?? 'Unnamed',
          trackCount: trackCount,
        ));
      }
    }
    return libs..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<MusicLibrary> createLibrary(String name) async {
    final id = 'local_${DateTime.now().millisecondsSinceEpoch}';

    await _metaBox.put(id, {'name': name});
    await _tracksBox.put(id, []); // Initialize empty track list

    notifyListeners();
    return MusicLibrary(id: id, name: name, trackCount: 0);
  }

  Future<bool> updateLibrary(String libraryId, String newName) async {
    if (!_metaBox.containsKey(libraryId)) return false;

    final existing = Map<String, dynamic>.from(
        (_metaBox.get(libraryId) as Map?) ?? const {});
    existing['name'] = newName;
    await _metaBox.put(libraryId, existing);
    notifyListeners();
    return true;
  }

  String? getLibraryArtwork(String libraryId) {
    if (!_initialized) return null;
    final data = _metaBox.get(libraryId);
    if (data is Map) {
      final path = data['coverPath'] as String?;
      if (path != null && path.isNotEmpty) return path;
    }
    return null;
  }

  Future<bool> setLibraryArtwork(String libraryId, String? coverPath) async {
    if (!_initialized || !_metaBox.containsKey(libraryId)) return false;
    final existing = Map<String, dynamic>.from(
        (_metaBox.get(libraryId) as Map?) ?? const {});
    if (coverPath == null || coverPath.isEmpty) {
      existing.remove('coverPath');
    } else {
      existing['coverPath'] = coverPath;
    }
    await _metaBox.put(libraryId, existing);
    notifyListeners();
    return true;
  }

  Future<bool> deleteLibrary(String libraryId) async {
    if (!_metaBox.containsKey(libraryId)) return false;

    await _metaBox.delete(libraryId);
    await _tracksBox.delete(libraryId);

    notifyListeners();
    return true;
  }

  // ========== TRACKS ==========

  List<Track> getLibraryTracks(String libraryId) {
    if (!_initialized) return [];

    final tracksData = _tracksBox.get(libraryId);
    if (tracksData != null && tracksData is List) {
      return tracksData
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return [];
  }

  Future<bool> addTrackToLibrary(String libraryId, Track track) async {
    if (!_initialized || !_tracksBox.containsKey(libraryId)) return false;

    final List<dynamic> currentTracks = _tracksBox.get(libraryId) ?? [];

    // Avoid duplicates by ID
    if (currentTracks.any((t) => t['id'] == track.id)) {
      return true; // Already exists
    }

    currentTracks.add(track.toJson());
    await _tracksBox.put(libraryId, currentTracks);

    notifyListeners();
    return true;
  }

  // ========== FAVOURITES ==========

  List<Track> getFavourites() {
    if (!_initialized) return [];
    final List<dynamic> favs = _favoritesBox.values.toList();
    return favs
        .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  bool isFavourite(String trackId) {
    if (!_initialized) return false;
    return _favoritesBox.containsKey(trackId);
  }

  Future<void> toggleFavourite(Track track,
      {AddonService? addonService}) async {
    if (!_initialized) return;
    bool isAdding = true;
    if (_favoritesBox.containsKey(track.id)) {
      await _favoritesBox.delete(track.id);
      isAdding = false;
    } else {
      await _favoritesBox.put(track.id, track.toJson());
    }
    notifyListeners();

    if (addonService != null &&
        (addonService.supportsSync || addonService.supportsLibrary)) {
      // Background sync to cloud via helper
      addonService.syncFavouritesCloud(track, isAdding);
    }
  }

  Future<bool> removeTrackFromLibrary(String libraryId, String trackId) async {
    if (!_initialized || !_tracksBox.containsKey(libraryId)) return false;

    final List<dynamic> currentTracks = _tracksBox.get(libraryId) ?? [];

    final initialLength = currentTracks.length;
    currentTracks.removeWhere((t) => t['id'] == trackId);

    if (currentTracks.length != initialLength) {
      await _tracksBox.put(libraryId, currentTracks);
      notifyListeners();
      return true;
    }

    return false;
  }

  // ========== EXPORT / IMPORT ==========

  Future<String?> exportLibraries() async {
    if (!_initialized) return null;

    final Map<String, dynamic> exportData = {
      'version': 1,
      'libraries': [],
    };

    final libs = getLibraries();
    for (var lib in libs) {
      final tracks = getLibraryTracks(lib.id);
      exportData['libraries'].add({
        'id': lib.id,
        'name': lib.name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      });
    }

    final jsonString = jsonEncode(exportData);

    try {
      String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Please select an output file:',
        fileName: 'beatboss_libraries.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (outputFile == null) return null; // Cancelled

      await PlatformHelper.writeFile(outputFile, jsonString);
      return outputFile;
    } catch (e) {
      print('Export error: $e');
      return null;
    }
  }

  Future<String?> exportPlaylistCsv(
    String playlistName,
    List<Track> tracks,
  ) async {
    try {
      final csv = CsvPlaylistCodec.encodeTracks(tracks);
      final safeName = playlistName
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final fileName = '${safeName.isEmpty ? 'playlist' : safeName}.csv';
      final outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Export playlist as CSV:',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );
      if (outputFile == null) return null;
      await PlatformHelper.writeFile(outputFile, csv);
      return outputFile;
    } catch (e) {
      print('CSV export error: $e');
      return null;
    }
  }

  Future<String?> exportLibrariesCsv() async {
    if (!_initialized) return null;
    try {
      final buf = StringBuffer();
      buf.writeln('Playlist,Title,Artist,Album,Duration,ISRC');
      for (final lib in getLibraries()) {
        final tracks = getLibraryTracks(lib.id);
        final encoded =
            CsvPlaylistCodec.encodeTracks(tracks, playlistName: lib.name);
        final lines = const LineSplitter().convert(encoded);
        for (var i = 1; i < lines.length; i++) {
          buf.writeln(lines[i]);
        }
      }
      final outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Export all playlists as CSV:',
        fileName: 'beatboss_playlists.csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );
      if (outputFile == null) return null;
      await PlatformHelper.writeFile(outputFile, buf.toString());
      return outputFile;
    } catch (e) {
      print('CSV export error: $e');
      return null;
    }
  }

  Future<int> importLibraries() async {
    if (!_initialized) return 0;

    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select library export file:',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result != null && result.files.single.path != null) {
        final jsonString = await PlatformHelper.readFile(result.files.single.path!);
        if (jsonString == null) return 0;
        final exportData = jsonDecode(jsonString);

        if (exportData['version'] == 1 && exportData['libraries'] is List) {
          int importedCount = 0;
          final List<dynamic> libraries = exportData['libraries'];

          for (var libData in libraries) {
            String libId = libData['id'] ??
                'local_${DateTime.now().millisecondsSinceEpoch}_$importedCount';
            String libName = libData['name'] ?? 'Imported Library';
            List<dynamic> tracksData = libData['tracks'] ?? [];

            // Prevent overwriting existing by appending if name exists?
            // Actually, keep original ID to allow syncing
            await _metaBox.put(libId, {'name': libName});

            // Merge tracks
            List<dynamic> existingTracks = _tracksBox.get(libId) ?? [];
            for (var trackMap in tracksData) {
              if (trackMap is Map<String, dynamic>) {
                // simple duplicate check
                if (!existingTracks.any((t) => t['id'] == trackMap['id'])) {
                  existingTracks.add(trackMap);
                }
              }
            }
            await _tracksBox.put(libId, existingTracks);
            importedCount++;
          }

          notifyListeners();
          return importedCount;
        }
      }
    } catch (e) {
      print('Import error: $e');
    }
    return 0; // Error or cancelled
  }

  // ========== SAVED ALBUMS ==========

  bool isAlbumSaved(String albumId) {
    if (!_initialized) return false;
    return _albumsBox.containsKey(albumId);
  }

  List<Map<String, dynamic>> getSavedAlbums() {
    if (!_initialized) return [];
    final list = <Map<String, dynamic>>[];
    for (final key in _albumsBox.keys) {
      final raw = _albumsBox.get(key);
      if (raw is Map) {
        list.add(Map<String, dynamic>.from(raw));
      }
    }
    list.sort((a, b) =>
        ((b['savedAt'] as int?) ?? 0).compareTo((a['savedAt'] as int?) ?? 0));
    return list;
  }

  Future<void> saveAlbum({
    required String id,
    required String addonId,
    required String title,
    String? artist,
    String? artworkUrl,
    required List<Track> tracks,
  }) async {
    if (!_initialized) return;
    await _albumsBox.put(id, {
      'id': id,
      'addonId': addonId,
      'title': title,
      'artist': artist,
      'artworkUrl': artworkUrl,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
      'tracks': tracks.map((t) => t.toJson()).toList(),
    });
    notifyListeners();
  }

  Future<void> removeSavedAlbum(String albumId) async {
    if (!_initialized) return;
    await _albumsBox.delete(albumId);
    notifyListeners();
  }
}
