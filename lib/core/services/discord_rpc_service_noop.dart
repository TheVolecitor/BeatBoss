import '../models/models.dart';
import 'discord_rpc_service.dart';

/// No-op Discord RPC implementation for Web, Android, and iOS.
class DiscordRpcServiceNoop implements DiscordRpcService {
  @override
  void initialize() {}

  @override
  void updatePresence({
    required Track track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
    DiscordRpcOptions options = const DiscordRpcOptions(),
  }) {}

  @override
  void clearPresence() {}

  @override
  void dispose() {}
}
