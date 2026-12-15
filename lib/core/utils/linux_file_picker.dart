import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart' as fs;

/// Linux [FilePicker] implementation backed by `file_selector`
/// (`GtkFileChooserNative` / XDG Desktop Portal), with an AppImage-safe
/// `zenity` / `kdialog` / `qarma` fallback if the portal is unavailable.
class LinuxFileSelectorPicker extends FilePicker {
  static Map<String, String> _cleanLinuxEnv() {
    final env = Map<String, String>.from(Platform.environment);
    final origLd = env['APPIMAGE_ORIG_LD_LIBRARY_PATH'];
    if (origLd != null) {
      if (origLd.isEmpty) {
        env.remove('LD_LIBRARY_PATH');
      } else {
        env['LD_LIBRARY_PATH'] = origLd;
      }
    }
    return env;
  }

  static List<fs.XTypeGroup> _typeGroups(
    FileType type,
    List<String>? allowedExtensions,
  ) {
    if (type == FileType.custom &&
        allowedExtensions != null &&
        allowedExtensions.isNotEmpty) {
      return [
        fs.XTypeGroup(
          label: 'Allowed Files',
          extensions: allowedExtensions,
        ),
      ];
    }
    switch (type) {
      case FileType.image:
        return const [
          fs.XTypeGroup(
            label: 'Images',
            extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
          ),
        ];
      case FileType.audio:
        return const [
          fs.XTypeGroup(
            label: 'Audio',
            extensions: ['mp3', 'flac', 'wav', 'm4a', 'aac', 'ogg', 'opus'],
          ),
        ];
      case FileType.video:
        return const [
          fs.XTypeGroup(
            label: 'Video',
            extensions: ['mp4', 'mkv', 'webm', 'mov', 'avi'],
          ),
        ];
      default:
        return const [];
    }
  }

  static Future<PlatformFile> _toPlatformFile(
    String path, {
    required bool withData,
    required bool withReadStream,
  }) async {
    final file = File(path);
    final name = path.split('/').last;
    final size = await file.exists() ? await file.length() : 0;
    Uint8List? bytes;
    if (withData && await file.exists()) {
      bytes = await file.readAsBytes();
    }
    return PlatformFile(
      path: path,
      name: name,
      size: size,
      bytes: bytes,
      readStream: withReadStream && await file.exists()
          ? file.openRead()
          : null,
    );
  }

  static Future<String?> _runCliDialog(List<List<String>> candidates) async {
    final env = _cleanLinuxEnv();
    for (final cmd in candidates) {
      try {
        final proc = await Process.run(
          cmd.first,
          cmd.sublist(1),
          environment: env,
        );
        if (proc.exitCode == 0) {
          final out = proc.stdout.toString().trim();
          return out.isEmpty ? null : out;
        }
        if (proc.exitCode == 1) return null; // User cancelled
      } catch (_) {}
    }
    return null;
  }

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final groups = _typeGroups(type, allowedExtensions);
    try {
      final paths = <String>[];
      if (allowMultiple) {
        final files = await fs.openFiles(
          acceptedTypeGroups: groups,
          initialDirectory: initialDirectory,
          confirmButtonText: dialogTitle,
        );
        for (final f in files) {
          if (f.path.isNotEmpty) paths.add(f.path);
        }
      } else {
        final file = await fs.openFile(
          acceptedTypeGroups: groups,
          initialDirectory: initialDirectory,
          confirmButtonText: dialogTitle,
        );
        if (file != null && file.path.isNotEmpty) {
          paths.add(file.path);
        }
      }
      if (paths.isEmpty) return null;
      final platformFiles = <PlatformFile>[
        for (final p in paths)
          await _toPlatformFile(
            p,
            withData: withData,
            withReadStream: withReadStream,
          ),
      ];
      return FilePickerResult(platformFiles);
    } catch (_) {
      final title = dialogTitle ?? 'Select File';
      final raw = await _runCliDialog([
        [
          'zenity',
          '--file-selection',
          '--title=$title',
          if (allowMultiple) '--multiple',
          if (allowMultiple) '--separator=|',
        ],
        [
          'qarma',
          '--file-selection',
          '--title=$title',
          if (allowMultiple) '--multiple',
        ],
        ['kdialog', '--getopenfilename', initialDirectory ?? '.'],
      ]);
      if (raw == null || raw.isEmpty) return null;
      final paths = allowMultiple
          ? raw.split('|').where((p) => p.isNotEmpty).toList()
          : [raw];
      final platformFiles = <PlatformFile>[
        for (final p in paths)
          await _toPlatformFile(
            p,
            withData: withData,
            withReadStream: withReadStream,
          ),
      ];
      return FilePickerResult(platformFiles);
    }
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    try {
      return await fs.getDirectoryPath(
        initialDirectory: initialDirectory,
        confirmButtonText: dialogTitle,
      );
    } catch (_) {
      final title = dialogTitle ?? 'Select Directory';
      return _runCliDialog([
        ['zenity', '--file-selection', '--directory', '--title=$title'],
        ['qarma', '--file-selection', '--directory', '--title=$title'],
        ['kdialog', '--getexistingdirectory', initialDirectory ?? '.'],
      ]);
    }
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    final groups = _typeGroups(type, allowedExtensions);
    String? path;
    try {
      final loc = await fs.getSaveLocation(
        suggestedName: fileName,
        initialDirectory: initialDirectory,
        acceptedTypeGroups: groups,
        confirmButtonText: dialogTitle,
      );
      path = loc?.path;
    } catch (_) {
      final title = dialogTitle ?? 'Save File';
      path = await _runCliDialog([
        [
          'zenity',
          '--file-selection',
          '--save',
          '--confirm-overwrite',
          '--title=$title',
          if (fileName != null && fileName.isNotEmpty) '--filename=$fileName',
        ],
        [
          'qarma',
          '--file-selection',
          '--save',
          '--title=$title',
          if (fileName != null && fileName.isNotEmpty) '--filename=$fileName',
        ],
        [
          'kdialog',
          '--getsavefilename',
          (initialDirectory != null && fileName != null)
              ? '$initialDirectory/$fileName'
              : (fileName ?? '.'),
        ],
      ]);
    }
    if (path != null && path.isNotEmpty && bytes != null) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    return path;
  }
}

