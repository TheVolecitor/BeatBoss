import 'package:flutter/foundation.dart';
import '../../features/import/playlist_import_dialog.dart'; // For ImportItem class
import '../models/models.dart';
import 'addon_service.dart';
import 'local_library_service.dart';

class ImportService extends ChangeNotifier {
  bool _isImporting = false;
  bool _isBackgrounded = false;
  bool _shouldStop = false;

  int _totalTracks = 0;
  int _importedCount = 0;
  String _statusMessage = '';

  bool get isImporting => _isImporting;
  bool get isBackgrounded => _isBackgrounded;
  int get totalTracks => _totalTracks;
  int get importedCount => _importedCount;
  String get statusMessage => _statusMessage;

  double get progress => _totalTracks == 0 ? 0 : _importedCount / _totalTracks;

  void setBackground(bool value) {
    _isBackgrounded = value;
    notifyListeners();
  }

  void stopImport() {
    _shouldStop = true;
    _statusMessage = 'Stopping import...';
    notifyListeners();
  }

  void _reset() {
    _isImporting = false;
    _isBackgrounded = false;
    _shouldStop = false;
    _totalTracks = 0;
    _importedCount = 0;
    _statusMessage = '';
    notifyListeners();
  }

  Future<void> startImport({
    required AddonService addonService,
    LocalLibraryService? localLibraryService,
    required String libraryId,
    required List<ImportItem> tracks,
  }) async {
    if (_isImporting) return;

    _reset();
    _isImporting = true;
    _totalTracks = tracks.length;
    _statusMessage = 'Importing ${tracks.length} tracks...';
    notifyListeners();

    try {
      final mapped = <Track>[];
      for (var i = 0; i < tracks.length; i++) {
        if (_shouldStop) break;
        final item = tracks[i];
        final isYt = item.addonId == 'com.beatboss.ytmusic';
        final cleanId = isYt
            ? item.id
            : 'imp_${DateTime.now().millisecondsSinceEpoch}_${i}_${item.title.hashCode}';
        mapped.add(
          Track(
            id: cleanId,
            title: item.title,
            artist: item.subtitle,
            albumTitle: item.album,
            albumCover: item.artworkUrl,
            duration: item.durationSeconds,
            isrc: item.isrc,
            addonId: item.addonId ?? 'imported',
            addonTrackId: isYt ? item.id : null,
          ),
        );
      }

      if (!_shouldStop && mapped.isNotEmpty) {
        if (libraryId.startsWith('local_') && localLibraryService != null) {
          for (final t in mapped) {
            if (_shouldStop) break;
            if (await localLibraryService.addTrackToLibrary(libraryId, t)) {
              _importedCount++;
            }
          }
        } else {
          final ok = await addonService.addTracksToLibrary(libraryId, mapped);
          if (ok) {
            _importedCount = mapped.length;
          }
        }
      }
    } catch (e) {
      print('[ImportService] Instant import error: $e');
    }

    _statusMessage = _shouldStop ? 'Import Stopped' : 'Done!';
    _isImporting = false;
    notifyListeners();

    if (!_shouldStop) {
      await Future.delayed(const Duration(seconds: 3));
      _isBackgrounded = false;
      notifyListeners();
    }
  }
}
