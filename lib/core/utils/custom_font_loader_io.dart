import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Loads a font file from [path] into Flutter's engine under [family].
Future<bool> loadCustomFontFromPath(String family, String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return false;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return false;
    final loader = FontLoader(family);
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
    return true;
  } catch (e) {
    return false;
  }
}

/// Persists [bytes] (or copies [sourcePath]) into app support storage and
/// registers the font under [family]. Returns the persisted file path or null.
Future<String?> persistAndLoadCustomFont({
  required String family,
  required String fileName,
  String? sourcePath,
  Uint8List? bytes,
}) async {
  try {
    Uint8List? fontBytes = bytes;
    if ((fontBytes == null || fontBytes.isEmpty) && sourcePath != null) {
      final src = File(sourcePath);
      if (await src.exists()) {
        fontBytes = await src.readAsBytes();
      }
    }
    if (fontBytes == null || fontBytes.isEmpty) return null;

    final supportDir = await getApplicationSupportDirectory();
    final fontsDir =
        Directory('${supportDir.path}${Platform.pathSeparator}custom_fonts');
    if (!await fontsDir.exists()) {
      await fontsDir.create(recursive: true);
    }

    final safeName =
        fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final targetPath =
        '${fontsDir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$safeName';
    await File(targetPath).writeAsBytes(fontBytes, flush: true);

    final loader = FontLoader(family);
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
    await loader.load();
    return targetPath;
  } catch (e) {
    return null;
  }
}

Future<void> deleteCustomFontFile(String path) async {
  try {
    if (path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

