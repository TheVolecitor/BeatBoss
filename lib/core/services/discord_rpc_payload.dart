import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import 'discord_rpc_service.dart';

String _truncate(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  return '${text.substring(0, maxLength - 3)}...';
}

/// Builds the Discord `SET_ACTIVITY` `activity` payload from [track] and
/// [options], or returns `null` when presence should be cleared.
Map<String, dynamic>? buildDiscordActivity({
  required Track track,
  required bool isPlaying,
  Duration? position,
  Duration? duration,
  required DiscordRpcOptions options,
}) {
  if (!options.enabled || (options.clearOnPause && !isPlaying)) {
    return null;
  }

  final assets = <String, dynamic>{};
  if (options.showCoverArt &&
      track.albumCover != null &&
      track.albumCover!.isNotEmpty) {
    assets['large_image'] = track.albumCover!;
  } else if (options.showCoverArt) {
    assets['large_image'] = 'logo';
  }

  if (options.showAlbum &&
      track.albumTitle != null &&
      track.albumTitle!.trim().isNotEmpty) {
    assets['large_text'] = _truncate(track.albumTitle!.trim(), 120);
  } else if (assets.containsKey('large_image')) {
    assets['large_text'] = 'BeatBoss';
  }

  final qualityText = options.qualityText?.trim() ?? '';
  if (options.showPauseState && !isPlaying) {
    assets['small_image'] = 'pause';
    assets['small_text'] = 'Paused';
  } else if (isPlaying) {
    assets['small_image'] = 'logo';
    assets['small_text'] =
        qualityText.isNotEmpty ? _truncate(qualityText, 120) : 'BeatBoss';
  }

  final rawArtist = track.artist.trim();
  final stateText = (!isPlaying && options.showPauseState)
      ? (rawArtist.isEmpty ? '⏸ Paused' : '⏸ Paused • $rawArtist')
      : rawArtist;

  final addonName = options.addonName?.trim() ?? '';
  final firstWord =
      addonName.isNotEmpty ? addonName.split(RegExp(r'\s+')).first : '';
  final activityName = (options.showAddonName && firstWord.isNotEmpty)
      ? _truncate('BeatBoss with $firstWord', 120)
      : 'BeatBoss';

  final titleText =
      track.title.trim().isNotEmpty ? track.title.trim() : 'BeatBoss';
  final activity = <String, dynamic>{
    'type': 2, // Listening to
    'status_display_type': 2, // Sidebar shows details (song name)
    'name': activityName,
    'details': _truncate(titleText, 120),
  };
  if (stateText.trim().isNotEmpty) {
    activity['state'] = _truncate(stateText, 120);
  }

  if (assets.isNotEmpty) {
    activity['assets'] = assets;
  }

  if (options.showButtons) {
    final buttons = <Map<String, String>>[];
    final listenUrl = options.listenUrl;
    if (listenUrl != null && listenUrl.isNotEmpty && listenUrl.length <= 512) {
      buttons.add({
        'label': 'Listen to this track',
        'url': listenUrl,
      });
    }
    buttons.add({
      'label': 'Visit BeatBoss',
      'url': 'https://beatboss.thevolecitor.qzz.io/',
    });
    activity['buttons'] = buttons;
  }

  if (isPlaying && options.timerMode != 'off') {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final posMs = position?.inMilliseconds ?? 0;
    final startTimestamp = nowMs - posMs;

    if (options.timerMode == 'bar' &&
        duration != null &&
        duration > Duration.zero) {
      activity['timestamps'] = {
        'start': startTimestamp,
        'end': nowMs + (duration.inMilliseconds - posMs),
      };
    } else {
      activity['timestamps'] = {
        'start': startTimestamp,
      };
    }
  } else {
    activity['timestamps'] = null;
  }

  return activity;
}

Uint8List encodeDiscordIpcFrame(int opcode, Map<String, dynamic> jsonBody) {
  final jsonBytes = utf8.encode(jsonEncode(jsonBody));
  final header = ByteData(8)
    ..setUint32(0, opcode, Endian.little)
    ..setUint32(4, jsonBytes.length, Endian.little);
  final frame = Uint8List(8 + jsonBytes.length);
  frame.setRange(0, 8, header.buffer.asUint8List());
  frame.setRange(8, frame.length, jsonBytes);
  return frame;
}
