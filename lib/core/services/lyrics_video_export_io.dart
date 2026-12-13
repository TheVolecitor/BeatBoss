import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const MethodChannel _videoExportChannel =
    MethodChannel('com.beatboss.app/video_export');

String? _cachedDesktopH264Encoder;

Future<String> _pickDesktopH264Encoder() async {
  if (_cachedDesktopH264Encoder != null) return _cachedDesktopH264Encoder!;
  final candidates = Platform.isMacOS
      ? const ['h264_videotoolbox']
      : Platform.isWindows
          ? const ['h264_nvenc', 'h264_amf', 'h264_qsv']
          : const ['h264_nvenc', 'h264_qsv'];
  try {
    final res = await Process.run('ffmpeg', ['-hide_banner', '-encoders']);
    final out = res.stdout.toString();
    for (final enc in candidates) {
      if (!out.contains(enc)) continue;
      // Quick 64x64 1-frame hardware probe so missing GPU drivers fall back cleanly.
      final probe = await Process.run('ffmpeg', [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'color=c=black:s=64x64:d=0.1',
        '-frames:v',
        '1',
        '-c:v',
        enc,
        '-f',
        'null',
        '-',
      ]);
      if (probe.exitCode == 0) {
        _cachedDesktopH264Encoder = enc;
        return enc;
      }
    }
  } catch (_) {}
  _cachedDesktopH264Encoder = 'libx264';
  return 'libx264';
}

List<String> _desktopEncoderFlags(
  String encoder, {
  bool stillImage = false,
  int? gopFrames,
}) {
  return [
    '-c:v',
    encoder,
    if (encoder == 'h264_nvenc') ...['-preset', 'p2', '-tune', 'll']
    else if (encoder == 'h264_amf') ...['-quality', 'speed']
    else if (encoder == 'h264_qsv') ...['-preset', 'veryfast']
    else if (encoder == 'libx264') ...[
      '-preset',
      'veryfast',
      if (stillImage) ...['-tune', 'stillimage'],
    ],
    if (gopFrames != null) ...['-g', '$gopFrames'],
  ];
}

Future<bool> isFfmpegAvailableImpl() async {
  if (Platform.isAndroid) return true;
  try {
    final res = await Process.run('ffmpeg', ['-version']);
    return res.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Future<({String path, bool isTemp})> _ensureLocalAudioForAndroid(
  String audioSource,
  void Function(double progress, String status)? onProgress,
) async {
  if (!audioSource.startsWith('http://') && !audioSource.startsWith('https://')) {
    return (path: audioSource, isTemp: false);
  }
  onProgress?.call(0.02, 'Downloading audio...');
  final tempDir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final tmpAudio = File('${tempDir.path}${Platform.pathSeparator}aud_$stamp.m4a');
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(audioSource));
    final res = await req.close();
    if (res.statusCode >= 400) {
      throw Exception('Audio download failed (HTTP ${res.statusCode})');
    }
    final sink = tmpAudio.openWrite();
    await res.pipe(sink);
    return (path: tmpAudio.path, isTemp: true);
  } finally {
    client.close();
  }
}

Future<String?> exportLyricsVideoImpl({
  required Uint8List pngBytes,
  required String audioSource,
  required Duration start,
  required Duration duration,
  required String outputPath,
  void Function(double progress, String status)? onProgress,
}) async {
  final tempDir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final imgFile = File('${tempDir.path}${Platform.pathSeparator}card_$stamp.png');
  await imgFile.writeAsBytes(pngBytes, flush: true);

  final totalMs = duration.inMilliseconds.clamp(1500, 120000);
  final startSec = (start.inMilliseconds / 1000.0).toStringAsFixed(3);
  final durSec = (totalMs / 1000.0).toStringAsFixed(3);

  if (Platform.isAndroid) {
    _videoExportChannel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress' && call.arguments is Map) {
        final args = call.arguments as Map;
        final p = (args['progress'] as num?)?.toDouble() ?? 0.0;
        final s = args['status'] as String? ?? 'Encoding MP4...';
        onProgress?.call(p, s);
      }
    });
    String? tempAudioPath;
    try {
      try {
        final res = await _videoExportChannel.invokeMethod<String>('exportStatic', {
          'pngPath': imgFile.path,
          'audioPath': audioSource,
          'startMs': start.inMilliseconds,
          'durationMs': totalMs,
          'outputPath': outputPath,
        });
        return res ?? outputPath;
      } catch (e) {
        if (!audioSource.startsWith('http://') &&
            !audioSource.startsWith('https://')) {
          rethrow;
        }
        // Fallback: download stream locally if server rejects MediaExtractor HTTP range requests.
        final audioInfo =
            await _ensureLocalAudioForAndroid(audioSource, onProgress);
        if (audioInfo.isTemp) tempAudioPath = audioInfo.path;
        final res =
            await _videoExportChannel.invokeMethod<String>('exportStatic', {
          'pngPath': imgFile.path,
          'audioPath': audioInfo.path,
          'startMs': start.inMilliseconds,
          'durationMs': totalMs,
          'outputPath': outputPath,
        });
        return res ?? outputPath;
      }
    } finally {
      _videoExportChannel.setMethodCallHandler(null);
      try {
        if (await imgFile.exists()) await imgFile.delete();
        if (tempAudioPath != null) {
          final f = File(tempAudioPath);
          if (await f.exists()) await f.delete();
        }
      } catch (_) {}
    }
  }

  try {
    final encoder = await _pickDesktopH264Encoder();
    onProgress?.call(0.0, 'Starting FFmpeg ($encoder)...');
    final args = <String>[
      '-y',
      '-framerate',
      '1',
      '-loop',
      '1',
      '-i',
      imgFile.path,
      '-ss',
      startSec,
      '-t',
      durSec,
      '-i',
      audioSource,
      // Ensure even width/height and accurate sRGB -> BT.709 YUV420p color conversion
      '-vf',
      'scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709:out_range=tv',
      ..._desktopEncoderFlags(encoder, stillImage: true, gopFrames: 10),
      '-color_primaries',
      'bt709',
      '-color_trc',
      'bt709',
      '-colorspace',
      'bt709',
      '-color_range',
      'tv',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-shortest',
      '-movflags',
      '+faststart',
      '-stats_period',
      '0.15',
      '-nostats',
      '-progress',
      'pipe:1',
      outputPath,
    ];

    final proc = await Process.start('ffmpeg', args);
    final stderrLines = <String>[];

    void reportUs(int us) {
      if (us <= 0) return;
      final p = (us / 1000.0 / totalMs).clamp(0.01, 0.99);
      final encodedSec = (us / 1000000.0).clamp(0.0, totalMs / 1000.0);
      final totalSec = totalMs / 1000.0;
      onProgress?.call(
        p,
        'Encoding ${(p * 100).round()}% (${encodedSec.toStringAsFixed(1)}s / ${totalSec.toStringAsFixed(1)}s)',
      );
    }

    final stdoutSub = proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.startsWith('out_time_us=')) {
        final us = int.tryParse(line.substring('out_time_us='.length).trim());
        if (us != null) reportUs(us);
      } else if (line.startsWith('out_time_ms=')) {
        final us = int.tryParse(line.substring('out_time_ms='.length).trim());
        if (us != null) reportUs(us);
      } else if (line.startsWith('out_time=')) {
        final us = _parseFfmpegTimeUs(line.substring('out_time='.length).trim());
        if (us != null) reportUs(us);
      } else if (line == 'progress=end') {
        onProgress?.call(0.99, 'Finalizing MP4...');
      }
    });

    final stderrSub = proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) {
        stderrLines.add(trimmed);
        if (stderrLines.length > 20) stderrLines.removeAt(0);
      }
    });

    final exitCode = await proc.exitCode;
    await Future.wait([stdoutSub.cancel(), stderrSub.cancel()]);

    if (exitCode != 0) {
      throw Exception(
        stderrLines.isNotEmpty
            ? stderrLines.last
            : 'ffmpeg exited with code $exitCode',
      );
    }
    onProgress?.call(1.0, 'Done');
    return outputPath;
  } finally {
    try {
      if (await imgFile.exists()) await imgFile.delete();
    } catch (_) {}
  }
}

int? _parseFfmpegTimeUs(String raw) {
  final parts = raw.split(':');
  if (parts.length != 3) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final s = double.tryParse(parts[2]);
  if (h == null || m == null || s == null || s < 0) return null;
  return (((h * 3600) + (m * 60) + s) * 1000000).round();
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
  final totalMs = duration.inMilliseconds.clamp(1500, 120000);
  final startSec = (start.inMilliseconds / 1000.0).toStringAsFixed(3);
  final durSec = (totalMs / 1000.0).toStringAsFixed(3);

  if (Platform.isAndroid) {
    _videoExportChannel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress' && call.arguments is Map) {
        final args = call.arguments as Map;
        final p = (args['progress'] as num?)?.toDouble() ?? 0.0;
        final s = args['status'] as String? ?? 'Encoding MP4...';
        onProgress?.call(p, s);
      }
    });
    try {
      onProgress?.call(0.03, 'Starting native encoder...');
      await _videoExportChannel.invokeMethod('startAnimated', {
        'width': width,
        'height': height,
        'fps': fps,
        'frameCount': frameCount,
        'audioPath': audioSource,
        'startMs': start.inMilliseconds,
        'durationMs': totalMs,
        'outputPath': outputPath,
        'bitRate': bitRate,
      });
      var i = 0;
      while (i < frameCount) {
        if (i > 0 && (shouldReusePreviousFrame?.call(i) ?? false)) {
          var repeatCount = 1;
          while (i + repeatCount < frameCount &&
              (shouldReusePreviousFrame?.call(i + repeatCount) ?? false)) {
            repeatCount++;
          }
          await _videoExportChannel
              .invokeMethod('repeatFrame', {'count': repeatCount});
          i += repeatCount;
        } else {
          final rgba = await renderFrameRgba(i);
          if (rgba == null) break;
          await _videoExportChannel.invokeMethod('pushFrame', {'rgba': rgba});
          i++;
        }
        final renderP = (i / frameCount).clamp(0.01, 1.0);
        final overall = (renderP * 0.85).clamp(0.01, 0.85);
        onProgress?.call(overall, 'Encoding frame $i / $frameCount');
      }
      final res = await _videoExportChannel.invokeMethod<String>('finishAnimated');
      return res ?? outputPath;
    } catch (e) {
      try {
        await _videoExportChannel.invokeMethod('cancelAnimated');
      } catch (_) {}
      rethrow;
    } finally {
      _videoExportChannel.setMethodCallHandler(null);
    }
  }

  final encoder = await _pickDesktopH264Encoder();
  onProgress?.call(0.0, 'Starting animated FFmpeg ($encoder)...');
  final args = <String>[
    '-y',
    '-f',
    'rawvideo',
    '-pix_fmt',
    'rgba',
    '-s',
    '${width}x$height',
    '-r',
    '$fps',
    '-i',
    'pipe:0',
    '-ss',
    startSec,
    '-t',
    durSec,
    '-i',
    audioSource,
    '-vf',
    'scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709:out_range=tv',
    ..._desktopEncoderFlags(encoder, gopFrames: fps * 2),
    '-b:v',
    '${(bitRate / 1000).round()}k',
    '-color_primaries',
    'bt709',
    '-color_trc',
    'bt709',
    '-colorspace',
    'bt709',
    '-color_range',
    'tv',
    '-pix_fmt',
    'yuv420p',
    '-c:a',
    'aac',
    '-b:a',
    '192k',
    '-shortest',
    '-movflags',
    '+faststart',
    '-stats_period',
    '0.15',
    '-nostats',
    '-progress',
    'pipe:1',
    outputPath,
  ];

  final proc = await Process.start('ffmpeg', args);
  final stderrLines = <String>[];
  var pipingDone = false;
  var ffmpegExited = false;
  var lastProgressMs = 0;
  unawaited(proc.stdin.done.catchError((_) {}));
  unawaited(proc.exitCode.then((_) => ffmpegExited = true));

  final stdoutSub = proc.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    if (!pipingDone) return;
    if (line.startsWith('out_time_us=')) {
      final us = int.tryParse(line.substring('out_time_us='.length).trim());
      if (us != null && us > 0) {
        final encP = (us / 1000.0 / totalMs).clamp(0.0, 1.0);
        final overall = (0.85 + encP * 0.14).clamp(0.85, 0.99);
        onProgress?.call(overall, 'Finalizing video ${(encP * 100).round()}%...');
      }
    } else if (line == 'progress=end') {
      onProgress?.call(0.99, 'Finalizing MP4...');
    }
  });

  final stderrSub = proc.stderr
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      stderrLines.add(trimmed);
      if (stderrLines.length > 20) stderrLines.removeAt(0);
    }
  });

  try {
    Uint8List? lastRgba;
    for (var i = 0; i < frameCount; i++) {
      if (ffmpegExited) break;
      final Uint8List? rgba;
      final reused = i > 0 &&
          lastRgba != null &&
          (shouldReusePreviousFrame?.call(i) ?? false);
      if (reused) {
        rgba = lastRgba;
      } else {
        rgba = await renderFrameRgba(i);
        if (rgba == null || ffmpegExited) break;
        lastRgba = rgba;
      }
      proc.stdin.add(rgba);
      if (i % 4 == 3) {
        await proc.stdin.flush();
      }
      if (!reused && i % 8 == 7) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      } else if (i % 12 == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (nowMs - lastProgressMs >= 120 || i == frameCount - 1) {
        lastProgressMs = nowMs;
        final renderP = ((i + 1) / frameCount).clamp(0.01, 1.0);
        final overall = (renderP * 0.85).clamp(0.01, 0.85);
        onProgress?.call(
          overall,
          i < 8
              ? 'Buffering audio & encoding (${i + 1}/$frameCount)...'
              : 'Encoding frame ${i + 1} / $frameCount',
        );
      }
    }
    pipingDone = true;
    onProgress?.call(0.86, 'Finalizing MP4...');
    await proc.stdin.flush();
    await proc.stdin.close();
  } catch (e) {
    proc.kill();
    await Future.wait([stdoutSub.cancel(), stderrSub.cancel()]);
    rethrow;
  }

  final exitCode = await proc.exitCode;
  await Future.wait([stdoutSub.cancel(), stderrSub.cancel()]);

  if (exitCode != 0) {
    throw Exception(
      stderrLines.isNotEmpty
          ? stderrLines.last
          : 'ffmpeg exited with code $exitCode',
    );
  }
  onProgress?.call(1.0, 'Done');
  return outputPath;
}

String _assTime(int ms) {
  final clamped = ms.clamp(0, 35999999);
  final h = clamped ~/ 3600000;
  final m = (clamped % 3600000) ~/ 60000;
  final s = (clamped % 60000) ~/ 1000;
  final cs = (clamped % 1000) ~/ 10;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}

String _assColor(int argb, {int alphaOverride = 0}) {
  final b = (argb & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
  final g = ((argb >> 8) & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
  final r = ((argb >> 16) & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
  final a = alphaOverride.clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '&H$a$b$g$r';
}

String _buildAssSubtitles({
  required int width,
  required int height,
  required int startMs,
  required int durationMs,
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
}) {
  final primaryCol = _assColor(fgColorArgb, alphaOverride: 0);
  final dimCol = _assColor(fgColorArgb, alphaOverride: 163); // ~36% opacity
  final boldFlag = extraBold ? -1 : 0;
  final alignCode = centered ? 5 : 4; // middle-center or middle-left
  final marginL = (normLeft * width).round().clamp(10, width - 40);
  final marginR = ((1.0 - normLeft - normWidth) * width).round().clamp(10, width - 40);
  final font = (fontName != null && fontName.trim().isNotEmpty) ? fontName.trim() : 'Arial';

  final buf = StringBuffer()
    ..writeln('[Script Info]')
    ..writeln('ScriptType: v4.00+')
    ..writeln('PlayResX: $width')
    ..writeln('PlayResY: $height')
    ..writeln('WrapStyle: 0')
    ..writeln('ScaledBorderAndShadow: yes')
    ..writeln('')
    ..writeln('[V4+ Styles]')
    ..writeln(
      'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding',
    )
    ..writeln(
      'Style: Default,$font,${fontSizePx.round()},$primaryCol,$dimCol,&H00000000,&H00000000,$boldFlag,0,0,0,100,100,0,0,1,0,0,$alignCode,$marginL,$marginR,0,1',
    )
    ..writeln('')
    ..writeln('[Events]')
    ..writeln(
      'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text',
    );

  String escapeAss(String s) =>
      s.replaceAll('{', '\\{').replaceAll('}', '\\}');

  String buildWordText(Map<String, dynamic> lineMap, String txt, int lineStartRelMs) {
    final words = lineMap['words'] as List<dynamic>? ?? const [];
    if (!wordSync || words.isEmpty) return escapeAss(txt);
    final sb = StringBuffer();
    for (var w = 0; w < words.length; w++) {
      final wm = words[w] as Map<String, dynamic>;
      final wStart = (wm['startMs'] as num?)?.toInt() ?? 0;
      final wEnd = (wm['endMs'] as num?)?.toInt() ?? (wStart + 450);
      final durCs = ((wEnd - wStart).clamp(40, 20000) / 10).round();
      final wText = escapeAss(wm['text']?.toString() ?? '');
      if (w == 0) {
        final leadCs = ((wStart - (startMs + lineStartRelMs)).clamp(0, 10000) / 10).round();
        if (leadCs > 0) sb.write('{\\k$leadCs}');
      }
      sb.write('{\\kf$durCs}$wText');
    }
    return sb.toString();
  }

  final boxLeft = normLeft * width;
  final boxTop = normTop * height;
  final boxW = normWidth * width;
  final boxH = normHeight * height;
  final posX = centered ? (boxLeft + boxW * 0.5).round() : boxLeft.round();
  final centerY = (boxTop + boxH * 0.5).round();
  final slotH = (boxH * 0.40).round();

  if (lineMoving && lines.isNotEmpty) {
    final sIdx = startLineIndex.clamp(0, lines.length - 1);
    final eIdx = (sIdx + selectedLineCount).clamp(sIdx + 1, lines.length);
    for (var i = sIdx; i < eIdx; i++) {
      final lm = lines[i];
      final lStart = ((lm['startMs'] as num?)?.toInt() ?? startMs) - startMs;
      final lEnd = (i + 1 < lines.length
              ? ((lines[i + 1]['startMs'] as num?)?.toInt() ?? (startMs + durationMs))
              : (startMs + durationMs)) -
          startMs;
      final sRel = lStart.clamp(0, durationMs);
      final eRel = lEnd.clamp(sRel + 100, durationMs);
      final rawTxt = lm['text']?.toString() ?? '';
      final txt = showQuotes ? '“$rawTxt”' : rawTxt;
      final formatted = buildWordText(lm, txt, sRel);

      // Active line slides from bottom slot into center
      final moveTag = i > sIdx
          ? '\\move($posX,${centerY + slotH},$posX,$centerY,0,420)'
          : '\\pos($posX,$centerY)';
      buf.writeln(
        'Dialogue: 1,${_assTime(sRel)},${_assTime(eRel)},Default,,0,0,0,,{$moveTag}$formatted',
      );
      // Preceding line translucent in upper slot
      if (i - 1 >= 0) {
        final prevTxt = lines[i - 1]['text']?.toString() ?? '';
        buf.writeln(
          'Dialogue: 0,${_assTime(sRel)},${_assTime(eRel)},Default,,0,0,0,,{\\pos($posX,${centerY - slotH})\\alpha&H9E&\\fscx89\\fscy89}$prevTxt',
        );
      }
      // Succeeding line translucent in lower slot
      if (i + 1 < lines.length) {
        final nextTxt = lines[i + 1]['text']?.toString() ?? '';
        buf.writeln(
          'Dialogue: 0,${_assTime(sRel)},${_assTime(eRel)},Default,,0,0,0,,{\\pos($posX,${centerY + slotH})\\alpha&H9E&\\fscx89\\fscy89}$nextTxt',
        );
      }
    }
  } else if (lines.isNotEmpty) {
    final sIdx = startLineIndex.clamp(0, lines.length - 1);
    final eIdx = (sIdx + selectedLineCount).clamp(sIdx + 1, lines.length);
    final count = eIdx - sIdx;
    final baseStep = fontSizePx * 1.45;
    final extraPerLine =
        ((boxH - baseStep * count).clamp(0.0, boxH)) / count.clamp(1, 12);
    final lineStep =
        (baseStep + extraPerLine).clamp(fontSizePx * 1.25, fontSizePx * 2.4).round();
    final startY = centerY - (((count - 1) * lineStep) ~/ 2);
    for (var k = 0; k < count; k++) {
      final i = sIdx + k;
      final lm = lines[i];
      final rawTxt = lm['text']?.toString() ?? '';
      final txt = showQuotes
          ? '${k == 0 ? '“' : ''}$rawTxt${k == count - 1 ? '”' : ''}'
          : rawTxt;
      final y = startY + k * lineStep;
      final formatted = buildWordText(lm, txt, 0);
      buf.writeln(
        'Dialogue: 1,${_assTime(0)},${_assTime(durationMs)},Default,,0,0,0,,{\\pos($posX,$y)}$formatted',
      );
    }
  }

  return buf.toString();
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
  final tempDir = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final bgFile = File('${tempDir.path}${Platform.pathSeparator}bg_$stamp.png');
  await bgFile.writeAsBytes(bgPngBytes, flush: true);

  final totalMs = duration.inMilliseconds.clamp(1500, 120000);
  final startSec = (start.inMilliseconds / 1000.0).toStringAsFixed(3);
  final durSec = (totalMs / 1000.0).toStringAsFixed(3);

  if (Platform.isAndroid) {
    _videoExportChannel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress' && call.arguments is Map) {
        final args = call.arguments as Map;
        final p = (args['progress'] as num?)?.toDouble() ?? 0.0;
        final s = args['status'] as String? ?? 'Encoding MP4...';
        onProgress?.call(p, s);
      }
    });
    String? tempAudioPath;
    try {
      try {
        final res = await _videoExportChannel.invokeMethod<String>('exportAnimatedNative', {
          'bgPngPath': bgFile.path,
          'audioPath': audioSource,
          'startMs': start.inMilliseconds,
          'durationMs': totalMs,
          'outputPath': outputPath,
          'fps': fps,
          'bitRate': bitRate,
          'normLeft': normLeft,
          'normTop': normTop,
          'normWidth': normWidth,
          'normHeight': normHeight,
          'fontSizePx': fontSizePx,
          'fgColor': fgColorArgb,
          'centered': centered,
          'extraBold': extraBold,
          'showQuotes': showQuotes,
          'wordSync': wordSync,
          'lineMoving': lineMoving,
          'startLineIndex': startLineIndex,
          'selectedLineCount': selectedLineCount,
          'lines': lines,
        });
        return res ?? outputPath;
      } catch (e) {
        if (!audioSource.startsWith('http://') &&
            !audioSource.startsWith('https://')) {
          rethrow;
        }
        final audioInfo =
            await _ensureLocalAudioForAndroid(audioSource, onProgress);
        if (audioInfo.isTemp) tempAudioPath = audioInfo.path;
        final res = await _videoExportChannel.invokeMethod<String>('exportAnimatedNative', {
          'bgPngPath': bgFile.path,
          'audioPath': audioInfo.path,
          'startMs': start.inMilliseconds,
          'durationMs': totalMs,
          'outputPath': outputPath,
          'fps': fps,
          'bitRate': bitRate,
          'normLeft': normLeft,
          'normTop': normTop,
          'normWidth': normWidth,
          'normHeight': normHeight,
          'fontSizePx': fontSizePx,
          'fgColor': fgColorArgb,
          'centered': centered,
          'extraBold': extraBold,
          'showQuotes': showQuotes,
          'wordSync': wordSync,
          'lineMoving': lineMoving,
          'startLineIndex': startLineIndex,
          'selectedLineCount': selectedLineCount,
          'lines': lines,
        });
        return res ?? outputPath;
      }
    } finally {
      _videoExportChannel.setMethodCallHandler(null);
      try {
        if (await bgFile.exists()) await bgFile.delete();
        if (tempAudioPath != null) {
          final f = File(tempAudioPath);
          if (await f.exists()) await f.delete();
        }
      } catch (_) {}
    }
  }

  // Desktop: zero-readback ASS subtitle overlay rendered natively by FFmpeg + hardware encoder!
  final assFile = File('${tempDir.path}${Platform.pathSeparator}lyr_$stamp.ass');
  final assContent = _buildAssSubtitles(
    width: width,
    height: height,
    startMs: start.inMilliseconds,
    durationMs: totalMs,
    normLeft: normLeft,
    normTop: normTop,
    normWidth: normWidth,
    normHeight: normHeight,
    fontSizePx: fontSizePx,
    fgColorArgb: fgColorArgb,
    fontName: fontName,
    centered: centered,
    extraBold: extraBold,
    showQuotes: showQuotes,
    wordSync: wordSync,
    lineMoving: lineMoving,
    startLineIndex: startLineIndex,
    selectedLineCount: selectedLineCount,
    lines: lines,
  );
  await assFile.writeAsString(assContent, flush: true);

  final encoder = await _pickDesktopH264Encoder();
  final escapedAss = assFile.path.replaceAll('\\', '/').replaceAll(':', '\\:');
  onProgress?.call(0.05, 'Encoding with $encoder...');

  Future<void> runWithEncoder(String enc) async {
    final args = <String>[
      '-y',
      '-loop',
      '1',
      '-r',
      '$fps',
      '-i',
      bgFile.path,
      '-ss',
      startSec,
      '-t',
      durSec,
      '-i',
      audioSource,
      '-vf',
      "ass='$escapedAss',scale=trunc(iw/2)*2:trunc(ih/2)*2",
      ..._desktopEncoderFlags(enc, gopFrames: fps * 2),
      '-b:v',
      '${(bitRate / 1000).round()}k',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-shortest',
      '-movflags',
      '+faststart',
      '-stats_period',
      '0.15',
      '-nostats',
      '-progress',
      'pipe:1',
      outputPath,
    ];

    final proc = await Process.start('ffmpeg', args);
    final stderrLines = <String>[];
    final stdoutSub = proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.startsWith('out_time_us=')) {
        final us = int.tryParse(line.substring('out_time_us='.length).trim());
        if (us != null && us > 0) {
          final p = (us / 1000.0 / totalMs).clamp(0.05, 0.99);
          onProgress?.call(p, 'Encoding ${(p * 100).round()}% ($enc)...');
        }
      } else if (line == 'progress=end') {
        onProgress?.call(0.99, 'Finalizing MP4...');
      }
    });
    final stderrSub = proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final t = line.trim();
      if (t.isNotEmpty) {
        stderrLines.add(t);
        if (stderrLines.length > 20) stderrLines.removeAt(0);
      }
    });

    final exitCode = await proc.exitCode;
    await Future.wait([stdoutSub.cancel(), stderrSub.cancel()]);
    if (exitCode != 0) {
      throw Exception(
        stderrLines.isNotEmpty
            ? stderrLines.last
            : 'ffmpeg exited with code $exitCode',
      );
    }
  }

  try {
    try {
      await runWithEncoder(encoder);
    } catch (e) {
      if (encoder == 'libx264') rethrow;
      _cachedDesktopH264Encoder = 'libx264';
      onProgress?.call(0.05, 'Retrying with libx264...');
      await runWithEncoder('libx264');
    }
    onProgress?.call(1.0, 'Done');
    return outputPath;
  } finally {
    try {
      if (await bgFile.exists()) await bgFile.delete();
      if (await assFile.exists()) await assFile.delete();
    } catch (_) {}
  }
}

