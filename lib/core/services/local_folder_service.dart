import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';

import '../models/models.dart';
import '../utils/hive/hive_provider.dart';
import '../utils/platform_helper.dart';
import 'local_folder_scanner_stub.dart'
    if (dart.library.io) 'local_folder_scanner_io.dart';

class LocalFolderEntry {
  final String id;
  final String name;
  final String path;
  final int trackCount;

  const LocalFolderEntry({
    required this.id,
    required this.name,
    required this.path,
    required this.trackCount,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'trackCount': trackCount,
      };

  factory LocalFolderEntry.fromJson(Map<String, dynamic> json) {
    return LocalFolderEntry(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Local Folder',
      path: json['path']?.toString() ?? '',
      trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Manages user-attached local music folders, scanning audio metadata,
/// local cover art, and embedded/sidecar lyrics.
class LocalFolderService extends ChangeNotifier {
  LocalFolderService._();
  static final LocalFolderService instance = LocalFolderService._();

  static const String _boxName = 'beatboss_local_folders';
  Box? _box;
  bool _initialized = false;
  bool _isScanning = false;

  final List<LocalFolderEntry> _folders = [];
  final Map<String, List<Track>> _tracksByFolder = {};
  final Map<String, String> _pathByTrackId = {};

  bool get isSupported => !kIsWeb;
  bool get isScanning => _isScanning;
  List<LocalFolderEntry> get folders => List.unmodifiable(_folders);
  int get totalTrackCount =>
      _tracksByFolder.values.fold(0, (sum, list) => sum + list.length);

  String? getLocalPath(String trackId) => _pathByTrackId[trackId];

  Future<void> init() async {
    if (_initialized || kIsWeb) return;
    try {
      _box = await Hive.openBox(_boxName);
      _loadFromHive();
      _initialized = true;
      notifyListeners();
    } catch (_) {}
  }

  void _loadFromHive() {
    _folders.clear();
    _tracksByFolder.clear();
    _pathByTrackId.clear();

    final rawFolders = _box?.get('folders');
    if (rawFolders is List) {
      for (final item in rawFolders) {
        if (item is Map) {
          final entry =
              LocalFolderEntry.fromJson(Map<String, dynamic>.from(item));
          if (entry.id.isNotEmpty && entry.path.isNotEmpty) {
            _folders.add(entry);
            final rawTracks = _box?.get('tracks_${entry.id}');
            final tracks = <Track>[];
            if (rawTracks is List) {
              for (final t in rawTracks) {
                if (t is String) {
                  try {
                    final track =
                        Track.fromJson(jsonDecode(t) as Map<String, dynamic>);
                    tracks.add(track);
                    if (track.streamURL != null) {
                      _pathByTrackId[track.id] = track.streamURL!;
                    }
                  } catch (_) {}
                } else if (t is Map) {
                  try {
                    final track =
                        Track.fromJson(Map<String, dynamic>.from(t));
                    tracks.add(track);
                    if (track.streamURL != null) {
                      _pathByTrackId[track.id] = track.streamURL!;
                    }
                  } catch (_) {}
                }
              }
            }
            _tracksByFolder[entry.id] = tracks;
          }
        }
      }
    }
  }

  Future<void> _saveFolders() async {
    await _box?.put('folders', _folders.map((f) => f.toJson()).toList());
  }

  List<Track> getTracksForFolder(String folderId) =>
      List.unmodifiable(_tracksByFolder[folderId] ?? const []);

  List<Track> getAllLocalTracks() =>
      _tracksByFolder.values.expand((e) => e).toList(growable: false);

  /// Opens a directory picker and attaches + scans the chosen folder.
  Future<LocalFolderEntry?> attachFolder() async {
    if (kIsWeb) return null;
    await init();
    final dirPath = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Music Folder',
    );
    if (dirPath == null || dirPath.trim().isEmpty) return null;

    // Avoid duplicate attachment of the exact same folder path
    final existingIdx = _folders.indexWhere(
        (f) => f.path.toLowerCase() == dirPath.toLowerCase());
    if (existingIdx != -1) {
      await rescanFolder(_folders[existingIdx].id);
      return _folders[existingIdx];
    }

    final name =
        dirPath.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty).last;
    final id = 'folder_${DateTime.now().millisecondsSinceEpoch}';
    final placeholder = LocalFolderEntry(
      id: id,
      name: name,
      path: dirPath,
      trackCount: 0,
    );
    _folders.add(placeholder);
    await _saveFolders();
    notifyListeners();

    await rescanFolder(id);
    return _folders.firstWhere((f) => f.id == id, orElse: () => placeholder);
  }

  Future<void> rescanFolder(String folderId) async {
    if (kIsWeb) return;
    await init();
    final idx = _folders.indexWhere((f) => f.id == folderId);
    if (idx == -1) return;

    _isScanning = true;
    notifyListeners();
    try {
      final entry = _folders[idx];
      final tracks = await scanLocalFolderImpl(entry.path);
      _tracksByFolder[folderId] = tracks;
      for (final t in tracks) {
        if (t.streamURL != null) {
          _pathByTrackId[t.id] = t.streamURL!;
        }
      }
      _folders[idx] = LocalFolderEntry(
        id: entry.id,
        name: entry.name,
        path: entry.path,
        trackCount: tracks.length,
      );
      await _box?.put(
        'tracks_$folderId',
        tracks.map((t) => jsonEncode(t.toJson())).toList(),
      );
      await _saveFolders();
    } finally {
      _isScanning = false;
      notifyListeners();
    }
  }

  Future<void> removeFolder(String folderId) async {
    await init();
    final removedTracks = _tracksByFolder.remove(folderId) ?? const [];
    for (final t in removedTracks) {
      _pathByTrackId.remove(t.id);
    }
    _folders.removeWhere((f) => f.id == folderId);
    await _box?.delete('tracks_$folderId');
    await _saveFolders();
    notifyListeners();
  }

  Future<String?> readEmbeddedLyrics(String filePath) async {
    if (kIsWeb || !PlatformHelper.fileExists(filePath)) return null;
    return readEmbeddedLyricsImpl(filePath);
  }
}

