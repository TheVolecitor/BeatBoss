import 'dart:typed_data';

Future<String?> exportLyricsVideoImpl({
  required Uint8List pngBytes,
  required String audioSource,
  required Duration start,
  required Duration duration,
  required String outputPath,
  void Function(double progress, String status)? onProgress,
}) async {
  throw UnsupportedError('Video export is not supported on Web.');
}

Future<String?> exportAnimatedLyricsVideoImpl({
  required int width,
  required int height,
  required int fps,
  required int frameCount,
  required Future<Uint8List?> Function(int frameIndex) renderFrameRgba,
  bool Function(int frameIndex)? shouldReusePreviousFrame,
  int bitRate = 3500000,
  required String audioSource,
  required Duration start,
  required Duration duration,
  required String outputPath,
  void Function(double progress, String status)? onProgress,
}) async {
  throw UnsupportedError('Video export is not supported on Web.');
}

Future<String?> exportNativeAnimatedLyricsVideoImpl({
  required Uint8List bgPngBytes,
  required int width,
  required int height,
  required String audioSource,
  required Duration start,
  required Duration duration,
  required String outputPath,
  required int fps,
  required int bitRate,
  required double normLeft,
  required double normTop,
  required double normWidth,
  required double normHeight,
  required double fontSizePx,
  required int fgColorArgb,
  required String? fontName,
  required bool centered,
  required bool extraBold,
  required bool showQuotes,
  required bool wordSync,
  required bool lineMoving,
  required int startLineIndex,
  required int selectedLineCount,
  required List<Map<String, dynamic>> lines,
  void Function(double progress, String status)? onProgress,
}) async {
  throw UnsupportedError('Video export is not supported on Web.');
}

Future<bool> isFfmpegAvailableImpl() async => false;

