import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import '../models/models.dart';
import 'discord_rpc_payload.dart';
import 'discord_rpc_service.dart';

/// Windows Discord Rich Presence via named pipe (`\\.\pipe\discord-ipc-N`).
/// All Win32 pipe I/O runs on a dedicated background [Isolate] so `CreateFile`
/// or `WriteFile` can never stall the Flutter UI thread, and inbound Discord
/// IPC frames are drained via `PeekNamedPipe` + `ReadFile` so the pipe buffer
/// never fills up over long listening sessions.
class DiscordRpcServiceWindows implements DiscordRpcService {
  static const String _appId = '1466686438450925786';

  ReceivePort? _receivePort;
  SendPort? _workerPort;
  final List<Map<String, dynamic>> _pending = [];
  bool _starting = false;
  bool _disposed = false;

  @override
  void initialize() {
    if (_disposed || _starting || _workerPort != null) return;
    _starting = true;
    final rp = ReceivePort();
    _receivePort = rp;
    rp.listen((msg) {
      if (msg is SendPort) {
        _workerPort = msg;
        _starting = false;
        for (final item in _pending) {
          msg.send(item);
        }
        _pending.clear();
        if (_disposed) {
          msg.send(const {'cmd': 'dispose'});
          _cleanupPort();
        }
      }
    });
    unawaited(_spawnWorker(rp.sendPort));
  }

  Future<void> _spawnWorker(SendPort mainPort) async {
    try {
      await Isolate.spawn(_rpcIsolateMain, mainPort);
    } catch (_) {
      _starting = false;
    }
  }

  void _sendToWorker(Map<String, dynamic> msg) {
    if (_disposed) return;
    final port = _workerPort;
    if (port != null) {
      port.send(msg);
      return;
    }
    if (_pending.length > 8) {
      _pending.removeAt(0);
    }
    _pending.add(msg);
    if (!_starting) {
      initialize();
    }
  }

  @override
  void updatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  }) {
    if (!options.enabled) {
      clearPresence();
      return;
    }

    final activity = buildDiscordActivity(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      options: options,
    );

    if (activity == null) {
      clearPresence();
      return;
    }

    _sendToWorker({
      'cmd': 'send',
      'opcode': 1,
      'body': {
        'cmd': 'SET_ACTIVITY',
        'args': {
          'pid': pid,
          'activity': activity,
        },
        'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    });
  }

  @override
  Future<bool> tryUpdatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  }) async {
    updatePresence(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      options: options,
    );
    return !_disposed && (_workerPort != null || _starting);
  }

  @override
  void clearPresence() {
    _sendToWorker({
      'cmd': 'send',
      'opcode': 1,
      'body': {
        'cmd': 'SET_ACTIVITY',
        'args': {
          'pid': pid,
          'activity': null,
        },
        'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    });
  }

  void _cleanupPort() {
    _receivePort?.close();
    _receivePort = null;
    _workerPort = null;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pending.clear();
    _workerPort?.send(const {'cmd': 'dispose'});
    _cleanupPort();
  }

  static void _rpcIsolateMain(SendPort mainPort) {
    final inbox = ReceivePort();
    mainPort.send(inbox.sendPort);

    int hPipe = INVALID_HANDLE_VALUE;

    void drainPipe() {
      if (hPipe == INVALID_HANDLE_VALUE) return;
      final lpAvail = calloc<DWORD>();
      final lpRead = calloc<DWORD>();
      try {
        while (true) {
          lpAvail.value = 0;
          final ok = PeekNamedPipe(hPipe, nullptr, 0, nullptr, lpAvail, nullptr);
          if (ok == 0 || lpAvail.value == 0) break;
          final toRead = lpAvail.value > 4096 ? 4096 : lpAvail.value;
          final buf = calloc<Uint8>(toRead);
          try {
            final readOk = ReadFile(hPipe, buf, toRead, lpRead, nullptr);
            if (readOk == 0 || lpRead.value == 0) break;
          } finally {
            calloc.free(buf);
          }
        }
      } finally {
        calloc.free(lpAvail);
        calloc.free(lpRead);
      }
    }

    void closePipe() {
      if (hPipe != INVALID_HANDLE_VALUE) {
        CloseHandle(hPipe);
        hPipe = INVALID_HANDLE_VALUE;
      }
    }

    bool sendFrame(int opcode, Map<String, dynamic> jsonBody) {
      if (hPipe == INVALID_HANDLE_VALUE) return false;
      drainPipe();
      final bytes = encodeDiscordIpcFrame(opcode, jsonBody);
      final buffer = calloc<Uint8>(bytes.length);
      final lpWritten = calloc<DWORD>();
      try {
        buffer.asTypedList(bytes.length).setAll(0, bytes);
        final result = WriteFile(
          hPipe,
          buffer,
          bytes.length,
          lpWritten,
          nullptr,
        );
        if (result == 0) {
          closePipe();
          return false;
        }
        drainPipe();
        return true;
      } finally {
        calloc.free(lpWritten);
        calloc.free(buffer);
      }
    }

    void connectPipe() {
      if (hPipe != INVALID_HANDLE_VALUE) return;
      for (var i = 0; i < 10; i++) {
        final name = r'\\.\pipe\discord-ipc-' '$i';
        final lpszPipeName = name.toNativeUtf16();
        try {
          hPipe = CreateFile(
            lpszPipeName,
            GENERIC_READ | GENERIC_WRITE,
            0,
            nullptr,
            OPEN_EXISTING,
            0,
            NULL,
          );
        } finally {
          calloc.free(lpszPipeName);
        }
        if (hPipe != INVALID_HANDLE_VALUE) {
          sendFrame(0, {'v': 1, 'client_id': _appId});
          return;
        }
      }
    }

    connectPipe();

    inbox.listen((msg) {
      if (msg is! Map) return;
      final cmd = msg['cmd'];
      if (cmd == 'dispose') {
        closePipe();
        inbox.close();
        Isolate.exit();
      } else if (cmd == 'send') {
        if (hPipe == INVALID_HANDLE_VALUE) {
          connectPipe();
        }
        if (hPipe != INVALID_HANDLE_VALUE) {
          final opcode = msg['opcode'] as int? ?? 1;
          final body = Map<String, dynamic>.from(msg['body'] as Map);
          if (!sendFrame(opcode, body)) {
            // Reconnect once if Discord restarted on a fresh pipe.
            connectPipe();
            if (hPipe != INVALID_HANDLE_VALUE) {
              sendFrame(opcode, body);
            }
          }
        }
      }
    });
  }
}
