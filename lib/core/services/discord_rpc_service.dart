import '../models/models.dart';
import 'discord_rpc_factory.dart'; // compile-time conditional: noop on web, io on native

class DiscordRpcOptions {
  final bool enabled;
  final bool showAddonName;
  final String? addonName;
  final String timerMode; // 'bar' | 'elapsed' | 'off'
  final bool showAlbum;
  final bool showCoverArt;
  final bool showPauseState;
  final bool clearOnPause;
  final bool showButtons;
  final String? qualityText;
  final String? listenUrl;

  const DiscordRpcOptions({
    this.enabled = true,
    this.showAddonName = true,
    this.addonName,
    this.timerMode = 'bar',
    this.showAlbum = true,
    this.showCoverArt = true,
    this.showPauseState = true,
    this.clearOnPause = false,
    this.showButtons = true,
    this.qualityText,
    this.listenUrl,
  });
}

/// Abstract interface for Discord Rich Presence.
/// Concrete implementations are selected at COMPILE TIME via conditional exports:
///   - Web / mobile       → DiscordRpcServiceNoop (no-op)
///   - Windows native     → DiscordRpcServiceWindows (win32 pipe)
///   - Linux / macOS      → DiscordRpcServiceUnix (Unix domain socket)
abstract class DiscordRpcService {
  factory DiscordRpcService() => _createService();

  void initialize();
  void updatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  });
  Future<bool> tryUpdatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  });
  void clearPresence();
  void dispose();
}

// Resolved at compile-time: dart.library.io is false on web/dart2js
DiscordRpcService _createService() => DiscordRpcFactory.create();
