import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import 'discord_auth_service.dart';
import 'discord_rpc_payload.dart';
import 'discord_rpc_service.dart';

/// Gateway WebSocket Discord Rich Presence (matching Kizzy's protocol).
/// Works on Android, iOS, and Desktop without requiring a local Discord client.
class DiscordGatewayRpcService implements DiscordRpcService {
  static const String _defaultGatewayUrl =
      'wss://gateway.discord.gg/?v=10&encoding=json';

  final DiscordAuthService _auth;
  final DiscordRpcService _localFallback;

  WebSocket? _ws;
  StreamSubscription? _wsSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  int? _seq;
  String? _sessionId;
  String? _resumeGatewayUrl;
  bool _connected = false;
  bool _connecting = false;
  bool _disposed = false;
  bool _localInitialized = false;
  bool _authInvalid = false;
  int _presenceEpoch = 0;

  Map<String, dynamic>? _pendingPresence;

  DiscordGatewayRpcService({
    required DiscordAuthService auth,
    required DiscordRpcService localFallback,
  })  : _auth = auth,
        _localFallback = localFallback {
    _auth.addListener(_onAuthChanged);
  }

  void _onAuthChanged() {
    if (_disposed) return;
    _authInvalid = false;
    if (_auth.isAuthenticated) {
      _connectGateway();
    } else {
      _pendingPresence = null;
      _disconnectGateway();
    }
  }

  @override
  void initialize() {
    if (!_localInitialized) {
      _localInitialized = true;
      _localFallback.initialize();
    }
    if (!kIsWeb && _auth.isAuthenticated) {
      _connectGateway();
    }
  }

  Future<void> _connectGateway() async {
    if (kIsWeb || _disposed || !_auth.isAuthenticated) return;
    if (_connecting || _ws != null) return;
    _connecting = true;
    _reconnectTimer?.cancel();

    try {
      final url = _resumeGatewayUrl ?? _defaultGatewayUrl;
      debugPrint('[DiscordGatewayRPC] Connecting to $url');
      final socket = await WebSocket.connect(url)
          .timeout(const Duration(seconds: 15));
      if (_disposed || !_auth.isAuthenticated) {
        await socket.close();
        _connecting = false;
        return;
      }
      _ws = socket;
      _connecting = false;

      _wsSub = socket.listen(
        _onMessage,
        onDone: _handleClose,
        onError: (_) => _handleClose(),
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('[DiscordGatewayRPC] Connect error: $e');
      _connecting = false;
      _scheduleReconnect();
    }
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final payload = jsonDecode(raw) as Map<String, dynamic>;
      final op = payload['op'] as int?;
      if (payload['s'] is int) {
        _seq = payload['s'] as int;
      }

      switch (op) {
        case 10: // HELLO
          final d = payload['d'] as Map<String, dynamic>?;
          final intervalMs = (d?['heartbeat_interval'] as num?)?.toInt();
          if (_seq != null && _sessionId != null && _sessionId!.isNotEmpty) {
            _sendResume();
          } else {
            _sendIdentify();
          }
          if (intervalMs != null && intervalMs > 0) {
            _startHeartbeat(intervalMs);
          }
          break;
        case 1: // HEARTBEAT REQUEST
          _sendHeartbeat();
          break;
        case 7: // RECONNECT
          _reconnectNow();
          break;
        case 9: // INVALID SESSION
          debugPrint('[DiscordGatewayRPC] INVALID_SESSION (op 9), re-identifying');
          _sessionId = null;
          _resumeGatewayUrl = null;
          _connected = false;
          Future.delayed(const Duration(milliseconds: 150), () {
            if (!_disposed && _ws != null) _sendIdentify();
          });
          break;
        case 0: // DISPATCH
          final t = payload['t']?.toString();
          if (t == 'READY') {
            final d = payload['d'] as Map<String, dynamic>?;
            _sessionId = d?['session_id']?.toString();
            final resumeUrl = d?['resume_gateway_url']?.toString();
            if (resumeUrl != null && resumeUrl.isNotEmpty) {
              _resumeGatewayUrl = '$resumeUrl/?v=10&encoding=json';
            }
            _connected = true;
            debugPrint('[DiscordGatewayRPC] READY (session=$_sessionId, pending=${_pendingPresence != null})');
            if (_pendingPresence != null) {
              _sendRaw(3, _pendingPresence);
            }
          } else if (t == 'RESUMED') {
            _connected = true;
            debugPrint('[DiscordGatewayRPC] RESUMED (pending=${_pendingPresence != null})');
            if (_pendingPresence != null) {
              _sendRaw(3, _pendingPresence);
            }
          }
          break;
      }
    } catch (_) {}
  }

  void _startHeartbeat(int intervalMs) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) => _sendHeartbeat(),
    );
  }

  void _sendHeartbeat() {
    _sendRaw(1, _seq);
  }

  void _sendIdentify() {
    final token = _auth.token;
    if (token == null || token.isEmpty) return;
    _sendRaw(2, {
      'capabilities': 65,
      'compress': false,
      'large_threshold': 100,
      'properties': {
        'browser': 'Discord Client',
        'device': 'BeatBoss',
        'os': Platform.operatingSystem,
      },
      if (_pendingPresence != null) 'presence': _pendingPresence,
      'token': token,
    });
  }

  void _sendResume() {
    final token = _auth.token;
    if (token == null || token.isEmpty || _sessionId == null) {
      _sendIdentify();
      return;
    }
    _sendRaw(6, {
      'seq': _seq ?? 0,
      'session_id': _sessionId,
      'token': token,
    });
  }

  void _sendRaw(int op, dynamic d) {
    final ws = _ws;
    if (ws == null) return;
    try {
      ws.add(jsonEncode({'op': op, 'd': d}));
    } catch (_) {}
  }

  void _reconnectNow() {
    _disconnectGateway(clearSession: false);
    _connectGateway();
  }

  void _handleClose() {
    final code = _ws?.closeCode;
    final reason = _ws?.closeReason;
    debugPrint('[DiscordGatewayRPC] Closed (code=$code, reason=$reason)');
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    _ws = null;
    _connected = false;
    // 4004 = Authentication failed; fall back to local IPC and don't spin.
    if (code == 4004) {
      _authInvalid = true;
      return;
    }
    // Clear session state on non-resumable close codes so next connect does fresh IDENTIFY.
    if (code == 4003 || code == 4007 || code == 4009 || code == 1000 || code == 1001) {
      _sessionId = null;
      _resumeGatewayUrl = null;
      _seq = null;
    }
    if (!_disposed && _auth.isAuthenticated) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && _auth.isAuthenticated) {
        _connectGateway();
      }
    });
  }

  void _disconnectGateway({bool clearSession = true}) {
    _reconnectTimer?.cancel();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    final ws = _ws;
    _ws = null;
    _connected = false;
    if (clearSession) {
      _sessionId = null;
      _resumeGatewayUrl = null;
      _seq = null;
    }
    try {
      ws?.close();
    } catch (_) {}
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
    final epoch = ++_presenceEpoch;
    if (options.enabled && !_localInitialized) {
      _localInitialized = true;
      _localFallback.initialize();
    }

    // Primary: local Discord IPC (Android AIDL / Windows Named Pipe / Unix Socket)
    final ipcOk = await _localFallback.tryUpdatePresence(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      options: options,
    );
    debugPrint(
        '[DiscordGatewayRPC] ipcOk=$ipcOk auth=${_auth.isAuthenticated} authInvalid=$_authInvalid enabled=${options.enabled} epochMatch=${epoch == _presenceEpoch}');
    if (epoch != _presenceEpoch || _disposed) return ipcOk;
    if (ipcOk) {
      return true;
    }

    // Secondary: Discord Account Gateway WebSocket (when signed in)
    if (!kIsWeb && _auth.isAuthenticated && !_authInvalid) {
      await _updateGatewayPresence(
        track: track,
        isPlaying: isPlaying,
        position: position,
        duration: duration,
        options: options,
        epoch: epoch,
      );
      return true;
    }
    return false;
    if (epoch != _presenceEpoch || _disposed) return ipcOk;
    if (ipcOk) {
      return true;
    }

    // Secondary: Discord Account Gateway WebSocket (when signed in)
    if (!kIsWeb && _auth.isAuthenticated && !_authInvalid) {
      await _updateGatewayPresence(
        track: track,
        isPlaying: isPlaying,
        position: position,
        duration: duration,
        options: options,
        epoch: epoch,
      );
      return true;
    }
    return false;
  }

  Future<void> _updateGatewayPresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    required DiscordRpcOptions options,
    required int epoch,
  }) async {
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

    // Gateway op:3 requires application_id, name, and resolved mp:external/...
    // asset paths instead of raw http(s) URLs.
    activity['application_id'] = DiscordAuthService.appId;
    activity['name'] ??= 'BeatBoss';
    activity.remove('buttons'); // Gateway user presence omits IPC button URLs

    final assets = activity['assets'] as Map<String, dynamic>?;
    if (assets != null) {
      final largeImg = assets['large_image']?.toString();
      if (largeImg != null && largeImg.startsWith('http')) {
        final resolved = await _auth.resolveExternalAsset(largeImg);
        if (epoch != _presenceEpoch || _disposed) return;
        if (resolved != null) {
          assets['large_image'] = resolved;
        } else {
          assets['large_image'] = 'logo';
        }
      }
      if (assets['large_image'] == 'logo') {
        final logoId = await _auth.resolveAppAsset('logo');
        if (epoch != _presenceEpoch || _disposed) return;
        if (logoId != null) {
          assets['large_image'] = logoId;
        } else {
          assets.remove('large_image');
        }
      }
      final smallImg = assets['small_image']?.toString();
      if (smallImg != null &&
          smallImg.isNotEmpty &&
          !smallImg.startsWith('mp:') &&
          int.tryParse(smallImg) == null) {
        final smallId = await _auth.resolveAppAsset(smallImg);
        if (epoch != _presenceEpoch || _disposed) return;
        if (smallId != null) {
          assets['small_image'] = smallId;
        } else {
          assets.remove('small_image');
        }
      }
      if (assets.isEmpty) {
        activity.remove('assets');
      }
    }

    if (activity['timestamps'] == null) {
      activity.remove('timestamps');
    }

    if (epoch != _presenceEpoch || _disposed) return;

    final presence = <String, dynamic>{
      'activities': [activity],
      'afk': false,
      'since': 0,
      'status': 'online',
    };
    _pendingPresence = presence;

    debugPrint('[DiscordGatewayRPC] Presence ready (connected=$_connected, details=${activity['details']}, large=${assets?['large_image']}, small=${assets?['small_image']})');
    if (!_connected && _ws == null) {
      await _connectGateway();
    } else if (_connected) {
      _sendRaw(3, presence);
    }
  }

  @override
  void clearPresence() {
    ++_presenceEpoch;
    if (!kIsWeb && _auth.isAuthenticated && !_authInvalid) {
      final empty = <String, dynamic>{
        'activities': <dynamic>[],
        'afk': false,
        'since': 0,
        'status': 'online',
      };
      _pendingPresence = empty;
      if (_connected) {
        _sendRaw(3, empty);
      }
    }
    _localFallback.clearPresence();
  }

  @override
  void dispose() {
    _disposed = true;
    _auth.removeListener(_onAuthChanged);
    _disconnectGateway();
    _localFallback.dispose();
  }
}

