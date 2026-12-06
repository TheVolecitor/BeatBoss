import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'audio_player_service.dart';
import 'settings_service.dart';

class DesktopTrayService extends ChangeNotifier
    with WindowListener, TrayListener {
  SettingsService? _settings;
  AudioPlayerService? _player;
  bool _initialized = false;
  bool _lastCloseToTray = false;
  bool _isMiniPlayer = false;
  Rect? _savedBounds;

  bool get isSupported => Platform.isWindows || Platform.isLinux;
  bool get isMiniPlayer => _isMiniPlayer;

  Future<void> init({
    required SettingsService settings,
    required AudioPlayerService player,
  }) async {
    if (!isSupported || _initialized) return;
    _settings = settings;
    _player = player;
    _lastCloseToTray = settings.closeToTray;

    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      await windowManager.setPreventClose(_lastCloseToTray);

      trayManager.addListener(this);
      await trayManager.setIcon(
        Platform.isWindows ? 'assets/tray_icon.ico' : 'assets/tray_icon.png',
      );
      if (Platform.isWindows) {
        await trayManager.setToolTip('BeatBoss');
      }
      await _rebuildMenu();

      settings.addListener(_onSettingsChanged);
      _initialized = true;
    } catch (e) {
      print('[DesktopTray] Init error: $e');
    }
  }

  void _onSettingsChanged() {
    final s = _settings;
    if (s == null) return;
    if (s.closeToTray != _lastCloseToTray) {
      _lastCloseToTray = s.closeToTray;
      windowManager.setPreventClose(_lastCloseToTray);
    }
  }

  Future<void> _rebuildMenu() async {
    final menu = Menu(
      items: [
        MenuItem(
          key: 'show',
          label: 'Show BeatBoss',
        ),
        MenuItem(
          key: 'miniplayer',
          label: 'Show Miniplayer',
        ),
        MenuItem.separator(),
        MenuItem(
          key: 'play_pause',
          label: 'Play / Pause',
        ),
        MenuItem(
          key: 'next',
          label: 'Next Track',
        ),
        MenuItem(
          key: 'prev',
          label: 'Previous Track',
        ),
        MenuItem.separator(),
        MenuItem(
          key: 'close',
          label: 'Close BeatBoss',
        ),
      ],
    );
    await trayManager.setContextMenu(menu);
  }

  Future<void> _showWindow() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> enterMiniPlayer() async {
    if (!isSupported) return;
    try {
      await windowManager.ensureInitialized();
      if (!_isMiniPlayer) {
        _savedBounds = await windowManager.getBounds();
        // Switch UI to compact MiniPlayerView before shrinking the HWND so
        // heavy fullscreen layers/textures unmount cleanly first.
        _isMiniPlayer = true;
        notifyListeners();
        await WidgetsBinding.instance.endOfFrame;
      }
      await windowManager.setMinimumSize(const Size(300, 112));
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(368, 128));
      await windowManager.setAlignment(Alignment.bottomRight);
      await windowManager.show();
      await windowManager.focus();
    } catch (e) {
      print('[DesktopTray] enterMiniPlayer error: $e');
    }
  }

  Future<void> exitMiniPlayer() async {
    if (!isSupported) return;
    try {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setTitleBarStyle(
        TitleBarStyle.normal,
        windowButtonVisibility: true,
      );
      await windowManager.setMinimumSize(const Size(400, 500));
      final bounds = _savedBounds;
      if (bounds != null && bounds.width >= 400 && bounds.height >= 400) {
        await windowManager.setBounds(bounds);
      } else {
        await windowManager.setSize(const Size(1280, 720));
        await windowManager.center();
      }
      await windowManager.show();
      await windowManager.focus();
      _isMiniPlayer = false;
      notifyListeners();
    } catch (e) {
      print('[DesktopTray] exitMiniPlayer error: $e');
    }
  }

  Future<void> toggleMiniPlayer() async {
    if (_isMiniPlayer) {
      await exitMiniPlayer();
    } else {
      await enterMiniPlayer();
    }
  }

  void startDragging() {
    if (!isSupported) return;
    windowManager.startDragging();
  }

  void startResizingLeft() {
    if (!isSupported) return;
    windowManager.startResizing(ResizeEdge.left);
  }

  void startResizingRight() {
    if (!isSupported) return;
    windowManager.startResizing(ResizeEdge.right);
  }

  Future<void> hideToTray() async {
    if (!isSupported) return;
    await windowManager.hide();
  }

  Future<void> quitApp() async {
    try {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      await windowManager.destroy();
    } catch (_) {}
    exit(0);
  }

  @override
  void onWindowClose() async {
    if (_settings?.closeToTray ?? false) {
      await windowManager.hide();
    } else {
      await quitApp();
    }
  }

  @override
  void onTrayIconMouseDown() {
    if (Platform.isWindows) {
      _showWindow();
    } else {
      trayManager.popUpContextMenu();
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        if (_isMiniPlayer) {
          exitMiniPlayer();
        } else {
          _showWindow();
        }
        break;
      case 'miniplayer':
        enterMiniPlayer();
        break;
      case 'play_pause':
        _player?.togglePlayPause();
        break;
      case 'next':
        _player?.nextTrack();
        break;
      case 'prev':
        _player?.previousTrack();
        break;
      case 'close':
        quitApp();
        break;
    }
  }

  @override
  void dispose() {
    if (_initialized) {
      _settings?.removeListener(_onSettingsChanged);
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      _initialized = false;
    }
    super.dispose();
  }
}
