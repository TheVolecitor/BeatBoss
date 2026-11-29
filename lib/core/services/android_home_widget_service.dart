import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../utils/platform_helper.dart';

/// Pushes current track metadata, cover art URL, and play/pause state to the
/// Android home screen widgets (Small 4x1, Medium 4x2, Large 4x3).
class AndroidHomeWidgetService {
  static const MethodChannel _channel =
      MethodChannel('com.beatboss.app/home_widget');

  String? _lastSignature;

  Future<void> update({
    Track? track,
    required bool isPlaying,
  }) async {
    if (kIsWeb || !PlatformHelper.isAndroid) return;

    final title = track?.title ?? 'BeatBoss';
    final artist = track?.artist ?? 'Tap to play music';
    final album = track?.albumTitle ?? '';
    final artUrl = track?.albumCover ?? '';
    final sig = '$title|$artist|$album|$artUrl|$isPlaying';
    if (sig == _lastSignature) return;
    _lastSignature = sig;

    try {
      await _channel.invokeMethod<bool>('updateWidget', {
        'title': title,
        'artist': artist,
        'album': album,
        'artUrl': artUrl,
        'isPlaying': isPlaying,
      });
    } catch (_) {
      // Ignore when running in unit tests or headless engine without activity.
    }
  }

  /// Asks the Android launcher (API 26+) to pin a BeatBoss widget of [size]
  /// (`'small'`, `'medium'`, or `'large'`) to the home screen.
  static Future<bool> requestPinWidget(String size) async {
    if (kIsWeb || !PlatformHelper.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('requestPinWidget', {
        'size': size,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

