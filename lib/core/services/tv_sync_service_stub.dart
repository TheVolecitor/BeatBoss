import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Web implementation of [TvSyncService] using browser [web.WebSocket] + HTTP
/// POST so **Send over Internet** and **Receive over Internet** work on all
/// platforms including Web.
class TvSyncService {
  TvSyncService._();
  static final TvSyncService instance = TvSyncService._();

  static const String workerBaseUrl =
      'https://beatboss-tv-sync.thevolecitor.workers.dev';
  static const String pagesUrl = 'https://beatboss-tv-sync.thevolecitor.qzz.io';

  web.WebSocket? _activeSocket;

  static String generatePairingCode([int length = 6]) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }

  static String normalizeCode(String raw) =>
      raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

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

  Future<Uint8List> waitForBackup(
    String code, {
    Duration timeout = const Duration(minutes: 10),
    void Function()? onConnected,
  }) async {
    cancelWaiting();
    final normalized = normalizeCode(code);
    final wsUrl = workerBaseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    final socket = web.WebSocket('$wsUrl/ws?code=$normalized');
    socket.binaryType = 'arraybuffer';
    _activeSocket = socket;

    final completer = Completer<Uint8List>();
    final subs = <StreamSubscription<dynamic>>[
      socket.onOpen.listen((_) => onConnected?.call()),
      socket.onMessage.listen((event) {
        if (completer.isCompleted) return;
        final data = event.data;
        if (data.typeofEquals('string')) {
          completer.complete(
            Uint8List.fromList(utf8.encode((data as JSString).toDart)),
          );
        } else {
          final buf = (data as JSArrayBuffer).toDart;
          completer.complete(Uint8List.view(buf));
        }
      }),
      socket.onError.listen((_) {
        if (!completer.isCompleted) {
          completer.completeError(Exception('WebSocket connection error.'));
        }
      }),
      socket.onClose.listen((_) {
        if (!completer.isCompleted) {
          completer.completeError(
            Exception('Connection closed before backup arrived.'),
          );
        }
      }),
    ];

    try {
      return await completer.future.timeout(timeout);
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
      if (identical(_activeSocket, socket)) {
        _activeSocket = null;
      }
      try {
        socket.close();
      } catch (_) {}
    }
  }

  void cancelWaiting() {
    final socket = _activeSocket;
    _activeSocket = null;
    if (socket != null) {
      try {
        socket.close();
      } catch (_) {}
    }
  }
}
