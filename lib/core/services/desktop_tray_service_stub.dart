import 'package:flutter/foundation.dart';

import 'audio_player_service.dart';
import 'settings_service.dart';

class DesktopTrayService extends ChangeNotifier {
  bool get isSupported => false;
  bool get isMiniPlayer => false;

  Future<void> init({
    required SettingsService settings,
    required AudioPlayerService player,
  }) async {}

  Future<void> enterMiniPlayer() async {}
  Future<void> exitMiniPlayer() async {}
  Future<void> toggleMiniPlayer() async {}
  void startDragging() {}
  Future<void> minimizeWindow() async {}
  Future<void> toggleMaximizeWindow() async {}
  Future<void> closeWindow() async {}
  void startResizingLeft() {}
  void startResizingRight() {}
  Future<void> hideToTray() async {}
  Future<void> quitApp() async {}
}
