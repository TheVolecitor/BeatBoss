import 'dart:async';
import 'dart:io';

import '../models/models.dart';
import 'discord_rpc_payload.dart';
import 'discord_rpc_service.dart';

/// Discord Rich Presence implementation for Linux and macOS over Unix domain
/// sockets (`discord-ipc-0`..`discord-ipc-9`).
class DiscordRpcServiceUnix implements DiscordRpcService {
  static const String _appId = '1466686438450925786';

  Socket? _socket;
  bool _connecting = false;
  Future<void>? _connectFuture;

  @override
  void initialize() {
    unawaited(_ensureConnected());
  }

  List<String> _candidateDirectories() {
    final env = Platform.environment;
    final dirs = <String>[];
    final xdg = env['XDG_RUNTIME_DIR'];
    if (xdg != null && xdg.isNotEmpty) {
      dirs.add(xdg);
      dirs.add('$xdg/app/com.discordapp.Discord');
      dirs.add('$xdg/snap.discord');
    }
    final tmpdir = env['TMPDIR'] ?? env['TMP'] ?? env['TEMP'];
    if (tmpdir != null && tmpdir.isNotEmpty) {
      dirs.add(tmpdir);
    }
    dirs.add('/tmp');
    return dirs.toSet().toList();
  }

  Future<bool> _ensureConnected() async {
    if (_socket != null) return true;
    if (_connecting && _connectFuture != null) {
      await _connectFuture;
      return _socket != null;
    }

    _connecting = true;
    _connectFuture = _connectInternal();
    try {
      await _connectFuture;
    } finally {
      _connecting = false;
    }
    return _socket != null;
  }

  Future<void> _connectInternal() async {
    for (final dir in _candidateDirectories()) {
      for (var i = 0; i < 10; i++) {
        final path = '$dir/discord-ipc-$i';
        try {
          if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
            continue;
          }
          final sock = await Socket.connect(
            InternetAddress(path, type: InternetAddressType.unix),
            0,
            timeout: const Duration(milliseconds: 500),
          );
          _socket = sock;
          sock.listen(
            (_) {},
            onError: (_) => _closeSocket(),
            onDone: _closeSocket,
            cancelOnError: true,
          );
          print('[DiscordRPC] Connected to Unix socket: $path');
          _sendFrame(0, {'v': 1, 'client_id': _appId});
          return;
        } catch (_) {
          // Try next candidate
        }
      }
    }
  }

  void _sendFrame(int opcode, Map<String, dynamic> jsonBody) {
    final sock = _socket;
    if (sock == null) return;
    try {
      sock.add(encodeDiscordIpcFrame(opcode, jsonBody));
    } catch (e) {
      print('[DiscordRPC] Unix socket write failed: $e');
      _closeSocket();
    }
  }

  void _closeSocket() {
    final sock = _socket;
    _socket = null;
    if (sock != null) {
      try {
        sock.destroy();
      } catch (_) {}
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
    unawaited(tryUpdatePresence(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      options: options,
    ));
  }

  @override
  Future<bool> tryUpdatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  }) async {
    if (!options.enabled) {
      clearPresence();
      return true;
    }

    final ok = await _ensureConnected();
    if (!ok) return false;

    final activity = buildDiscordActivity(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      options: options,
    );

    if (activity == null) {
      clearPresence();
      return true;
    }

    _sendFrame(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': pid,
        'activity': activity,
      },
      'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    return true;
  }

  @override
  void clearPresence() {
    if (_socket == null) return;
    _sendFrame(1, {
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': pid,
        'activity': null,
      },
      'nonce': DateTime.now().millisecondsSinceEpoch.toString(),
    });
  }

  @override
  void dispose() {
    clearPresence();
    _closeSocket();
  }
}

