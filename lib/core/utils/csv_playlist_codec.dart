import '../models/models.dart';

/// RFC-4180 CSV parser and serializer for playlist import/export.
class CsvPlaylistCodec {
  /// Parses a CSV string into `(title, artist, album)` entries.
  /// Supports BeatBoss, Exportify, TuneMyMusic, Soundiiz, and generic
  /// `Title,Artist[,Album]` CSVs.
  static List<({String title, String artist, String album})> parse(
      String content) {
    final rows = _parseRows(content);
    if (rows.isEmpty) return const [];

    int titleIdx = -1;
    int artistIdx = -1;
    int albumIdx = -1;
    int startRow = 0;

    final header =
        rows.first.map((c) => c.trim().toLowerCase()).toList(growable: false);
    for (var i = 0; i < header.length; i++) {
      final h = header[i];
      if (titleIdx == -1 &&
          (h == 'title' ||
              h == 'track' ||
              h == 'track name' ||
              h == 'song' ||
              h == 'name')) {
        titleIdx = i;
      } else if (artistIdx == -1 &&
          (h == 'artist' ||
              h == 'artist name' ||
              h == 'artists' ||
              h == 'artist(s)' ||
              h == 'artist name(s)')) {
        artistIdx = i;
      } else if (albumIdx == -1 && (h == 'album' || h == 'album name')) {
        albumIdx = i;
      }
    }

    if (titleIdx != -1 || artistIdx != -1) {
      startRow = 1;
      if (titleIdx == -1) titleIdx = 0;
      if (artistIdx == -1) artistIdx = titleIdx == 0 ? 1 : 0;
    } else {
      titleIdx = 0;
      artistIdx = 1;
      albumIdx = 2;
    }

    final out = <({String title, String artist, String album})>[];
    for (var r = startRow; r < rows.length; r++) {
      final row = rows[r];
      if (row.isEmpty) continue;
      final title = titleIdx < row.length ? row[titleIdx].trim() : '';
      final artist = artistIdx < row.length ? row[artistIdx].trim() : '';
      final album =
          (albumIdx >= 0 && albumIdx < row.length) ? row[albumIdx].trim() : '';
      if (title.isEmpty && artist.isEmpty) continue;
      out.add((title: title, artist: artist, album: album));
    }
    return out;
  }

  /// Encodes [tracks] into a CSV string with `Title,Artist,Album,Duration,ISRC`
  /// (or with leading `Playlist` column when [playlistName] is provided).
  static String encodeTracks(List<Track> tracks, {String? playlistName}) {
    final buf = StringBuffer();
    if (playlistName != null) {
      buf.writeln('Playlist,Title,Artist,Album,Duration,ISRC');
    } else {
      buf.writeln('Title,Artist,Album,Duration,ISRC');
    }
    for (final t in tracks) {
      final fields = <String>[
        if (playlistName != null) playlistName,
        t.title,
        t.artist,
        t.albumTitle ?? '',
        t.duration?.toString() ?? '',
        t.isrc ?? '',
      ];
      buf.writeln(fields.map(_escape).join(','));
    }
    return buf.toString();
  }

  static String _escape(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static List<List<String>> _parseRows(String input) {
    final text = input.startsWith('\uFEFF') ? input.substring(1) : input;
    final rows = <List<String>>[];
    var row = <String>[];
    var cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(cell.toString());
          cell = StringBuffer();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
            i++;
          }
          row.add(cell.toString());
          if (row.any((c) => c.trim().isNotEmpty)) {
            rows.add(row);
          }
          row = <String>[];
          cell = StringBuffer();
        } else {
          cell.write(ch);
        }
      }
    }
    row.add(cell.toString());
    if (row.any((c) => c.trim().isNotEmpty)) {
      rows.add(row);
    }
    return rows;
  }
}

