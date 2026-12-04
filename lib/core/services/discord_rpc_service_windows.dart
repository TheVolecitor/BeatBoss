import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import '../models/models.dart';
import 'discord_rpc_payload.dart';
import 'discord_rpc_service.dart';

class DiscordRpcServiceWindows implements DiscordRpcService {
  static const String _appId = '1466686438450925786';
  static const String _pipeName = r'\\.\pipe\discord-ipc-0';

  int _hPipe = INVALID_HANDLE_VALUE;
  bool _isInitialized = false;

  @override
  void initialize() {
    if (_isInitialized) return;
    _connect();
  }

  void _connect() {
    final lpszPipeName = _pipeName.toNativeUtf16();
    try {
      _hPipe = CreateFile(
        lpszPipeName,
        GENERIC_READ | GENERIC_WRITE,
        0,
        nullptr,
        OPEN_EXISTING,
        0,
        NULL,
      );

      if (_hPipe != INVALID_HANDLE_VALUE) {
        print('[DiscordRPC] Connected to pipe.');
        _sendHandshake();
        _isInitialized = true;
      }
    } finally {
      calloc.free(lpszPipeName);
    }
  }

  void _sendHandshake() {
    _sendFrame(0, {
      'v': 1,
      'client_id': _appId,
    });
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

    if (_hPipe == INVALID_HANDLE_VALUE) {
      _connect();
      if (_hPipe == INVALID_HANDLE_VALUE) return;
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

    final payload = {
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': pid,
        'activity': activity,
      },
      'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
    };

    _sendFrame(1, payload);
  }

  void _sendFrame(int opcode, Map<String, dynamic> jsonBody) {
    if (_hPipe == INVALID_HANDLE_VALUE) return;

    final bytes = encodeDiscordIpcFrame(opcode, jsonBody);
    final buffer = calloc<Uint8>(bytes.length);

    try {
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      final lpNumberOfBytesWritten = calloc<DWORD>();
      final result = WriteFile(
        _hPipe,
        buffer,
        bytes.length,
        lpNumberOfBytesWritten,
        nullptr,
      );

      if (result == 0) {
        print('[DiscordRPC] WriteFile failed: ${GetLastError()}');
        _close();
      }

      calloc.free(lpNumberOfBytesWritten);
    } finally {
      calloc.free(buffer);
    }
  }

  @override
  void clearPresence() {
    if (_hPipe == INVALID_HANDLE_VALUE) return;

    _sendFrame(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': pid,
        'activity': null,
      },
      'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
    });
  }

  void _close() {
    if (_hPipe != INVALID_HANDLE_VALUE) {
      CloseHandle(_hPipe);
      _hPipe = INVALID_HANDLE_VALUE;
      _isInitialized = false;
    }
  }

  @override
  void dispose() {
    clearPresence();
    _close();
  }
}
