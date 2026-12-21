import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Zero-polling BeatBoss TV Sync client backed by the Cloudflare Durable Object
/// relay (`beatboss-tv-sync`). Each sync uses only 2 requests total:
/// - 1 WebSocket upgrade on the TV (`waitForBackup`)
/// - 1 HTTP POST from phone/PC (`pushBackup`)
class TvSyncService {
  TvSyncService._();
  static final TvSyncService instance = TvSyncService._();

  static const String workerBaseUrl =
      'https://beatboss-tv-sync.thevolecitor.workers.dev';
  static const String pagesUrl = 'https://beatboss-tv-sync.thevolecitor.qzz.io';

  WebSocket? _activeSocket;

  static String generatePairingCode([int length = 6]) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }

  static String normalizeCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Sends `.bbdat` backup bytes to the TV listening on [code].
  Future<({bool delivered, bool queued})> pushBackup({
    required String code,
    required Uint8List bytes,
  }) async {
    final normalized = normalizeCode(code);
    if (normalized.length < 4) {
      throw ArgumentError('Enter a valid pairing code.');
    }
    final uri = Uri.parse('$workerBaseUrl/push?code=$normalized');
    final resp = await http.post(
      uri,
      headers: const {'Content-Type': 'application/octet-stream'},
      body: bytes,
    );
    Map<String, dynamic> data = const {};
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (resp.statusCode != 200 && resp.statusCode != 202) {
      throw Exception(data['error']?.toString() ?? 'HTTP ${resp.statusCode}');
    }
    return (
      delivered: ((data['delivered'] as num?)?.toInt() ?? 0) > 0,
      queued: data['queued'] == true,
    );
  }

  /// Opens a single hibernating WebSocket on [code] and waits for `.bbdat`
  /// backup bytes without any polling.
  Future<Uint8List> waitForBackup(
    String code, {
    Duration timeout = const Duration(minutes: 10),
    void Function()? onConnected,
  }) async {
    cancelWaiting();
    final normalized = normalizeCode(code);
    final wsUrl =
        workerBaseUrl.replaceFirst('https://', 'wss://').replaceFirst('http://', 'ws://');
    final socket = await WebSocket.connect('$wsUrl/ws?code=$normalized');
    _activeSocket = socket;
    onConnected?.call();

    final completer = Completer<Uint8List>();
    late final StreamSubscription<dynamic> sub;
    sub = socket.listen(
      (event) {
        if (completer.isCompleted) return;
        if (event is List<int>) {
          completer.complete(Uint8List.fromList(event));
        } else if (event is String) {
          completer.complete(Uint8List.fromList(utf8.encode(event)));
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) completer.completeError(err);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(
            Exception('Connection closed before backup arrived.'),
          );
        }
      },
      cancelOnError: true,
    );

    try {
      return await completer.future.timeout(timeout);
    } finally {
      await sub.cancel();
      if (identical(_activeSocket, socket)) {
        _activeSocket = null;
      }
      try {
        await socket.close();
      } catch (_) {}
    }
  }

  void cancelWaiting() {
    final socket = _activeSocket;
    _activeSocket = null;
    if (socket != null) {
      unawaited(socket.close().catchError((_) {}));
    }
  }
}

