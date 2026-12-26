import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

class HrirInfo {
  final String path;
  final String name;
  final int channels;
  final int sampleRate;

  const HrirInfo({
    required this.path,
    required this.name,
    required this.channels,
    required this.sampleRate,
  });
}

class HrirService {
  HrirService._();
  static final HrirService instance = HrirService._();

  static const String airtableUrl =
      'https://airtable.com/appayGNkn3nSuXkaz/shruimhjdSakUPg2m/tbloLjoZKWJDnLtTc';
  static const String defaultHrirAsset = 'assets/hrir/bbspatial.wav';
  static const String defaultHrirName = 'bbspatial.wav';
  static const String legacyDefaultHrirAsset = 'assets/hrir/oal_dflt.wav';
  static const String legacyDefaultHrirName = 'oal_dflt.wav';

  /// Extracts the bundled `bbspatial.wav` (and `oal_dflt.wav`) assets into app
  /// support storage if not already present, returning [HrirInfo] for
  /// `bbspatial.wav`.
  Future<HrirInfo?> ensureDefaultHrir() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final hrirDir = Directory(_joinPath(supportDir.path, 'hrir'));
      await hrirDir.create(recursive: true);

      // Ensure secondary bundled HRIR (oal_dflt.wav) is also available in picker.
      final legacyPath = _joinPath(hrirDir.path, legacyDefaultHrirName);
      final legacyFile = File(legacyPath);
      if (!await legacyFile.exists()) {
        try {
          final legacyData = await rootBundle.load(legacyDefaultHrirAsset);
          await legacyFile.writeAsBytes(
            legacyData.buffer.asUint8List(
                legacyData.offsetInBytes, legacyData.lengthInBytes),
            flush: true,
          );
        } catch (_) {}
      }

      final destPath = _joinPath(hrirDir.path, defaultHrirName);
      final destFile = File(destPath);
      if (!await destFile.exists()) {
        final data = await rootBundle.load(defaultHrirAsset);
        await destFile.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      final bytes = await destFile.readAsBytes();
      final parsed = inspectWavBytes(bytes);
      return HrirInfo(
        path: destPath,
        name: defaultHrirName,
        channels: parsed?.channels ?? 14,
        sampleRate: parsed?.sampleRate ?? 48000,
      );
    } catch (e) {
      print('[HRIR] Failed to initialize default HRIR: $e');
      return null;
    }
  }

  /// Lists all valid `.wav` HRIR files in `<ApplicationSupportDirectory>/hrir/`.
  Future<List<HrirInfo>> listInstalledHrirs() async {
    await ensureDefaultHrir();
    final supportDir = await getApplicationSupportDirectory();
    final hrirDir = Directory(_joinPath(supportDir.path, 'hrir'));
    if (!await hrirDir.exists()) return const [];

    final items = <HrirInfo>[];
    await for (final entity in hrirDir.list()) {
      if (entity is! File) continue;
      if (!entity.path.toLowerCase().endsWith('.wav')) continue;
      try {
        final raf = await entity.open();
        final Uint8List header;
        try {
          final len = await raf.length();
          header = await raf.read(len < 4096 ? len : 4096);
        } finally {
          await raf.close();
        }
        final parsed = inspectWavBytes(header);
        if (parsed == null || _channelMapForCount(parsed.channels) == null) {
          continue;
        }
        items.add(HrirInfo(
          path: entity.path,
          name: _baseName(entity.path),
          channels: parsed.channels,
          sampleRate: parsed.sampleRate,
        ));
      } catch (_) {}
    }

    items.sort((a, b) {
      if (a.name == defaultHrirName && b.name != defaultHrirName) return -1;
      if (b.name == defaultHrirName && a.name != defaultHrirName) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  static String _joinPath(String a, String b) {
    final sep = Platform.pathSeparator;
    return a.endsWith(sep) ? '$a$b' : '$a$sep$b';
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  /// Parses RIFF/WAVE header to extract channel count and sample rate.
  static ({int channels, int sampleRate})? inspectWavBytes(Uint8List bytes) {
    if (bytes.length < 44) return null;
    if (bytes[0] != 0x52 ||
        bytes[1] != 0x49 ||
        bytes[2] != 0x46 ||
        bytes[3] != 0x46) {
      return null; // Not RIFF
    }
    if (bytes[8] != 0x57 ||
        bytes[9] != 0x41 ||
        bytes[10] != 0x56 ||
        bytes[11] != 0x45) {
      return null; // Not WAVE
    }

    final bd = ByteData.sublistView(bytes);
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      if (chunkId == 'fmt ' && offset + 24 <= bytes.length) {
        final channels = bd.getUint16(offset + 10, Endian.little);
        final sampleRate = bd.getUint32(offset + 12, Endian.little);
        if (channels > 0 && sampleRate > 0) {
          return (channels: channels, sampleRate: sampleRate);
        }
        return null;
      }
      if (chunkSize == 0) break;
      offset += 8 + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }
    return null;
  }

  /// Validates and copies [sourcePath] into persistent app support storage.
  /// Throws [FormatException] if the WAV is invalid or unsupported.
  Future<HrirInfo> importHrirFile(
    String sourcePath, {
    String? fileName,
  }) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw const FormatException('Selected file does not exist.');
    }

    final raf = await src.open();
    final Uint8List header;
    try {
      final len = await raf.length();
      final toRead = len < 4096 ? len : 4096;
      header = await raf.read(toRead);
    } finally {
      await raf.close();
    }

    final parsed = inspectWavBytes(header);
    if (parsed == null) {
      throw const FormatException('Invalid WAV file header.');
    }

    if (_channelMapForCount(parsed.channels) == null) {
      throw FormatException(
        'Unsupported HRIR channel count (${parsed.channels}ch). '
        'Expected a 14ch (7.0) or 16ch (7.1) HeSuVi/SADIE WAV.',
      );
    }

    final supportDir = await getApplicationSupportDirectory();
    final hrirDir = Directory(_joinPath(supportDir.path, 'hrir'));
    await hrirDir.create(recursive: true);

    final rawName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : _baseName(sourcePath);
    final safeName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final destPath = _joinPath(hrirDir.path, safeName);

    if (sourcePath != destPath) {
      await src.copy(destPath);
    }

    return HrirInfo(
      path: destPath,
      name: rawName,
      channels: parsed.channels,
      sampleRate: parsed.sampleRate,
    );
  }

  Future<void> removeHrirFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static String? _channelMapForCount(int channels) {
    switch (channels) {
      case 7:
        // OpenAL Soft symmetric 7ch HRIR (expanded to 14ch in lavfi pan)
        return 'FL|FR|FC|BL|BR|SL|SR';
      case 14:
        // Standard HeSuVi 14-channel (7 virtual speakers x 2 ears)
        return 'FL|FR|FC|BL|BR|SL|SR';
      case 16:
        // 7.1 (8 channels x 2 ears)
        return 'FL|FR|FC|LFE|BL|BR|SL|SR';
      case 12:
        // 5.1 (6 channels x 2 ears)
        return 'FL|FR|FC|LFE|BL|BR';
      case 10:
        // 5.0 (5 channels x 2 ears)
        return 'FL|FR|FC|BL|BR';
      case 4:
        // Stereo (2 channels x 2 ears)
        return 'FL|FR';
      default:
        return null;
    }
  }

  /// Builds an `mpv` `lavfi` complex filter string using FFmpeg's `headphone`
  /// filter (`hrir=multich`) for [path].
  String? buildLavfiHeadphoneFilter({
    required String path,
    required int channels,
    required int sampleRate,
    double gainDb = 5.0,
  }) {
    if (!File(path).existsSync()) return null;
    final map = _channelMapForCount(channels);
    if (map == null) return null;

    // Escape Windows drive colon for FFmpeg amovie=filename='...' inside lavfi.
    final escaped = path
        .replaceAll('\\', '/')
        .replaceAll(':', r'\:')
        .replaceAll("'", r"\'");

    final sr = sampleRate > 0 ? sampleRate : 48000;
    final String hrirPan;
    if (channels == 7) {
      // OpenAL Soft symmetric 7ch HRIR -> 14ch stereo pairs for FL|FR|FC|BL|BR|SL|SR
      // with subtle +1 dB (1.12x) rear/side boost to avoid midrange boxiness.
      hrirPan =
          ',pan=args=14c|c0=c0|c1=c1|c2=c1|c3=c0|c4=c2|c5=c2|c6=1.12*c5|c7=1.12*c6|c8=1.12*c6|c9=1.12*c5|c10=1.12*c3|c11=1.12*c4|c12=1.12*c4|c13=1.12*c3';
    } else if (channels == 14) {
      // Reorder HeSuVi 14ch (L,SL,BL,C,R,SR,BR) -> FFmpeg headphone FL|FR|FC|BL|BR|SL|SR
      hrirPan =
          ',pan=args=14c|c0=c0|c1=c1|c2=c8|c3=c7|c4=c6|c5=c13|c6=1.12*c4|c7=1.12*c5|c8=1.12*c12|c9=1.12*c11|c10=1.12*c2|c11=1.12*c3|c12=1.12*c10|c13=1.12*c9';
    } else {
      hrirPan = '';
    }
    final gainStr = gainDb.toStringAsFixed(1);
    return 'lavfi=[aresample=osr=$sr,aformat=sample_fmts=fltp[main];'
        "amovie=filename='$escaped',aresample=osr=$sr,aformat=sample_fmts=fltp$hrirPan[hrir];"
        '[main][hrir]headphone=map=$map:hrir=multich:gain=$gainStr]';
  }
}

