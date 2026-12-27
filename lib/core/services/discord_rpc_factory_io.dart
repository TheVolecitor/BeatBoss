import 'dart:io';
import 'discord_rpc_service.dart';
import 'discord_rpc_service_android.dart';
import 'discord_rpc_service_noop.dart';
import 'discord_rpc_service_unix.dart';
import 'discord_rpc_service_windows.dart';

class DiscordRpcFactory {
  static DiscordRpcService create() {
    if (Platform.isAndroid) {
      return DiscordRpcServiceAndroid();
    }
    if (Platform.isWindows) {
      return DiscordRpcServiceWindows();
    }
    if (Platform.isLinux || Platform.isMacOS) {
      return DiscordRpcServiceUnix();
    }
    return DiscordRpcServiceNoop();
  }
}
