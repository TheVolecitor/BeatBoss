import 'dart:convert';
import 'dart:io';

import 'package:audiotags/audiotags.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

const Set<String> _audioExtensions = {
  '.mp3',
  '.flac',
  '.m4a',
  '.aac',
  '.ogg',
  '.opus',
  '.wav',
  '.wma',
  '.alac',
  '.aiff',
};

const Set<String> _losslessExtensions = {
  '.flac',
  '.wav',
  '.alac',
  '.aiff',
};

const List<String> _folderCoverNames = [
  'cover.jpg',
  'cover.jpeg',
  'cover.png',
  'folder.jpg',
  'folder.jpeg',
  'folder.png',
  'album.jpg',
  'front.jpg',
];

String _pathHash(String path) =>
    sha1.convert(utf8.encode(path)).toString().substring(0, 16);

String _basenameWithoutExtension(String path) {
  final name = path.split(RegExp(r'[/\\]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String _parentDirName(String path) {
  final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty).toList();
  if (parts.length >= 2) return parts[parts.length - 2];
  return 'Local Music';
}

Future<String?> _findFolderCover(Directory dir, Map<String, String?> cache) async {
  final dirPath = dir.path;
  if (cache.containsKey(dirPath)) return cache[dirPath];
  try {
    final entries = dir.listSync(followLinks: false);
    for (final name in _folderCoverNames) {
      for (final entity in entries) {
        if (entity is File) {
          final base = entity.path.split(RegExp(r'[/\\]')).last.toLowerCase();
          if (base == name) {
            cache[dirPath] = entity.path;
            return entity.path;
          }
        }
      }
    }
  } catch (_) {}
  cache[dirPath] = null;
  return null;
}

Future<List<Track>> scanLocalFolderImpl(String folderPath) async {
  final root = Directory(folderPath);
  if (!await root.exists()) return const [];

  final supportDir = await getApplicationSupportDirectory();
  final coversDir =
      Directory('${supportDir.path}${Platform.pathSeparator}local_covers');
  if (!await coversDir.exists()) {
    await coversDir.create(recursive: true);
  }

  final tracks = <Track>[];
  final folderCoverCache = <String, String?>{};

  final entities = root.listSync(recursive: true, followLinks: false);
  for (final entity in entities) {
    if (entity is! File) continue;
    final path = entity.path;
    final dot = path.lastIndexOf('.');
    if (dot < 0) continue;
    final ext = path.substring(dot).toLowerCase();
    if (!_audioExtensions.contains(ext)) continue;

    Tag? tag;
    try {
      tag = await AudioTags.read(path);
    } catch (_) {}

    final hash = _pathHash(path);
    String? coverPath;
    if (tag != null && tag.pictures.isNotEmpty) {
      final pic = tag.pictures.first;
      if (pic.bytes.isNotEmpty) {
        final picExt =
            (pic.mimeType?.toString().toLowerCase().contains('png') ?? false)
                ? 'png'
                : 'jpg';
        final outFile = File(
            '${coversDir.path}${Platform.pathSeparator}cover_$hash.$picExt');
        if (!await outFile.exists()) {
          try {
            await outFile.writeAsBytes(pic.bytes, flush: false);
          } catch (_) {}
        }
        if (await outFile.exists()) {
          coverPath = outFile.path;
        }
      }
    }
    coverPath ??= await _findFolderCover(entity.parent, folderCoverCache);

    final title = (tag?.title?.trim().isNotEmpty ?? false)
        ? tag!.title!.trim()
        : _basenameWithoutExtension(path);
    final artist = (tag?.trackArtist?.trim().isNotEmpty ?? false)
        ? tag!.trackArtist!.trim()
        : ((tag?.albumArtist?.trim().isNotEmpty ?? false)
            ? tag!.albumArtist!.trim()
            : 'Unknown Artist');
    final album = (tag?.album?.trim().isNotEmpty ?? false)
        ? tag!.album!.trim()
        : _parentDirName(path);

    final isLossless = _losslessExtensions.contains(ext);

    tracks.add(Track(
      id: 'local_$hash',
      title: title,
      artist: artist,
      albumTitle: album,
      albumCover: coverPath,
      duration: tag?.duration,
      audioQuality: isLossless
          ? AudioQuality(
              maximumBitDepth: 24,
              maximumSamplingRate: 48,
              isHiRes: false,
            )
          : null,
      addonId: 'local_file',
      addonTrackId: path,
      streamURL: path,
    ));
  }

  tracks.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return tracks;
}

Future<String?> readEmbeddedLyricsImpl(String filePath) async {
  try {
    final dot = filePath.lastIndexOf('.');
    if (dot > 0) {
      final lrcFile = File('${filePath.substring(0, dot)}.lrc');
      if (await lrcFile.exists()) {
        final txt = await lrcFile.readAsString();
        if (txt.trim().isNotEmpty) return txt;
      }
    }
    final tag = await AudioTags.read(filePath);
    final lyr = tag?.lyrics?.trim();
    if (lyr != null && lyr.isNotEmpty) return lyr;
  } catch (_) {}
  return null;
}

