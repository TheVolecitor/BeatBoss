// Native-only download helpers. Contains all dart:io, audiotags, permission_handler
// and DASH code. This file is ONLY compiled when dart.library.html is NOT present (native).
// dart2js will NEVER compile this file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audiotags/audiotags.dart';

import '../models/models.dart';
import '../utils/flac_utils.dart';
import '../utils/dash_utils.dart';
import '../utils/web_metadata_writer.dart';
import 'settings_service.dart';
import 'dash_native_parser.dart' as dnp;

/// Request storage permissions on Android/iOS.
Future<void> requestNativePermissions({
  required bool isAndroid,
  required bool isIOS,
}) async {
  if (isAndroid) {
    // Downloads stage in app-private temp storage and export via MediaStore or
    // SAF (ACTION_OPEN_DOCUMENT_TREE); no MANAGE_EXTERNAL_STORAGE needed.
    // On Android 9 and below, request legacy WRITE_EXTERNAL_STORAGE if needed.
    final status = await Permission.storage.status;
    if (status.isDenied) {
      await Permission.storage.request();
    }
  } else if (isIOS) {
    // App sandbox Documents directory is always writable on iOS without
    // requesting Permission.storage.
    return;
  }
}

const MethodChannel _safChannel = MethodChannel('com.beatboss.app/saf');

Future<String> getAndroidStagingDir() async {
  final tmp = await getTemporaryDirectory();
  final dir = Directory('${tmp.path}${Platform.pathSeparator}beatboss_dl');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir.path;
}

Future<String?> pickSafDirectory() async {
  try {
    return await _safChannel.invokeMethod<String>('pickSafDirectory');
  } catch (e) {
    debugPrint('[SAF] pickSafDirectory error: $e');
    return null;
  }
}

Future<String> exportAndroidDownload({
  required String sourcePath,
  required String destDir,
  required String fileName,
  required String mimeType,
}) async {
  final exported = await _safChannel.invokeMethod<String>('exportAudioFile', {
    'sourcePath': sourcePath,
    'destDir': destDir,
    'fileName': fileName,
    'mimeType': mimeType,
  });
  if (exported == null || exported.isEmpty) {
    throw Exception('Failed to export downloaded file to $destDir');
  }
  return exported;
}

Future<bool> deleteContentUri(String uri) async {
  try {
    return (await _safChannel.invokeMethod<bool>('deleteUri', {'uri': uri})) ??
        false;
  } catch (_) {
    return false;
  }
}

/// Write ID3/FLAC metadata tags to a downloaded file.
Future<void> writeNativeMetadata(String filePath, Track track, Dio dio) async {
  final file = File(filePath);
  if (!await file.exists()) return;

  final dir = file.parent;
  final extension = file.path.split('.').last;
  final safeTempName =
      'temp_${DateTime.now().millisecondsSinceEpoch}.$extension';
  final safeTempPath = '${dir.path}${Platform.pathSeparator}$safeTempName';
  final safeFile = File(safeTempPath);

  try {
    if (await safeFile.exists()) await safeFile.delete();
    await file.rename(safeTempPath);

    try {
      final tag = Tag(
        title: track.title,
        trackArtist: track.artist,
        album: track.albumTitle,
        year: null,
        genre: null,
        trackNumber: null,
        trackTotal: null,
        discNumber: null,
        discTotal: null,
        pictures: [],
      );

      if (extension == 'm4a' || extension == 'mp4') {
        print(
            '[Metadata] Using WebMetadataWriter (Pure Dart MP4) for native M4A/MP4 tags...');
        final bytes = await safeFile.readAsBytes();
        final newBytes =
            await WebMetadataWriter.injectMetadata(bytes, track, dio);
        await safeFile.writeAsBytes(newBytes);
        print('[Metadata] Tags written successfully via WebMetadataWriter');
      } else if (extension == 'flac') {
        // NEVER use AudioTags/TagLib on FLAC - it rewrites the file and
        // truncates the audio payload. Use pure-Dart Vorbis Comment injection.
        print('[Metadata] Using FlacUtils (Pure Dart) for FLAC tags...');
        Uint8List? coverBytes;
        String coverMime = 'image/jpeg';
        if (track.albumCover != null && track.albumCover!.isNotEmpty) {
          try {
            final response = await dio.get(
              track.albumCover!,
              options: Options(responseType: ResponseType.bytes),
            );
            if (response.statusCode == 200) {
              coverBytes = Uint8List.fromList(response.data as List<int>);
              coverMime =
                  response.headers.value('content-type') ?? 'image/jpeg';
            }
          } catch (e) {
            print('[Metadata] Error fetching cover art for FLAC: $e');
          }
        }
        final durationSecs = track.duration != null
            ? (track.duration! > 10000
                ? track.duration! ~/ 1000
                : track.duration!)
            : 0;
        await FlacUtils.injectMetadataAndFix(
          safeFile,
          title: track.title,
          artist: track.artist,
          album: track.albumTitle,
          coverBytes: coverBytes,
          coverMimeType: coverMime,
          durationSeconds: durationSecs,
        );
        print('[Metadata] FLAC tags written successfully via FlacUtils');
      } else {
        if (track.albumCover != null && track.albumCover!.isNotEmpty) {
          try {
            final response = await dio.get(
              track.albumCover!,
              options: Options(responseType: ResponseType.bytes),
            );
            if (response.statusCode == 200) {
              final coverBytes = Uint8List.fromList(response.data as List<int>);
              final mimeType =
                  response.headers.value('content-type') ?? 'image/jpeg';
              tag.pictures.add(Picture(
                bytes: coverBytes,
                mimeType:
                    mimeType == 'image/png' ? MimeType.png : MimeType.jpeg,
                pictureType: PictureType.coverFront,
              ));
            }
          } catch (e) {
            print('[Metadata] Error fetching cover art: $e');
          }
        }

        await AudioTags.write(safeTempPath, tag);
        print('[Metadata] Tags written successfully via AudioTags');
      }
    } catch (e) {
      print('[Metadata] AudioTags write failed: $e');
    }
  } catch (e) {
    print('[Metadata] Rename error: $e');
  } finally {
    if (await safeFile.exists()) {
      try {
        if (await file.exists()) await file.delete();
        await safeFile.rename(filePath);
      } catch (e) {
        print('[Metadata] CRITICAL: Failed to restore filename: $e');
      }
    }
  }
}

const int _downloadChunkSize = 512 * 1024;
const int _maxConcurrentChunks = 4;

int? _parseContentRangeTotal(String? header) {
  if (header == null || !header.contains('/')) return null;
  final rawTotal = header.split('/').last.trim();
  if (rawTotal == '*') return null;
  final parsed = int.tryParse(rawTotal);
  return (parsed != null && parsed > 0) ? parsed : null;
}

void _throwIfCancelled(CancelToken cancelToken, String url) {
  if (cancelToken.isCancelled) {
    throw DioException.requestCancelled(
      requestOptions: RequestOptions(path: url),
      reason: cancelToken.cancelError?.error ?? 'Cancelled',
    );
  }
}

Future<String?> _streamSingleResponse({
  required Response<ResponseBody> response,
  required File file,
  required String url,
  required CancelToken cancelToken,
  required void Function(int received, int total) onProgress,
  int baseOffset = 0,
  int? expectedTotal,
}) async {
  final contentType = response.headers.value('content-type');
  expectedTotal ??=
      _parseContentRangeTotal(response.headers.value('content-range'));
  if (expectedTotal == null) {
    final cl = int.tryParse(response.headers.value('content-length') ?? '');
    if (cl != null && cl > 0) {
      expectedTotal = baseOffset + cl;
    }
  }

  final stream = response.data?.stream;
  if (stream == null) {
    throw const HttpException('Empty response stream from server');
  }

  IOSink? sink;
  try {
    sink = file.openWrite(
      mode: baseOffset > 0 ? FileMode.append : FileMode.write,
    );
    int writtenThisAttempt = 0;

    await for (final chunk in stream.timeout(
      const Duration(seconds: 30),
      onTimeout: (sinkCtrl) {
        sinkCtrl.addError(
          TimeoutException('Stream stalled for 30s during download'),
        );
        sinkCtrl.close();
      },
    )) {
      _throwIfCancelled(cancelToken, url);
      sink.add(chunk);
      writtenThisAttempt += chunk.length;
      onProgress(baseOffset + writtenThisAttempt, expectedTotal ?? -1);
    }

    await sink.flush();
    await sink.close();
    sink = null;
  } finally {
    if (sink != null) {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }
  }

  final finalSize = await file.exists() ? await file.length() : 0;
  if (expectedTotal != null && finalSize < expectedTotal) {
    throw HttpException(
      'Connection dropped early ($finalSize / $expectedTotal bytes received)',
    );
  }
  if (finalSize == 0) {
    throw const HttpException('Downloaded file is 0 bytes');
  }
  return contentType;
}

/// Downloads [url] to [tempPath] using concurrent bounded HTTP Range chunks
/// when supported (bypassing single-stream CDN throttling such as YouTube
/// `googlevideo.com` pacing), falling back cleanly to resumable streaming.
Future<String?> downloadNativeFileWithResume({
  required Dio dio,
  required String url,
  required String tempPath,
  required CancelToken cancelToken,
  required void Function(int received, int total) onProgress,
}) async {
  final file = File(tempPath);
  if (await file.exists()) {
    await file.delete();
  }

  // 1. Fast path: bounded multi-range download (probe bytes 0..512KB first).
  try {
    _throwIfCancelled(cancelToken, url);
    final probeResp = await dio.get<ResponseBody>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: const {
          'User-Agent': 'BeatBoss/1.0 (Flutter)',
          'Accept-Encoding': 'identity',
          'Range': 'bytes=0-${_downloadChunkSize - 1}',
        },
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        validateStatus: (status) =>
            status != null && (status == 200 || status == 206),
      ),
    );

    final status = probeResp.statusCode ?? 200;
    final totalBytes =
        _parseContentRangeTotal(probeResp.headers.value('content-range'));
    final contentType = probeResp.headers.value('content-type');

    if (status == 206 && totalBytes != null) {
      final probeStream = probeResp.data?.stream;
      if (probeStream == null) {
        throw const HttpException('Empty response stream from server');
      }

      final firstBuilder = BytesBuilder(copy: false);
      int lastReported = 0;
      await for (final chunk in probeStream.timeout(
        const Duration(seconds: 30),
        onTimeout: (sinkCtrl) {
          sinkCtrl.addError(
            TimeoutException('Stream stalled for 30s during download'),
          );
          sinkCtrl.close();
        },
      )) {
        _throwIfCancelled(cancelToken, url);
        firstBuilder.add(chunk);
        if (firstBuilder.length - lastReported >= 32 * 1024 ||
            firstBuilder.length >= totalBytes) {
          lastReported = firstBuilder.length;
          onProgress(firstBuilder.length.clamp(0, totalBytes), totalBytes);
        }
      }

      final firstBytes = firstBuilder.takeBytes();
      if (firstBytes.isEmpty) {
        throw const HttpException('Empty initial range chunk');
      }
      onProgress(firstBytes.length.clamp(0, totalBytes), totalBytes);

      final raf = await file.open(mode: FileMode.write);
      bool aborted = false;
      Future<void> writeChain = Future<void>.value();
      try {
        await raf.setPosition(0);
        await raf.writeFrom(firstBytes);

        if (firstBytes.length < totalBytes) {
          final slices = <({int start, int end})>[];
          for (int offset = firstBytes.length;
              offset < totalBytes;
              offset += _downloadChunkSize) {
            final end =
                math.min(offset + _downloadChunkSize - 1, totalBytes - 1);
            slices.add((start: offset, end: end));
          }

          final sliceProgress = List<int>.filled(slices.length, 0);
          int nextSlice = 0;
          int lastChunkReport = firstBytes.length;

          Future<void> writeAt(int offset, Uint8List bytes) {
            final future = writeChain.then((_) async {
              if (aborted) return;
              await raf.setPosition(offset);
              await raf.writeFrom(bytes);
            });
            writeChain = future.catchError((_) {});
            return future;
          }

          void reportAggregateProgress({bool force = false}) {
            int sum = firstBytes.length;
            for (final n in sliceProgress) {
              sum += n;
            }
            if (force ||
                sum - lastChunkReport >= 64 * 1024 ||
                sum >= totalBytes) {
              lastChunkReport = sum;
              onProgress(sum.clamp(0, totalBytes), totalBytes);
            }
          }

          Future<void> worker() async {
            while (!aborted) {
              final idx = nextSlice++;
              if (idx >= slices.length) return;
              final slice = slices[idx];
              final expectedLen = slice.end - slice.start + 1;

              Object? chunkErr;
              bool done = false;
              for (int attempt = 1;
                  attempt <= 4 && !done && !aborted;
                  attempt++) {
                _throwIfCancelled(cancelToken, url);
                sliceProgress[idx] = 0;
                try {
                  final resp = await dio.get<ResponseBody>(
                    url,
                    cancelToken: cancelToken,
                    options: Options(
                      responseType: ResponseType.stream,
                      headers: {
                        'User-Agent': 'BeatBoss/1.0 (Flutter)',
                        'Accept-Encoding': 'identity',
                        'Range': 'bytes=${slice.start}-${slice.end}',
                      },
                      connectTimeout: const Duration(seconds: 20),
                      receiveTimeout: const Duration(seconds: 30),
                      validateStatus: (s) => s == 206,
                    ),
                  );
                  final bodyStream = resp.data?.stream;
                  if (bodyStream == null) {
                    throw const HttpException('Empty range stream');
                  }
                  final builder = BytesBuilder(copy: false);
                  await for (final part in bodyStream.timeout(
                    const Duration(seconds: 30),
                    onTimeout: (sinkCtrl) {
                      sinkCtrl.addError(
                        TimeoutException('Range chunk stalled for 30s'),
                      );
                      sinkCtrl.close();
                    },
                  )) {
                    if (aborted) return;
                    _throwIfCancelled(cancelToken, url);
                    builder.add(part);
                    sliceProgress[idx] = builder.length;
                    reportAggregateProgress();
                  }
                  final bytes = builder.takeBytes();
                  if (bytes.length != expectedLen) {
                    throw HttpException(
                      'Incomplete range chunk (${bytes.length}/$expectedLen)',
                    );
                  }
                  sliceProgress[idx] = bytes.length;
                  await writeAt(slice.start, bytes);
                  reportAggregateProgress(force: true);
                  done = true;
                } catch (e) {
                  if (e is DioException && CancelToken.isCancel(e)) rethrow;
                  chunkErr = e;
                  if (attempt < 4 && !aborted) {
                    await Future.delayed(
                      Duration(milliseconds: 400 * (1 << (attempt - 1))),
                    );
                  }
                }
              }
              if (!done && !aborted) {
                aborted = true;
                throw chunkErr ?? const HttpException('Range chunk failed');
              }
            }
          }

          final workerCount = math.min(_maxConcurrentChunks, slices.length);
          await Future.wait([
            for (int w = 0; w < workerCount; w++) worker(),
          ]);
          await writeChain;
        }

        await raf.flush();
      } catch (_) {
        aborted = true;
        rethrow;
      } finally {
        aborted = true;
        await writeChain.catchError((_) {});
        await raf.close();
      }

      final finalSize = await file.exists() ? await file.length() : 0;
      if (finalSize < totalBytes) {
        throw HttpException(
          'Connection dropped early ($finalSize / $totalBytes bytes received)',
        );
      }
      return contentType;
    }

    // Server returned 200 OK (no Range support) or un-sized 206: stream directly.
    try {
      return await _streamSingleResponse(
        response: probeResp,
        file: file,
        url: url,
        cancelToken: cancelToken,
        onProgress: onProgress,
        expectedTotal: totalBytes,
      );
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) {
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
        rethrow;
      }
      // Fall through to resumable retry loop starting from what was written.
    }
  } catch (e) {
    if (e is DioException && CancelToken.isCancel(e)) {
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      rethrow;
    }
    debugPrint('[Download] Range download fallback to single-stream: $e');
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  // 2. Fallback: resumable single-stream download (up to 4 attempts).
  return _downloadSingleStreamWithResume(
    dio: dio,
    url: url,
    file: file,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );
}

Future<String?> _downloadSingleStreamWithResume({
  required Dio dio,
  required String url,
  required File file,
  required CancelToken cancelToken,
  required void Function(int received, int total) onProgress,
}) async {
  const maxAttempts = 4;
  int? expectedTotal;
  String? contentType;
  Object? lastError;

  for (int attempt = 1; attempt <= maxAttempts; attempt++) {
    _throwIfCancelled(cancelToken, url);

    final existingBytes = await file.exists() ? await file.length() : 0;
    final headers = <String, dynamic>{
      'User-Agent': 'BeatBoss/1.0 (Flutter)',
      'Accept-Encoding': 'identity',
      if (existingBytes > 0) 'Range': 'bytes=$existingBytes-',
    };

    try {
      final response = await dio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (status) =>
              status != null && (status == 200 || status == 206),
        ),
      );

      final status = response.statusCode ?? 200;
      contentType ??= response.headers.value('content-type');

      final isPartial = status == 206 && existingBytes > 0;
      final baseOffset = isPartial ? existingBytes : 0;
      if (!isPartial && existingBytes > 0) {
        await file.delete();
      }

      if (expectedTotal == null) {
        expectedTotal =
            _parseContentRangeTotal(response.headers.value('content-range'));
        if (expectedTotal == null) {
          final cl =
              int.tryParse(response.headers.value('content-length') ?? '');
          if (cl != null && cl > 0) {
            expectedTotal = baseOffset + cl;
          }
        }
      }

      return await _streamSingleResponse(
        response: response,
        file: file,
        url: url,
        cancelToken: cancelToken,
        onProgress: onProgress,
        baseOffset: baseOffset,
        expectedTotal: expectedTotal,
      );
    } catch (e, st) {
      if (e is DioException && CancelToken.isCancel(e)) {
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
        rethrow;
      }

      lastError = e;
      debugPrint(
        '[Download] Attempt $attempt/$maxAttempts failed for $url: $e\n$st',
      );

      if (attempt < maxAttempts) {
        final delayMs = 600 * (1 << (attempt - 1));
        await Future.delayed(Duration(milliseconds: delayMs));
      }
    }
  }

  if (await file.exists()) {
    try {
      await file.delete();
    } catch (_) {}
  }
  throw lastError ?? const HttpException('Download failed after retries');
}

/// Download a DASH manifest (segmented audio).
Future<bool> downloadDashTrack({
  required Track track,
  required String manifestDataUri,
  required String downloadDir,
  required String safeName,
  required SettingsService settingsService,
  required Dio dio,
  required Map<String, double> activeDownloads,
  required void Function() notifyCallback,
  void Function(double progress)? onProgress,
  void Function(bool success, String? error)? onComplete,
}) async {
  final trackId = track.id;
  try {
    final bool isDataUri = manifestDataUri.startsWith('data:');

    List<String> segmentUrls = [];
    String? initUrl;

    if (isDataUri) {
      final manifestBase64 = manifestDataUri.split(',').last;
      final manifestContent = utf8.decode(base64Decode(manifestBase64));
      final manifest = DashUtils.parseMpd(manifestContent);
      initUrl = manifest.initUrl;
      for (int index in manifest.segmentIndices) {
        segmentUrls.add(DashUtils.getSegmentUrl(manifest, index));
      }
    } else {
      // It's a standard HTTP URL, use DashNativeParser
      final manifest = await dnp.DashNativeParser.parse(manifestDataUri);
      initUrl = manifest.initSegmentUrl;
      segmentUrls = manifest.mediaSegmentUrls;
    }

    final totalSegments = segmentUrls.length;
    final List<Uint8List?> segmentBuffers =
        List.filled(segmentUrls.length, null);
    Uint8List? initBuffer;
    int completed = 0;

    // 1. Fetch Init Segment if present
    if (initUrl != null && initUrl.isNotEmpty) {
      final response = await dio.get<List<int>>(initUrl,
          options: Options(responseType: ResponseType.bytes));
      if (response.statusCode == 200 || response.statusCode == 206) {
        initBuffer = Uint8List.fromList(response.data!);
      }
    }

    // 2. Fetch Media Segments
    const int batchSize = 10;
    for (int i = 0; i < segmentUrls.length; i += batchSize) {
      final end = (i + batchSize < segmentUrls.length)
          ? i + batchSize
          : segmentUrls.length;
      final batch = segmentUrls.sublist(i, end);

      final results =
          await Future.wait(batch.asMap().entries.map((entry) async {
        final batchIndex = entry.key;
        final url = entry.value;
        Object? segErr;
        for (int attempt = 1; attempt <= 3; attempt++) {
          try {
            final response = await dio.get<List<int>>(
              url,
              options: Options(
                responseType: ResponseType.bytes,
                receiveTimeout: const Duration(seconds: 25),
              ),
            );
            if (response.data != null && response.data!.isNotEmpty) {
              return MapEntry(batchIndex + i, response.data!);
            }
            segErr = const HttpException('Empty DASH segment');
          } catch (e) {
            segErr = e;
            if (attempt < 3) {
              await Future.delayed(Duration(milliseconds: 400 * attempt));
            }
          }
        }
        throw segErr ?? const HttpException('Failed to fetch DASH segment');
      }));

      for (final entry in results) {
        segmentBuffers[entry.key] = Uint8List.fromList(entry.value);
      }
      completed += batch.length;
      final progress = (completed / totalSegments) * 100;
      activeDownloads[trackId] = progress;
      onProgress?.call(progress);
      notifyCallback();
    }

    // 3 & 4. Remux (FLAC or fMP4) and stream/write to disk on a background isolate
    final workDir =
        Platform.isAndroid ? await getAndroidStagingDir() : downloadDir;
    final stagedPath = await Isolate.run(() async {
      Uint8List? flacMetadata;
      if (initBuffer != null) {
        final raw = DashUtils.extractBoxData(initBuffer, 'dfLa');
        if (raw != null && raw.length > 4) {
          flacMetadata = raw.sublist(4);
        }
      }

      final String extension = flacMetadata != null ? '.flac' : '.m4a';
      final outPath = '$workDir${Platform.pathSeparator}$safeName$extension';
      final sink = File(outPath).openWrite();
      try {
        if (flacMetadata != null) {
          sink.add(const [0x66, 0x4C, 0x61, 0x43]); // fLaC Magic
          sink.add(flacMetadata);
          for (int i = 0; i < segmentBuffers.length; i++) {
            final buf = segmentBuffers[i];
            if (buf == null) continue;
            final mdata = DashUtils.extractBoxData(buf, 'mdat');
            if (mdata != null) sink.add(mdata);
          }
        } else {
          if (initBuffer != null) sink.add(initBuffer);
          for (int i = 0; i < segmentBuffers.length; i++) {
            final buf = segmentBuffers[i];
            if (buf != null) sink.add(buf);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      return outPath;
    });

    // 5. Write Metadata
    await writeNativeMetadata(stagedPath, track, dio);
    String finalPath = stagedPath;
    if (Platform.isAndroid) {
      final dot = stagedPath.lastIndexOf('.');
      final ext = dot >= 0 ? stagedPath.substring(dot) : '.m4a';
      finalPath = await exportAndroidDownload(
        sourcePath: stagedPath,
        destDir: downloadDir,
        fileName: '$safeName$ext',
        mimeType: ext == '.flac' ? 'audio/flac' : 'audio/mp4',
      );
    }
    await settingsService.registerDownload(trackId, finalPath, track: track);

    activeDownloads.remove(trackId);
    notifyCallback();
    onComplete?.call(true, null);
    return true;
  } catch (e) {
    print('[Download] DASH Error: $e');
    activeDownloads.remove(trackId);
    notifyCallback();
    onComplete?.call(false, e.toString());
    return false;
  }
}

/// Walk the raw FLAC metadata block bytes and clear the isLast bit on the
/// final block, so additional blocks can be appended by FlacUtils.
void _clearLastBlockFlag(Uint8List meta) {
  int offset = 0;
  int lastBlockOffset = -1;
  while (offset + 4 <= meta.length) {
    final headerByte = meta[offset];
    final isLast = (headerByte & 0x80) != 0;
    final length =
        (meta[offset + 1] << 16) | (meta[offset + 2] << 8) | meta[offset + 3];
    lastBlockOffset = offset;
    if (isLast) break;
    offset += 4 + length;
  }
  if (lastBlockOffset != -1) {
    meta[lastBlockOffset] = meta[lastBlockOffset] & 0x7F;
  }
}

/// Trigger web download - no-op on native.
Future<bool> triggerWebDownload(String url, String filename,
        {Track? track}) async =>
    false;
