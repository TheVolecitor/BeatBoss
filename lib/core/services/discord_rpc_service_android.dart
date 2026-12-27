import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import 'discord_rpc_payload.dart';
import 'discord_rpc_service.dart';

/// Android Discord Rich Presence via Discord's native AIDL IPC service
/// (`com.discord.socialsdk.rpc.IDiscordRpcService`), requiring no user token.
class DiscordRpcServiceAndroid implements DiscordRpcService {
  static const MethodChannel _channel = MethodChannel('com.beatboss.app/discord_rpc');

  int _nonceCounter = 0;

  String _nextNonce() =>
      'bb-${DateTime.now().millisecondsSinceEpoch}-${++_nonceCounter}';

  @override
  void initialize() {}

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

    const logoUrl =
        'https://cdn.discordapp.com/app-assets/1466686438450925786/1586484517588308039.png';
    const pauseUrl =
        'https://cdn.discordapp.com/app-assets/1466686438450925786/1580193007020277930.png';
    final assets = activity['assets'] as Map<String, dynamic>?;
    if (assets != null) {
      if (assets['large_image'] == 'logo') {
        assets['large_image'] = logoUrl;
      }
      if (assets['small_image'] == 'logo') {
        assets['small_image'] = logoUrl;
      } else if (assets['small_image'] == 'pause') {
        assets['small_image'] = pauseUrl;
      }
    }

    final frame = jsonEncode({
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': pid,
        'activity': activity,
      },
      'nonce': _nextNonce(),
    });
    return _sendFrame(frame);
  }

  @override
  void clearPresence() {
    final frame = jsonEncode({
      'cmd': 'SET_ACTIVITY',
      'args': {'pid': pid},
      'nonce': _nextNonce(),
    });
    unawaited(_sendFrame(frame));
  }

  Future<bool> _sendFrame(String frame) async {
    try {
      final ok = await _channel.invokeMethod<bool>('sendFrame', {'frame': frame});
      debugPrint('[DiscordAndroidRPC] sendFrame -> $ok');
      return ok == true;
    } catch (e) {
      debugPrint('[DiscordAndroidRPC] sendFrame error: $e');
      return false;
    }
  }

  @override
  void dispose() {
    unawaited(_channel.invokeMethod<void>('dispose').catchError((_) {}));
  }
}

