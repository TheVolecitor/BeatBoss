import 'dart:typed_data';
import 'package:flutter/services.dart';

Future<bool> loadCustomFontFromPath(String family, String path) async => false;

Future<String?> persistAndLoadCustomFont({
  required String family,
  required String fileName,
  String? sourcePath,
  Uint8List? bytes,
}) async {
  if (bytes == null || bytes.isEmpty) return null;
  try {
    final loader = FontLoader(family);
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
    return '';
  } catch (_) {
    return null;
  }
}

Future<void> deleteCustomFontFile(String path) async {}

